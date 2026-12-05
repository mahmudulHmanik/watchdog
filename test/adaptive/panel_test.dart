import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:watchdog/core/ui/adaptive_panel.dart';
import 'package:watchdog/features/home/ui/category_picker.dart';
import 'package:watchdog/features/index/ui/index_sheet.dart';
import 'package:watchdog/features/player/domain/subtitle_style.dart';
import 'package:watchdog/features/player/player_session.dart';
import 'package:watchdog/features/player/ui/track_sheet.dart';
import 'package:watchdog/features/search/ui/facet_sheet.dart';
import 'package:watchdog/features/settings/ui/playback_page.dart';
import 'package:watchdog/features/settings/ui/tmdb_page.dart';
import 'package:watchdog/features/title/ui/file_actions_sheet.dart';
import 'package:watchdog/features/title/ui/tmdb_match_sheet.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';
import 'package:watchdog/tmdb/tmdb_settings.dart';

import '../ui/fakes.dart';
import '../ui/tmdb_helpers.dart';
import 'harness.dart';

// Just enough of a session for the two player panels (no media_kit Player).
class _Streams implements PlayerStream {
  @override
  Stream<Tracks> get tracks => const Stream.empty();
  @override
  Stream<Track> get track => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Player implements Player {
  @override
  PlayerState get state => const PlayerState();
  @override
  PlayerStream get stream => _Streams();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Session implements PlayerSession {
  @override
  Player get player => _Player();
  @override
  final ValueNotifier<SubtitleStyle> subStyle = ValueNotifier(
    const SubtitleStyle(),
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

final _title = mkTitle(1, 'The Matrix', year: 1999);

/// One of the app's picker call sites and the flags its sheet has always had.
class _Site {
  const _Site(
    this.name, {
    this.open,
    this.page,
    this.tapKey,
    this.scroll = false,
    this.safe = false,
    this.maxWidth = 560,
  });
  final String name;

  /// Either a function to call, or a [page] with a [tapKey] to tap.
  final void Function(BuildContext, WidgetRef)? open;
  final Widget? page;
  final String? tapKey;
  final bool scroll, safe;
  final double maxWidth;
}

final _sites = [
  _Site(
    'facet filter',
    scroll: true,
    open: (c, _) => unawaited(
      showFacetSheet<int>(
        c,
        title: 'Year',
        options: Future.value(const [FacetOption('2021', 2021)]),
        selected: const {},
      ),
    ),
  ),
  _Site(
    'category',
    scroll: true,
    open: (c, ref) => unawaited(showCategorySheet(c, ref)),
  ),
  _Site(
    'index progress',
    scroll: true,
    maxWidth: 640,
    open: (c, _) => unawaited(showIndexSheet(c)),
  ),
  _Site(
    'file actions',
    scroll: true,
    open: (c, ref) => unawaited(
      showFileActions(
        c,
        ref,
        title: _title,
        file: mkFile(11, 1, 'm.mkv'),
        watched: false,
      ),
    ),
  ),
  _Site(
    'TMDB match',
    scroll: true,
    safe: true,
    maxWidth: 640,
    open: (c, _) => unawaited(showTmdbMatchSheet(c, _title)),
  ),
  const _Site(
    'preferred audio',
    page: PlaybackPage(),
    tapKey: 'preferred-audio',
  ),
  const _Site(
    'TMDB language',
    scroll: true,
    page: TmdbPage(),
    tapKey: 'tmdb-language',
  ),
  _Site(
    'tracks',
    scroll: true,
    safe: true,
    open: (c, _) => unawaited(showTrackSheet(c, _Session())),
  ),
  _Site(
    'subtitle style',
    safe: true,
    open: (c, _) => unawaited(showSubtitleStyleSheet(c, _Session())),
  ),
];

List<Override> _overrides() => [
  ...testOverrides(FakeRepository(), FakePlatform()),
  tmdbSettingsStoreProvider.overrideWithValue(
    MemoryTmdbSettingsStore(credential: fakeKey),
  ),
  tmdbHttpClientProvider.overrideWithValue(
    MockClient((_) async => jsonResp({}, 404)),
  ),
];

late BuildContext _context;
late WidgetRef _ref;
late NavigatorState _root;

/// [page] inside a nested navigator, as pages are under the shell.
Future<void> _pump(WidgetTester t, [Widget? page]) async {
  await t.pumpWidget(
    host(
      overrides: _overrides(),
      Navigator(
        key: const ValueKey('nested'),
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => Consumer(
            builder: (context, ref, _) {
              _context = context;
              _ref = ref;
              _root = Navigator.of(context, rootNavigator: true);
              expect(Navigator.of(context), isNot(same(_root)));
              return page ?? const Scaffold();
            },
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _openSite(WidgetTester t, _Site s) async {
  await _pump(t, s.page);
  if (s.tapKey != null) {
    final row = find.byKey(Key(s.tapKey!));
    await t.scrollUntilVisible(
      row,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
  } else {
    s.open!(_context, _ref);
  }
  await t.pumpAndSettle();
}

ModalRoute<Object?> _routeOf(WidgetTester t, Type panel) =>
    ModalRoute.of(t.element(find.byType(panel)))!;

/// The visible surface of a sheet or dialog.
Rect _surface(WidgetTester t, Type panel) => t.getRect(
  find
      .descendant(of: find.byType(panel), matching: find.byType(Material))
      .first,
);

void main() {
  group('touch: a sheet with the flags it had, on the root navigator', () {
    for (final s in _sites) {
      testWidgets(s.name, (t) async {
        useView(t, const Size(400, 800));
        await _openSite(t, s);
        expect(find.byType(Dialog), findsNothing);
        final route =
            _routeOf(t, BottomSheet) as ModalBottomSheetRoute<Object?>;
        expect(route.isScrollControlled, s.scroll);
        expect(route.useSafeArea, s.safe);
        expect(route.navigator, same(_root));
        expect(_surface(t, BottomSheet).width, 400);
        expect(t.takeException(), isNull);
      });
    }
  });

  group('touch: the safe-area sheets stay below the status bar', () {
    for (final s in _sites.where((s) => s.safe)) {
      testWidgets(s.name, (t) async {
        useView(t, const Size(400, 400));
        // An exaggerated inset: without useSafeArea every sheet would cross it.
        t.view.padding = const FakeViewPadding(top: 200);
        t.view.viewPadding = const FakeViewPadding(top: 200);
        await _openSite(t, s);
        expect(
          t.getTopLeft(find.byType(BottomSheet)).dy,
          greaterThanOrEqualTo(200),
        );
        expect(t.takeException(), isNull);
      });
    }
  });

  testWidgets('touch: a tablet sheet is 640 wide and centred', (t) async {
    useView(t, const Size(800, 1280));
    await _openSite(t, _sites.first);
    final r = _surface(t, BottomSheet);
    expect(r.width, 640);
    expect(r.center.dx, 400);
  });

  testWidgets('touch: a phone in landscape keeps the full width', (t) async {
    useView(t, const Size(915, 412));
    await _openSite(t, _sites.first);
    expect(_surface(t, BottomSheet).width, 915);
  });

  group('pointer: a centred dialog on the root navigator', () {
    for (final s in _sites) {
      testWidgets(s.name, (t) async {
        useView(t, const Size(1280, 800));
        await _openSite(t, s);
        expect(find.byType(BottomSheet), findsNothing);
        expect(_routeOf(t, Dialog), isA<DialogRoute<Object?>>());
        expect(_routeOf(t, Dialog).navigator, same(_root));
        final box = _surface(t, Dialog);
        expect(box.width, s.maxWidth);
        expect(box.center.dx, 640);
        expect(t.takeException(), isNull);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
      }, variant: pointer);
    }
  });

  group('pointer: every panel fits small windows and large text', () {
    for (final (size, scale) in [
      (const Size(360, 480), 1.0),
      (const Size(800, 400), 1.0),
      (const Size(360, 480), 1.3),
      (const Size(360, 480), 2.0),
      (const Size(800, 400), 2.0),
    ]) {
      testWidgets('$size x$scale', (t) async {
        for (final s in _sites.where((s) => s.page == null)) {
          useView(t, size, textScale: scale);
          await _openSite(t, s);
          expect(find.byType(Dialog), findsOneWidget, reason: s.name);
          expect(t.takeException(), isNull, reason: s.name);
          _root.pop();
          await t.pumpAndSettle();
        }
      }, variant: pointer);
    }
  });

  testWidgets('pointer: the index panel hugs its content', (t) async {
    useView(t, const Size(1280, 800));
    await _openSite(t, _sites.firstWhere((s) => s.name == 'index progress'));
    expect(t.getSize(find.byType(IndexSheet)).height, lessThan(400));
  }, variant: pointer);

  testWidgets('pointer: a picker returns its value', (t) async {
    useView(t, const Size(1280, 800));
    await _pump(t);
    final result = showFacetSheet<int>(
      _context,
      title: 'Year',
      options: Future.value(const [FacetOption('2021', 2021)]),
      selected: const {},
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('facet-2021')));
    await t.tap(find.text('Show results'));
    await t.pumpAndSettle();
    expect(await result, {2021});
  }, variant: pointer);

  testWidgets('defaults: not scroll controlled, no safe area', (t) async {
    await _pump(t);
    unawaited(
      showAdaptivePanel<void>(_context, builder: (_) => const Text('x')),
    );
    await t.pumpAndSettle();
    final route = _routeOf(t, BottomSheet) as ModalBottomSheetRoute<Object?>;
    expect((route.isScrollControlled, route.useSafeArea), (false, false));
  });

  testWidgets('a category panel lists the library categories', (t) async {
    await _pump(t);
    unawaited(showCategorySheet(_context, _ref));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('category-all')), findsOneWidget);
  }, variant: pointer);
}
