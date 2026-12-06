/// Settings in every layout: the real screen in the real shell, with stand-ins
/// for the other three tabs.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/theme/theme_providers.dart';
import 'package:watchdog/core/theme/theme_store.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/settings/settings_target.dart';
import 'package:watchdog/features/settings/tmdb_ui_providers.dart';
import 'package:watchdog/features/settings/ui/about_page.dart';
import 'package:watchdog/features/settings/ui/appearance_page.dart';
import 'package:watchdog/features/settings/ui/library_page.dart';
import 'package:watchdog/features/settings/ui/playback_page.dart';
import 'package:watchdog/features/settings/ui/settings_screen.dart';
import 'package:watchdog/features/settings/ui/settings_widgets.dart';
import 'package:watchdog/features/settings/ui/tmdb_page.dart';
import 'package:watchdog/features/settings/ui/updates_page.dart';
import 'package:watchdog/features/shell/shell_frame.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/features/update/apk_installer.dart';
import 'package:watchdog/features/update/release.dart';
import 'package:watchdog/features/update/update_prefs.dart';
import 'package:watchdog/features/update/update_providers.dart';
import 'package:watchdog/features/update/update_service.dart';
import 'package:watchdog/tmdb/tmdb_client.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';
import 'package:watchdog/tmdb/tmdb_settings.dart';
import 'package:watchdog/tmdb/tmdb_sync.dart';

import '../ui/fakes.dart';
import '../ui/tmdb_helpers.dart';
import 'harness.dart';
import 'shell_harness.dart';

const _pages = <SettingsPage, (Type, String)>{
  SettingsPage.appearance: (AppearancePage, 'Appearance'),
  SettingsPage.playback: (PlaybackPage, 'Playback'),
  SettingsPage.library: (LibraryPage, 'Library'),
  SettingsPage.tmdb: (TmdbPage, 'TMDB'),
  SettingsPage.updates: (UpdatesPage, 'Updates'),
  SettingsPage.about: (AboutPage, 'About'),
};

const _release = ReleaseInfo(
  tag: 'v9.0.0',
  version: '9.0.0',
  notes: 'Notes of the new release',
  pageUrl: 'https://example.invalid/release',
  apkUrl: 'https://example.invalid/x.apk',
  apkSize: 20 * 1024 * 1024,
);

/// No network: answers when its gates open.
class _Updates extends UpdateService {
  ReleaseInfo? release;
  Completer<void>? checkGate, downloadGate;
  var checks = 0, downloads = 0;

  @override
  Future<ReleaseInfo?> check({
    required String currentVersion,
    bool prerelease = true,
  }) async {
    checks++;
    await checkGate?.future;
    return release;
  }

  @override
  Future<File> download(
    ReleaseInfo r,
    Directory dir, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    downloads++;
    onProgress?.call(1, 2);
    await downloadGate?.future;
    return File('/nonexistent-a6/watchdog-9.0.0-arm64.apk');
  }
}

class _Installer implements ApkInstaller {
  final installed = <String>[];
  @override
  bool get supported => true;
  @override
  Future<bool> canInstall() async => true;
  @override
  Future<void> openInstallSettings() async {}
  @override
  Future<void> install(String path) async => installed.add(path);
}

class _Prefs implements UpdatePrefsStore {
  UpdatePrefs value = const UpdatePrefs();
  @override
  Future<UpdatePrefs> load() async => value;
  @override
  Future<void> save(UpdatePrefs p) async => value = p;
}

/// A deep link already waiting when the app starts.
class _Waiting extends SettingsTarget {
  @override
  SettingsPage? build() => SettingsPage.library;
}

class _Rig {
  _Rig(this.t);
  final WidgetTester t;
  final repo = FakeRepository(titles: [mkTitle(1, 'A'), mkTitle(2, 'B')]);
  final platform = FakePlatform();
  final player = MemoryPlayerSettingsStore();
  late MemoryTmdbSettingsStore tmdb;
  final updates = _Updates();
  final installer = _Installer();

  /// Times the framework asked the system to leave the app.
  var appExits = 0;

  ProviderContainer get c => ProviderScope.containerOf(
    t.element(find.byType(ShellFrame, skipOffstage: false)),
  );
  NavigatorState get content => c.read(shellNavProvider).content.currentState!;
  NavigatorState get root =>
      t.state<NavigatorState>(find.byType(Navigator).first);
  int get tab => c.read(navIndexProvider);

  Future<void> goTab(int tab) async {
    c.read(shellNavProvider).goTab(tab);
    await t.pumpAndSettle();
  }

  Future<void> resize(double width, double height) async {
    t.view.physicalSize = Size(width, height);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull, reason: 'resize to $width x $height');
  }

  Future<void> systemBack() async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  /// What the TMDB hint of a title page does.
  Future<void> deepLink(SettingsPage p) async {
    c.read(settingsTargetProvider.notifier).open(p);
    c.read(navIndexProvider.notifier).go(tabSettings);
    content.popUntil((r) => r.isFirst);
    await t.pumpAndSettle();
  }
}

Future<_Rig> _pump(
  WidgetTester t, {
  Size size = const Size(360, 800),
  double textScale = 1,
  AppPalette palette = claudeDark,
  String? key,
  bool openTab = true,
  List<Override> extra = const [],
}) async {
  useView(t, size, textScale: textScale);
  final rig = _Rig(t)..tmdb = MemoryTmdbSettingsStore(credential: key);
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') rig.appExits++;
      return null;
    },
  );
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  await t.pumpWidget(
    host(
      const ShellFrame(
        tabs: [FakeTab(0), FakeTab(1), FakeTab(2), SettingsScreen()],
        topSearch: FakeSearch(key: Key('top-search')),
      ),
      palette: palette,
      overrides: [
        ...testOverrides(rig.repo, rig.platform, null, false, rig.player),
        initialThemeProvider.overrideWithValue(themeFor(palette)),
        // Never the real key store or network.
        tmdbSettingsStoreProvider.overrideWithValue(rig.tmdb),
        tmdbHttpClientProvider.overrideWithValue(
          MockClient((_) async => jsonResp({}, 404)),
        ),
        indexServiceProvider.overrideWithValue(FakeIndex(idle)),
        uiPrefsStoreProvider.overrideWithValue(MemoryUiPrefsStore()),
        shellExitFullscreenProvider.overrideWithValue(() async {}),
        updateServiceProvider.overrideWithValue(rig.updates),
        apkInstallerProvider.overrideWithValue(rig.installer),
        updatePrefsStoreProvider.overrideWithValue(_Prefs()),
        updateDirProvider.overrideWithValue(
          () async => Directory('/nonexistent-a6'),
        ),
        ...extra,
      ],
    ),
  );
  await t.pumpAndSettle();
  if (openTab) await rig.goTab(tabSettings);
  expect(t.takeException(), isNull);
  return rig;
}

Finder _tile(SettingsPage p) => find.byKey(Key('settings-${p.name}'));
Finder _page(SettingsPage p) => find.byType(_pages[p]!.$1);

/// The list of groups (the first settings page on screen).
Finder get _list => find.byType(SettingsPageScaffold).first;

Finder _scrollableOf(Finder area) =>
    find.descendant(of: area, matching: find.byType(Scrollable)).first;

ScrollPosition _scroll(WidgetTester t, SettingsPage p) =>
    t.state<ScrollableState>(_scrollableOf(_page(p))).position;

/// Whether [title] heads a page drawn as [chrome] asks: in an app bar on
/// compact windows, else in a heading row.
void _expectHeading(WidgetTester t, SettingsPage p) {
  final title = _pages[p]!.$2;
  final compact = chromeOf(t.element(_page(p))) == Chrome.compact;
  expect(
    find.descendant(of: _page(p), matching: find.byType(AppBar)),
    compact ? findsOneWidget : findsNothing,
  );
  expect(
    find.descendant(of: _page(p), matching: find.text(title)),
    findsWidgets,
  );
}

bool _paned(Size size, bool isPointer) {
  final chrome = chromeFor(size, pointer: isPointer);
  if (chrome == Chrome.compact) return false;
  final side = chrome == Chrome.guide ? Dim.guide : Dim.rail;
  return size.width - side >= Dim.settingsSplit;
}

/// Taps the list entry of [p], scrolling to it first.
Future<void> _open(WidgetTester t, SettingsPage p) async {
  if (_tile(p).evaluate().isEmpty) {
    await t.scrollUntilVisible(_tile(p), 80, scrollable: _scrollableOf(_list));
  }
  await t.ensureVisible(_tile(p));
  await t.pumpAndSettle();
  await t.tap(_tile(p));
  await t.pumpAndSettle();
}

/// Scrolls the page of [p] until [key] is on screen, then taps it.
Future<void> _tapIn(WidgetTester t, SettingsPage p, String key) async {
  await _show(t, p, key);
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> _show(WidgetTester t, SettingsPage p, String key) async {
  final target = find.byKey(Key(key));
  final pos = _scroll(t, p);
  pos.jumpTo(0);
  await t.pump();
  while (target.evaluate().isEmpty && pos.pixels < pos.maxScrollExtent) {
    pos.jumpTo(math.min(pos.pixels + 100, pos.maxScrollExtent));
    await t.pump();
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
}

/// Lays out every block of the (lazy) page of [p].
Future<void> _walk(WidgetTester t, SettingsPage p) async {
  final pos = _scroll(t, p);
  while (pos.pixels < pos.maxScrollExtent) {
    pos.jumpTo(math.min(pos.pixels + 150, pos.maxScrollExtent));
    await t.pump();
    expect(t.takeException(), isNull, reason: 'scrolling ${p.name}');
  }
}

Future<void> _closeTop(_Rig rig) async {
  rig.root.pop();
  await rig.t.pumpAndSettle();
}

/// Every picker and confirmation of the page of [p] opens without an error.
Future<void> _panels(_Rig rig, SettingsPage p) async {
  final t = rig.t;
  final keys = switch (p) {
    SettingsPage.playback => ['preferred-audio'],
    SettingsPage.library => ['delete-downloads', 'clear-index'],
    SettingsPage.tmdb => ['tmdb-language', 'tmdb-clear-data'],
    _ => const <String>[],
  };
  for (final key in keys) {
    await _tapIn(t, p, key);
    expect(rig.root.canPop(), isTrue, reason: key);
    expect(t.takeException(), isNull, reason: key);
    await _closeTop(rig);
  }
  expect(rig.platform.calls, isNot(contains('deleteAllDownloads')));
  expect(rig.repo.indexCleared, isFalse);
  expect(rig.repo.tmdbCleared, isFalse);
}

/// A TMDB sync that failed, so the longest status texts are on the page.
final _failedSync = tmdbProgressProvider.overrideWith(
  (ref) => Stream.value(
    const TmdbSyncProgress(
      state: TmdbSyncState.error,
      error: TmdbErrorKind.network,
      message: 'The request to TMDB timed out after several attempts.',
      failed: 12,
    ),
  ),
);

Future<void> _matrix(
  WidgetTester t,
  Size size,
  double scale,
  AppPalette palette,
) async {
  final rig = await _pump(
    t,
    size: size,
    textScale: scale,
    palette: palette,
    key: fakeKey,
    extra: [_failedSync],
  );
  rig.repo.tmdbProgressValue = const TmdbProgress(
    eligible: 39600,
    matched: 735,
    unmatched: 38,
  );
  rig.c.invalidate(tmdbLibraryProgressProvider);
  await t.pumpAndSettle();
  final paned = _paned(size, isPointer(t.element(find.byType(ShellFrame))));
  expect(
    find.byType(AppearancePage),
    paned ? findsOneWidget : findsNothing,
    reason: 'two panes at $size',
  );
  for (final p in SettingsPage.values) {
    await _open(t, p);
    expect(t.takeException(), isNull, reason: p.name);
    expect(_page(p), findsOneWidget);
    _expectHeading(t, p);
    expect(rig.content.canPop(), !paned, reason: 'pushed: ${p.name}');
    await _walk(t, p);
    await _panels(rig, p);
    if (!paned) await rig.systemBack();
  }
}

/// The keyboard is on [f] or on something inside it.
bool _focusIn(WidgetTester t, Finder f) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || f.evaluate().isEmpty) return false;
  final target = t.element(f);
  var found = identical(context, target);
  context.visitAncestorElements((e) {
    found = found || identical(e, target);
    return !found;
  });
  return found;
}

Future<void> _tabTo(WidgetTester t, Finder f) async {
  for (var i = 0; i < 40 && !_focusIn(t, f); i++) {
    await press(t, LogicalKeyboardKey.tab);
  }
  expect(_focusIn(t, f), isTrue, reason: 'reachable with Tab');
}

/// A 2 px accent border is drawn somewhere on or inside [f]: a foreground
/// box (settings rows) or the outline of a Material shape (chips, buttons).
bool _ringed(WidgetTester t, Finder f) =>
    t
        .widgetList<DecoratedBox>(
          find.descendant(of: f, matching: find.byType(DecoratedBox)),
        )
        .any((d) {
          final deco = d.decoration;
          return d.position == DecorationPosition.foreground &&
              deco is BoxDecoration &&
              deco.border != null &&
              deco.border!.top.width == 2 &&
              deco.border!.top.color == claudeDark.accent;
        }) ||
    t
        .widgetList<Material>(
          find.descendant(of: f, matching: find.byType(Material)),
        )
        .any((m) {
          final shape = m.shape;
          return shape is OutlinedBorder &&
              shape.side.width == 2 &&
              shape.side.color == claudeDark.accent;
        });

/// The row whose [ListTile] has [key].
Finder _ringAround(String key) => find
    .ancestor(
      of: find.byKey(Key(key)),
      matching: find.byType(SettingsFocusRing),
    )
    .first;

void main() {
  group('every page and panel, no layout errors', () {
    for (final palette in allPalettes) {
      for (final scale in textScales) {
        for (final size in touchSizes) {
          testWidgets('touch $size x$scale ${palette.id}', (t) async {
            await _matrix(t, size, scale, palette);
          });
        }
        for (final size in pointerSizes) {
          testWidgets('pointer $size x$scale ${palette.id}', (t) async {
            await _matrix(t, size, scale, palette);
          }, variant: pointer);
        }
      }
    }
    for (final p in allPalettes) {
      testWidgets('palette ${p.id}', (t) async {
        await _pump(t, size: const Size(1280, 720), palette: p);
        await _walk(t, SettingsPage.appearance);
        expect(t.takeException(), isNull);
      }, variant: pointer);
    }
  });

  group('compact', () {
    testWidgets('the list pushes pages over the bottom bar', (t) async {
      final rig = await _pump(t);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Settings'),
        ),
        findsOneWidget,
      );
      expect(find.byType(AppearancePage), findsNothing);
      for (final p in SettingsPage.values) {
        expect(
          find.descendant(
            of: _tile(p),
            matching: find.byIcon(Icons.chevron_right),
          ),
          findsOneWidget,
        );
      }
      await _open(t, SettingsPage.playback);
      _expectHeading(t, SettingsPage.playback);
      expect(bottomBar, findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(bottomBar, findsOneWidget);
      await _open(t, SettingsPage.library);
      await rig.systemBack();
      expect(find.byType(LibraryPage), findsNothing);
      expect(rig.appExits, 0);
      // At the list, back leaves the app as before.
      await rig.systemBack();
      expect(rig.appExits, 1);
    });

    testWidgets('a phone in landscape pushes too', (t) async {
      final rig = await _pump(t, size: const Size(915, 412));
      expect(find.byType(AppearancePage), findsNothing);
      await _open(t, SettingsPage.about);
      _expectHeading(t, SettingsPage.about);
      expect(rig.content.canPop(), isTrue);
      expect(
        t.getSize(find.byKey(const Key('repository'))).width,
        lessThanOrEqualTo(680),
      );
    });
  });

  group('narrow rail window', () {
    testWidgets('pages push with a heading row; one back arrow; every way '
        'back works', (t) async {
      final rig = await _pump(t, size: const Size(900, 800));
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(AppearancePage), findsNothing);
      final ways = <String, Future<void> Function()>{
        'arrow': () async {
          await t.tap(backButton);
          await t.pumpAndSettle();
        },
        'Esc': () => press(t, LogicalKeyboardKey.escape),
        'Alt+Left': () => altLeft(t),
        'mouse back': () => mouseBack(t),
        'system back': rig.systemBack,
      };
      for (final MapEntry(key: name, value: back) in ways.entries) {
        await _open(t, SettingsPage.about);
        _expectHeading(t, SettingsPage.about);
        expect(find.byType(AppBar), findsNothing, reason: name);
        expect(find.byType(BackButton), findsOneWidget, reason: name);
        expect(rail, findsOneWidget);
        await back();
        expect(find.byType(AboutPage), findsNothing, reason: name);
        expect(_tile(SettingsPage.about), findsOneWidget, reason: name);
        expect(rig.tab, tabSettings);
      }
    }, variant: pointer);

    testWidgets('leaving for another tab closes the page', (t) async {
      final rig = await _pump(t, size: const Size(900, 800));
      await _open(t, SettingsPage.library);
      await rig.goTab(tabHome);
      await rig.goTab(tabSettings);
      expect(find.byType(LibraryPage), findsNothing);
      expect(_tile(SettingsPage.library), findsOneWidget);
    }, variant: pointer);
  });

  group('two panes', () {
    testWidgets('from a content width of 840', (t) async {
      // Rail: 72 + 839 and 72 + 840.
      final rig = await _pump(t, size: const Size(911, 800));
      expect(find.byType(AppearancePage), findsNothing);
      await rig.resize(912, 800);
      expect(find.byType(AppearancePage), findsOneWidget);
      await rig.resize(911, 800);
      expect(find.byType(AppearancePage), findsNothing);
      // Guide: 1200 - 240 = 960.
      await rig.resize(1200, 800);
      expect(guide, findsOneWidget);
      expect(find.byType(AppearancePage), findsOneWidget);
    }, variant: pointer);

    for (final size in [const Size(1280, 720), const Size(2560, 1440)]) {
      testWidgets('a 280 list beside a page capped at 680 ($size)', (t) async {
        final rig = await _pump(t, size: size);
        expect(t.getSize(_list).width, 280);
        expect(find.byType(AppBar), findsNothing);
        final block = t.getRect(find.byKey(const Key('theme-choice')));
        expect(block.width, lessThanOrEqualTo(680));
        // Centred in the pane, under its heading.
        final pane = t.getRect(find.byType(AppearancePage));
        expect(block.center.dx, moreOrLessEquals(pane.center.dx, epsilon: 1));
        final heading = find.descendant(
          of: find.byType(AppearancePage),
          matching: find.text('Appearance'),
        );
        expect(
          t.getTopLeft(heading).dx,
          moreOrLessEquals(block.left, epsilon: 1),
        );
        // The default page is marked in the list; entries have no chevron.
        final handle = t.ensureSemantics();
        for (final p in SettingsPage.values) {
          expect(
            t
                .getSemantics(
                  find.descendant(
                    of: _tile(p),
                    matching: find.text(_pages[p]!.$2),
                  ),
                )
                .flagsCollection
                .isSelected,
            p == SettingsPage.appearance ? Tristate.isTrue : Tristate.isFalse,
            reason: p.name,
          );
        }
        handle.dispose();
        expect(find.byIcon(Icons.chevron_right), findsNothing);
        await _open(t, SettingsPage.updates);
        expect(find.byType(AppearancePage), findsNothing);
        expect(find.byType(UpdatesPage), findsOneWidget);
        expect(_tile(SettingsPage.about), findsOneWidget);
        // Nothing was pushed, so there is nothing to go back from.
        expect(rig.content.canPop(), isFalse);
        expect(t.widget<IconButton>(backButton).onPressed, isNull);
        await press(t, LogicalKeyboardKey.escape);
        await altLeft(t);
        await mouseBack(t);
        expect(find.byType(UpdatesPage), findsOneWidget);
        expect(rig.tab, tabSettings);
      }, variant: pointer);
    }

    testWidgets('a landscape tablet; the page is kept when it is upright', (
      t,
    ) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      expect(find.byType(AppearancePage), findsOneWidget);
      await _open(t, SettingsPage.library);
      final page = t.element(find.byType(LibraryPage));
      await rig.resize(800, 1280);
      expect(rig.content.canPop(), isTrue);
      expect(t.element(find.byType(LibraryPage)), same(page));
      _expectHeading(t, SettingsPage.library);
      await rig.resize(1280, 800);
      expect(rig.content.canPop(), isFalse);
      expect(t.element(find.byType(LibraryPage)), same(page));
    });

    testWidgets('Android back at two panes leaves the app', (t) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      await _open(t, SettingsPage.library);
      await rig.systemBack();
      expect(rig.appExits, 1);
    });

    testWidgets('Settings in a hidden tab does not take back', (t) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      await _open(t, SettingsPage.library);
      await rig.goTab(tabHome);
      await rig.systemBack();
      expect(rig.appExits, 1);
    });
  });

  group('changing layout', () {
    testWidgets('the page keeps its state, scroll, text and focus through '
        'pane, pushed page and app bar', (t) async {
      final rig = await _pump(t, size: const Size(900, 500), key: fakeKey);
      await _open(t, SettingsPage.tmdb);
      final field = find.byKey(const Key('tmdb-key-field'));
      await t.enterText(field, 'half typed');
      await t.pump();
      _scroll(t, SettingsPage.tmdb).jumpTo(60);
      await t.pumpAndSettle();
      final page = t.element(find.byType(TmdbPage));
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      for (final (size, pushed) in [
        (const Size(1280, 500), false),
        (const Size(400, 500), true),
        (const Size(900, 500), true),
        (const Size(1400, 500), false),
        (const Size(900, 500), true),
        (const Size(400, 500), true),
        (const Size(1280, 500), false),
      ]) {
        await rig.resize(size.width, size.height);
        expect(rig.content.canPop(), pushed, reason: '$size');
        expect(find.byType(TmdbPage), findsOneWidget, reason: '$size');
        expect(t.element(find.byType(TmdbPage)), same(page), reason: '$size');
        expect(_scroll(t, SettingsPage.tmdb).pixels, 60, reason: '$size');
        expect(t.widget<TextField>(field).controller!.text, 'half typed');
        expect(
          t.state<EditableTextState>(editable).widget.focusNode.hasFocus,
          isTrue,
          reason: 'focus at $size',
        );
        _expectHeading(t, SettingsPage.tmdb);
        expect(
          find.byType(BackButton),
          pushed ? findsOneWidget : findsNothing,
          reason: '$size',
        );
      }
      // From a page that was moved, back still returns to the list. The first
      // Esc only leaves the field.
      await rig.resize(900, 500);
      await press(t, LogicalKeyboardKey.escape);
      expect(find.byType(TmdbPage), findsOneWidget);
      expect(
        t.state<EditableTextState>(editable).widget.focusNode.hasFocus,
        isFalse,
      );
      await press(t, LogicalKeyboardKey.escape);
      expect(find.byType(TmdbPage), findsNothing);
      expect(_tile(SettingsPage.tmdb), findsOneWidget);
      expect(rig.content.canPop(), isFalse);
      // Back in two panes, the page that was left starts afresh.
      await rig.resize(1280, 500);
      expect(find.byType(AppearancePage), findsOneWidget);
    }, variant: pointer);

    testWidgets('the default page is only carried over once it was touched', (
      t,
    ) async {
      // Short enough that the (small) Appearance page scrolls.
      final rig = await _pump(t, size: const Size(1280, 220));
      await rig.resize(900, 220);
      expect(rig.content.canPop(), isFalse);
      expect(find.byType(AppearancePage), findsNothing);
      expect(_tile(SettingsPage.appearance), findsOneWidget);
      await rig.resize(1280, 220);
      // Scrolled with the wheel.
      final wheel = TestPointer(7, PointerDeviceKind.mouse);
      wheel.hover(t.getCenter(find.byType(AppearancePage)));
      await t.sendEventToBinding(wheel.scroll(const Offset(0, 80)));
      await t.pumpAndSettle();
      final page = t.element(find.byType(AppearancePage));
      final at = _scroll(t, SettingsPage.appearance).pixels;
      expect(at, greaterThan(0));
      await rig.resize(900, 220);
      expect(rig.content.canPop(), isTrue);
      expect(t.element(find.byType(AppearancePage)), same(page));
      expect(_scroll(t, SettingsPage.appearance).pixels, at);
    }, variant: pointer);

    testWidgets('keyboard use also counts as touching the default page', (
      t,
    ) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      await _tabTo(t, find.byKey(const Key('theme-system')));
      await rig.resize(900, 800);
      expect(rig.content.canPop(), isTrue);
      expect(find.byType(AppearancePage), findsOneWidget);
    }, variant: pointer);

    testWidgets('a resize never pushes over another tab; the page waits', (
      t,
    ) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      await _open(t, SettingsPage.library);
      final page = t.element(find.byType(LibraryPage));
      await rig.goTab(tabHome);
      await rig.resize(900, 800);
      expect(rig.tab, tabHome);
      expect(rig.content.canPop(), isFalse);
      expect(find.text('tab 0 row 0'), findsOneWidget);
      await rig.resize(400, 800);
      expect(rig.content.canPop(), isFalse);
      expect(bottomBar, findsOneWidget);
      await rig.goTab(tabSettings);
      expect(rig.content.canPop(), isTrue);
      expect(t.element(find.byType(LibraryPage)), same(page));
      // Tapping the tab again is the way to the list.
      await rig.goTab(tabSettings);
      expect(find.byType(LibraryPage), findsNothing);
      expect(bottomBar, findsOneWidget);
    }, variant: pointer);

    testWidgets('a window that narrows before Settings was ever opened shows '
        'the list', (t) async {
      final rig = await _pump(t, size: const Size(1280, 800), openTab: false);
      await rig.resize(400, 800);
      expect(rig.content.canPop(), isFalse);
      await rig.goTab(tabSettings);
      expect(rig.content.canPop(), isFalse);
      expect(_tile(SettingsPage.appearance), findsOneWidget);
      expect(find.byType(AppearancePage), findsNothing);
    }, variant: pointer);

    testWidgets('a page pushed while narrow moves into the pane while hidden '
        'only when looked at', (t) async {
      final rig = await _pump(t, size: const Size(900, 800));
      await _open(t, SettingsPage.updates);
      final page = t.element(find.byType(UpdatesPage));
      await rig.resize(1280, 800);
      expect(rig.content.canPop(), isFalse);
      await rig.goTab(tabHome);
      await rig.goTab(tabSettings);
      expect(t.element(find.byType(UpdatesPage)), same(page));
    }, variant: pointer);

    testWidgets('the licence list on top is left alone; the layout catches up '
        'when it closes', (t) async {
      final rig = await _pump(t, size: const Size(900, 800));
      await _open(t, SettingsPage.about);
      final page = t.element(find.byType(AboutPage, skipOffstage: false));
      Future<void> licences() async {
        await _show(t, SettingsPage.about, 'licenses');
        await t.tap(find.byKey(const Key('licenses')));
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        expect(find.byType(LicensePage), findsOneWidget);
      }

      Future<void> resizeUnder(double width) async {
        t.view.physicalSize = Size(width, 800);
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        expect(t.takeException(), isNull);
        expect(find.byType(LicensePage), findsOneWidget);
      }

      await licences();
      await resizeUnder(1280);
      rig.content.pop();
      await t.pumpAndSettle();
      expect(rig.content.canPop(), isFalse);
      expect(t.element(find.byType(AboutPage)), same(page));
      expect(_tile(SettingsPage.about), findsOneWidget);

      // And from two panes to a pushed page.
      await licences();
      await resizeUnder(900);
      rig.content.pop();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(rig.content.canPop(), isTrue);
      expect(t.element(find.byType(AboutPage)), same(page));
      await rig.systemBack();
      expect(rig.content.canPop(), isFalse);
      expect(find.byType(AboutPage), findsNothing);
    }, variant: pointer);

    for (final narrowFirst in [true, false]) {
      final from = narrowFirst ? const Size(800, 1280) : const Size(1280, 800);
      final to = narrowFirst ? const Size(1280, 800) : const Size(800, 1280);

      testWidgets('an open question survives rotating from $from and still '
          'acts', (t) async {
        final rig = await _pump(t, size: from, key: fakeKey);
        rig.repo.tmdbProgressValue = const TmdbProgress(
          eligible: 3,
          matched: 1,
        );
        for (final (page, key, title, confirm, done) in [
          (
            SettingsPage.library,
            'delete-downloads',
            'Delete all downloads?',
            find.byKey(const Key('confirm-delete-downloads')),
            () => rig.platform.calls.contains('deleteAllDownloads'),
          ),
          (
            SettingsPage.library,
            'clear-index',
            'Clear index?',
            find.widgetWithText(FilledButton, 'Clear'),
            () => rig.repo.indexCleared,
          ),
          (
            SettingsPage.tmdb,
            'tmdb-clear-data',
            'Clear TMDB data?',
            find.byKey(const Key('tmdb-clear-confirm')),
            () => rig.repo.tmdbCleared,
          ),
        ]) {
          await rig.resize(from.width, from.height);
          if (rig.content.canPop()) await rig.systemBack();
          await _open(t, page);
          await _tapIn(t, page, key);
          expect(find.text(title), findsOneWidget);
          await rig.resize(to.width, to.height);
          expect(find.text(title), findsOneWidget);
          await rig.resize(400, 640);
          await rig.resize(to.width, to.height);
          expect(done(), isFalse);
          await t.tap(confirm);
          await t.pumpAndSettle();
          expect(done(), isTrue, reason: title);
          expect(t.takeException(), isNull);
        }
      });

      testWidgets('an open picker survives rotating from $from and its choice '
          'is stored', (t) async {
        final rig = await _pump(t, size: from, key: fakeKey);
        await _open(t, SettingsPage.playback);
        await _tapIn(t, SettingsPage.playback, 'preferred-audio');
        await rig.resize(to.width, to.height);
        await t.tap(find.text('Hindi'));
        await t.pumpAndSettle();
        expect(rig.player.value.preferredAudio, 'hin');
        if (rig.content.canPop()) await rig.systemBack();
        await rig.resize(from.width, from.height);
        if (rig.content.canPop()) await rig.systemBack();
        await _open(t, SettingsPage.tmdb);
        await _tapIn(t, SettingsPage.tmdb, 'tmdb-language');
        await rig.resize(to.width, to.height);
        await t.tap(find.byKey(const Key('tmdb-lang-hi-IN')));
        await t.pumpAndSettle();
        expect(rig.tmdb.value.language, 'hi-IN');
      });
    }
  });

  group('an update across layout changes', () {
    testWidgets('a check that ends after the rotation still offers the update, '
        'and the download still ends in the installer', (t) async {
      final rig = await _pump(t, size: const Size(800, 1280));
      rig.updates
        ..release = _release
        ..checkGate = Completer<void>()
        ..downloadGate = Completer<void>();
      await _open(t, SettingsPage.updates);
      final page = t.element(find.byType(UpdatesPage));
      await t.tap(find.byKey(const Key('check-updates')));
      await t.pump();
      expect(rig.updates.checks, 1);
      await rig.resize(1280, 800);
      rig.updates.checkGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('Update available: v9.0.0'), findsOneWidget);
      await rig.resize(800, 1280);
      await t.tap(find.text('Update'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Downloading v9.0.0'), findsOneWidget);
      // Rotated and split while downloading; the progress bar is determinate.
      await rig.resize(1280, 800);
      await rig.resize(400, 640);
      await rig.resize(900, 800);
      await rig.resize(1280, 800);
      expect(find.text('Downloading v9.0.0'), findsOneWidget);
      expect(t.element(find.byType(UpdatesPage)), same(page));
      rig.updates.downloadGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('Downloading v9.0.0'), findsNothing);
      expect(rig.updates.downloads, 1);
      expect(rig.installer.installed, [
        '/nonexistent-a6/watchdog-9.0.0-arm64.apk',
      ]);
    });

    testWidgets('a download started on a pushed page ends after widening', (
      t,
    ) async {
      final rig = await _pump(t, size: const Size(400, 800));
      rig.updates
        ..release = _release
        ..downloadGate = Completer<void>();
      await _open(t, SettingsPage.updates);
      await t.tap(find.byKey(const Key('check-updates')));
      await t.pumpAndSettle();
      await t.tap(find.text('Update'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await rig.resize(1280, 800);
      rig.updates.downloadGate!.complete();
      await t.pumpAndSettle();
      expect(rig.installer.installed, hasLength(1));
      expect(rig.content.canPop(), isFalse);
    });

    testWidgets('two panes: a check goes on while another tab is shown', (
      t,
    ) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      rig.updates
        ..release = _release
        ..checkGate = Completer<void>();
      await _open(t, SettingsPage.updates);
      await t.tap(find.byKey(const Key('check-updates')));
      await t.pump();
      await rig.goTab(tabHome);
      await rig.resize(900, 800);
      rig.updates.checkGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('Update available: v9.0.0'), findsOneWidget);
    }, variant: pointer);
  });

  group('deep links', () {
    for (final (name, size) in [
      ('compact', const Size(400, 800)),
      ('narrow rail', const Size(900, 800)),
      ('two panes', const Size(1280, 800)),
    ]) {
      final paned = size.width == 1280;
      testWidgets('from a title page over another tab ($name)', (t) async {
        final rig = await _pump(t, size: size, openTab: false);
        unawaited(rig.content.push(page('title', route: titleRouteName)));
        await t.pumpAndSettle();
        await rig.deepLink(SettingsPage.tmdb);
        expect(rig.tab, tabSettings);
        expect(find.byType(TmdbPage), findsOneWidget);
        expect(find.byKey(const Key('tmdb-key-field')), findsOneWidget);
        expect(rig.c.read(settingsTargetProvider), isNull, reason: 'once');
        expect(find.text('page title'), findsNothing);
        expect(rig.content.canPop(), !paned);
        _expectHeading(t, SettingsPage.tmdb);
        if (!paned) {
          await rig.systemBack();
          expect(find.byType(TmdbPage), findsNothing);
          expect(_tile(SettingsPage.tmdb), findsOneWidget);
          // Plain visits do not open it again.
          await rig.goTab(tabHome);
          await rig.goTab(tabSettings);
          expect(find.byType(TmdbPage), findsNothing);
        }
      });

      testWidgets('to the page already open, then to another ($name)', (
        t,
      ) async {
        final rig = await _pump(t, size: size);
        await _open(t, SettingsPage.tmdb);
        final open = t.element(find.byType(TmdbPage));
        await rig.deepLink(SettingsPage.tmdb);
        expect(find.byType(TmdbPage), findsOneWidget);
        if (paned) expect(t.element(find.byType(TmdbPage)), same(open));
        rig.c.read(settingsTargetProvider.notifier).open(SettingsPage.about);
        await t.pumpAndSettle();
        expect(find.byType(AboutPage), findsOneWidget);
        expect(find.byType(TmdbPage), findsNothing);
        expect(rig.c.read(settingsTargetProvider), isNull);
        if (!paned) {
          // One page deep, not one per link.
          await rig.systemBack();
          expect(rig.content.canPop(), isFalse);
        }
      });

      testWidgets('waiting at start up ($name)', (t) async {
        final rig = await _pump(
          t,
          size: size,
          openTab: false,
          extra: [settingsTargetProvider.overrideWith(_Waiting.new)],
        );
        // Demo mode starts on this tab; going there by the chrome would close
        // whatever the link pushed.
        rig.c.read(navIndexProvider.notifier).go(tabSettings);
        await t.pumpAndSettle();
        expect(find.byType(LibraryPage), findsOneWidget);
        expect(rig.c.read(settingsTargetProvider), isNull);
        expect(rig.content.canPop(), !paned);
      });
    }
  });

  group('mouse and keyboard', () {
    testWidgets('Tab, arrows and Enter drive the list and the page', (t) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      await _tabTo(t, _tile(SettingsPage.playback));
      expect(_ringed(t, _tile(SettingsPage.playback)), isTrue);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(PlaybackPage), findsOneWidget);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(_focusIn(t, _tile(SettingsPage.library)), isTrue);
      expect(_ringed(t, _tile(SettingsPage.playback)), isFalse);
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(_focusIn(t, _tile(SettingsPage.playback)), isTrue);
      // Tab goes on from the list into the page.
      await _tabTo(t, find.byKey(const Key('external-player')));
      expect(_ringed(t, _ringAround('external-player')), isTrue);
      await press(t, LogicalKeyboardKey.enter);
      expect(rig.c.read(themeSettingsProvider).askExternalPlayer, isFalse);
      // A picker opens on the current choice; arrows and Enter pick.
      await _tabTo(t, find.byKey(const Key('preferred-audio')));
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        _focusIn(
          t,
          find.descendant(
            of: find.byType(Dialog),
            matching: find.widgetWithText(ListTile, 'No preference'),
          ),
        ),
        isTrue,
      );
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
      expect(rig.player.value.preferredAudio, isNotNull);
    }, variant: pointer);

    testWidgets('a pushed page: Tab to a group, Enter, Esc', (t) async {
      await _pump(t, size: const Size(900, 800));
      await _tabTo(t, _tile(SettingsPage.appearance));
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(AppearancePage), findsOneWidget);
      await _tabTo(t, find.byKey(const Key('theme-dark')));
      expect(_ringed(t, find.byKey(const Key('theme-dark'))), isTrue);
      await press(t, LogicalKeyboardKey.enter);
      await press(t, LogicalKeyboardKey.escape);
      expect(find.byType(AppearancePage), findsNothing);
      expect(
        find.descendant(
          of: _tile(SettingsPage.appearance),
          matching: find.text('Dark'),
        ),
        findsOneWidget,
      );
    }, variant: pointer);

    testWidgets('the mouse shows a hand over a group', (t) async {
      await _pump(t, size: const Size(1280, 800));
      final mouse = await t.createGesture(
        kind: PointerDeviceKind.mouse,
        pointer: 1,
      );
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(_tile(SettingsPage.library)));
      await t.pumpAndSettle();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.click,
      );
    }, variant: pointer);

    testWidgets('no focus border under touch', (t) async {
      await _pump(t, size: const Size(1280, 800));
      await t.tap(_tile(SettingsPage.playback));
      await t.pumpAndSettle();
      // Only the selection border, which is part of the card itself.
      expect(_ringed(t, _tile(SettingsPage.library)), isFalse);
    });
  });

  group('pages', () {
    testWidgets('a value sits beside its title, or under it when it would '
        'take more than half the row', (t) async {
      Widget row(double width) => host(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: const SettingsValueTile(
                tileKey: Key('row'),
                title: 'Title',
                value: 'abcdefghij',
                subtitle: Text('note'),
              ),
            ),
          ),
        ),
      );
      ListTile tile() => t.widget<ListTile>(find.byKey(const Key('row')));
      await t.pumpWidget(row(400));
      expect(tile().trailing, isNotNull);
      await t.pumpWidget(row(200));
      expect(tile().trailing, isNull);
      expect(find.text('abcdefghij'), findsOneWidget);
      expect(find.text('note'), findsOneWidget);
    });

    testWidgets('theme: three pills on a row, choosing marks the summary', (
      t,
    ) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      int inFirstRow() {
        final pills = [
          for (final c in ThemeChoice.values)
            find.byKey(Key('theme-${c.name}')),
        ];
        final top = t.getTopLeft(pills.first).dy;
        return pills.where((f) => t.getTopLeft(f).dy == top).length;
      }

      expect(inFirstRow(), 3);
      // Picking works in the pane and the choice is marked in the summary.
      await t.tap(find.byKey(const Key('theme-dark')));
      await t.pumpAndSettle();
      expect(rig.c.read(paletteProvider).id, 'dark');
      expect(
        find.descendant(
          of: _tile(SettingsPage.appearance),
          matching: find.text('Dark'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('theme: a phone at double text size wraps the pills', (
      t,
    ) async {
      await _pump(t, size: const Size(360, 800), textScale: 2);
      await _open(t, SettingsPage.appearance);
      final tops = {
        for (final c in ThemeChoice.values)
          t.getTopLeft(find.byKey(Key('theme-${c.name}'))).dy,
      };
      expect(tops.length, greaterThan(1));
      expect(t.takeException(), isNull);
    });

    testWidgets('About: the TMDB logo is small, unstretched and not '
        'recoloured, and the notice is there', (t) async {
      for (final size in [const Size(360, 640), const Size(1920, 1080)]) {
        final rig = await _pump(t, size: size);
        await _open(t, SettingsPage.about);
        await _show(t, SettingsPage.about, 'tmdb-attribution');
        final logo = find.byKey(const Key('tmdb-logo'));
        expect(t.widget<SvgPicture>(logo).colorFilter, isNull);
        final s = t.getSize(logo);
        expect(s.height, 14);
        expect(
          s.width / s.height,
          moreOrLessEquals(273.42 / 35.52, epsilon: .1),
        );
        expect(find.text(tmdbAttribution), findsOneWidget);
        expect(rig.c.read(settingsTargetProvider), isNull);
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a saved key is never shown, in any layout', (t) async {
      final rig = await _pump(t, size: const Size(1280, 800));
      await _open(t, SettingsPage.tmdb);
      final field = find.byKey(const Key('tmdb-key-field'));
      expect(t.widget<TextField>(field).obscureText, isTrue);
      await t.enterText(field, fakeKey);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(await rig.tmdb.readCredential(), fakeKey);
      for (final width in [1280.0, 900.0, 400.0]) {
        await rig.resize(width, 800);
        expect(find.text('Key saved'), findsWidgets);
        expect(t.widget<TextField>(field).controller!.text, isEmpty);
        expect(find.textContaining(fakeKey), findsNothing);
      }
    });
  });
}
