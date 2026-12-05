import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/ui/adaptive_panel.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/home/home_filter.dart';
import 'package:watchdog/features/index/index_service.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/platform/platform_api.dart';

import 'harness.dart';
import 'shell_harness.dart';

const _running = [
  DownloadProgress(id: 'a', filename: 'a.mkv', state: DownloadState.running),
  DownloadProgress(id: 'b', filename: 'b.mkv', state: DownloadState.paused),
  DownloadProgress(id: 'c', filename: 'c.mkv', state: DownloadState.complete),
];

double _width(WidgetTester t, Finder f) => t.getSize(f).width;
double _height(WidgetTester t, Finder f) => t.getSize(f).height;

/// The content area (the tab stack fills it).
Finder get _content => find.byType(IndexedStack);

void _expectChrome(WidgetTester t, Size size, Chrome chrome) {
  final why = '$size';
  final short = size.height < 500;
  expect(
    bottomBar,
    chrome == Chrome.compact ? findsOneWidget : findsNothing,
    reason: why,
  );
  expect(
    topBar,
    chrome == Chrome.compact ? findsNothing : findsOneWidget,
    reason: why,
  );
  expect(
    find.byKey(const Key('top-search'), skipOffstage: false),
    chrome == Chrome.compact ? findsNothing : findsOneWidget,
    reason: why,
  );
  expect(rail, chrome == Chrome.rail ? findsOneWidget : findsNothing);
  expect(guide, chrome == Chrome.guide ? findsOneWidget : findsNothing);
  switch (chrome) {
    case Chrome.compact:
      expect(_height(t, bottomBar), short ? 56 : 72, reason: why);
      expect(_width(t, _content), size.width, reason: why);
    case Chrome.rail:
      expect(_width(t, rail), Dim.rail, reason: why);
      expect(_width(t, _content), size.width - Dim.rail, reason: why);
      expect(_height(t, topBar), short ? 48 : 56, reason: why);
    case Chrome.guide:
      expect(_width(t, guide), Dim.guide, reason: why);
      expect(_width(t, _content), size.width - Dim.guide, reason: why);
      expect(_height(t, topBar), short ? 48 : 56, reason: why);
  }
}

void main() {
  group('chrome by window and input', () {
    testWidgets('touch: a phone is compact in either orientation', (t) async {
      final rig = await pumpShell(t);
      for (final size in touchSizes) {
        await rig.resize(size);
        _expectChrome(t, size, switch (size) {
          Size(width: 800, height: 1280) => Chrome.rail,
          Size(width: 1280, height: 800) => Chrome.guide,
          _ => Chrome.compact,
        });
      }
      // Phone landscape: wider than 640, still no sidebar.
      await rig.resize(const Size(915, 412));
      expect(rail, findsNothing);
      expect(guide, findsNothing);
      expect(bottomBar, findsOneWidget);
    });

    testWidgets('pointer: width alone decides', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      for (final size in pointerSizes) {
        await rig.resize(size);
        _expectChrome(
          t,
          size,
          size.width < 640
              ? Chrome.compact
              : size.width < 1200
              ? Chrome.rail
              : Chrome.guide,
        );
      }
    }, variant: pointer);

    testWidgets('the bottom bar has the four destinations', (t) async {
      final rig = await pumpShell(t);
      expect(find.byType(NavigationDestination), findsNWidgets(4));
      for (final (i, label) in [
        'Home',
        'Search',
        'Downloads',
        'Settings',
      ].indexed) {
        await t.tap(inside(bottomBar, label));
        await t.pumpAndSettle();
        expect(rig.tab, i);
        expect(find.text('tab $i row 1'), findsOneWidget);
      }
    });
  });

  for (final shape in ShapeMode.values) {
    for (final scale in [1.0, ...textScales]) {
      Future<void> matrix(WidgetTester t, List<Size> sizes) async {
        final rig = await pumpShell(
          t,
          size: sizes.first,
          shape: shape,
          textScale: scale,
          state: indexing,
          downloads: _running,
        );
        for (final size in sizes) {
          final why = '$size';
          await rig.resize(size, textScale: scale);
          expect(t.takeException(), isNull, reason: why);
          if (rail.evaluate().isNotEmpty) {
            expect(_width(t, rail), Dim.rail, reason: why);
            await t.tap(menuButton);
            await t.pumpAndSettle();
            expect(drawer, findsOneWidget, reason: why);
            expect(t.takeException(), isNull, reason: 'drawer $why');
            await t.tap(find.byKey(const Key('drawer-close')));
            await t.pumpAndSettle();
          }
          await rig.push(page('title', route: titleRouteName));
          expect(t.takeException(), isNull, reason: 'title page $why');
          rig.content.pop();
          await t.pumpAndSettle();
        }
      }

      testWidgets('no overflow: ${shape.name}, text x$scale, touch', (t) async {
        await matrix(t, touchSizes);
      });
      testWidgets('no overflow: ${shape.name}, text x$scale, pointer', (
        t,
      ) async {
        await matrix(t, pointerSizes);
      }, variant: pointer);
    }
  }

  testWidgets('every palette draws both wide chromes', (t) async {
    for (final palette in allPalettes) {
      final rig = await pumpShell(
        t,
        size: const Size(1280, 720),
        palette: palette,
        state: indexing,
        downloads: _running,
      );
      expect(guide, findsOneWidget);
      await rig.resize(const Size(800, 600));
      expect(rail, findsOneWidget);
      expect(t.takeException(), isNull, reason: palette.id);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: pointer);

  testWidgets('resizing never remounts tabs, scroll, text or a page', (
    t,
  ) async {
    final rig = await pumpShell(t, size: const Size(1280, 720));
    await t.tap(inside(guide, 'Downloads'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('field-2')), 'kept');
    await t.drag(find.byKey(const Key('list-2')), const Offset(0, -600));
    await t.pumpAndSettle();
    final scrolled = find.text('tab 2 row 15');
    expect(scrolled, findsOneWidget);

    await rig.push(page('kept page'));
    await t.enterText(find.byKey(const Key('page-field-kept page')), 'typed');
    final state = t.state(find.byType(EditableText).last);

    for (final size in const [
      Size(800, 600),
      Size(400, 800),
      Size(2560, 1440),
      Size(640, 480),
      Size(1280, 720),
    ]) {
      await rig.resize(size);
      expect(find.text('page kept page'), findsOneWidget, reason: '$size');
      expect(find.text('typed'), findsOneWidget, reason: '$size');
      expect(t.state(find.byType(EditableText).last), same(state));
    }
    await rig.setFullscreen(true);
    expect(t.state(find.byType(EditableText).last), same(state));
    await rig.setFullscreen(false);

    rig.content.pop();
    await t.pumpAndSettle();
    expect(rig.tab, tabDownloads);
    expect(find.text('kept'), findsOneWidget);
    expect(scrolled, findsOneWidget);
    expect(mounts, {0: 1, 1: 1, 2: 1, 3: 1});
  }, variant: pointer);

  testWidgets('fullscreen hides all chrome in every layout', (t) async {
    final rig = await pumpShell(t, size: const Size(1280, 720));
    for (final size in const [
      Size(1280, 720),
      Size(800, 600),
      Size(400, 800),
    ]) {
      await rig.resize(size);
      await rig.setFullscreen(true);
      for (final chrome in [topBar, rail, guide, bottomBar, drawer]) {
        expect(chrome, findsNothing, reason: '$size');
      }
      expect(t.getSize(_content), size);
      await rig.setFullscreen(false);
      expect(t.getSize(_content), isNot(size));
    }
    expect(mounts.values, everyElement(1));
  }, variant: pointer);

  group('Android back', () {
    testWidgets('pops the page, then leaves the app at the root', (t) async {
      final rig = await pumpShell(t);
      await t.tap(find.text('tab 0 row 0'));
      await t.pumpAndSettle();
      await rig.push(page('second'));
      await rig.systemBack();
      expect(find.text('page from tab 0'), findsOneWidget);
      await rig.systemBack();
      expect(find.text('tab 0 row 1'), findsOneWidget);
      expect(rig.appExits, 0);
      await rig.systemBack();
      expect(rig.appExits, 1);
    });

    testWidgets('a page in fullscreen leaves fullscreen first', (t) async {
      final rig = await pumpShell(t);
      await rig.push(page('video', route: titleRouteName));
      await rig.setFullscreen(true);
      await rig.systemBack();
      expect(rig.fullscreen, isFalse);
      expect(find.text('page video'), findsOneWidget);
      await rig.systemBack();
      expect(find.text('page video'), findsNothing);
      expect(rig.appExits, 0);
    });

    testWidgets('a sheet covers the bottom bar and closes first', (t) async {
      final rig = await pumpShell(t);
      Future<void> open() async {
        unawaited(
          showAdaptivePanel<void>(
            rig.nav.content.currentContext!,
            isScrollControlled: true,
            builder: (_) => const SizedBox(
              width: double.infinity,
              height: 300,
              child: Text('sheet'),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      final downloads = t.getCenter(inside(bottomBar, 'Downloads'));
      await open();
      expect(t.getBottomLeft(find.byType(BottomSheet)).dy, 800);
      await t.tapAt(downloads);
      await t.pumpAndSettle();
      expect(rig.tab, tabHome, reason: 'the bar is underneath');
      expect(find.text('sheet'), findsOneWidget);

      await rig.systemBack();
      expect(find.text('sheet'), findsNothing);
      await rig.push(page('under'));
      await open();
      await rig.systemBack();
      expect(find.text('sheet'), findsNothing);
      expect(find.text('page under'), findsOneWidget);
      await rig.systemBack();
      expect(find.text('page under'), findsNothing);
      expect(rig.appExits, 0);
    });

    testWidgets('an open drawer closes before the page', (t) async {
      // A tablet in portrait: the rail layout.
      final rig = await pumpShell(t, size: const Size(800, 1280));
      for (final withPage in [false, true]) {
        if (withPage) await rig.push(page('under'));
        await t.tap(menuButton);
        await t.pumpAndSettle();
        expect(drawer, findsOneWidget);
        await rig.systemBack();
        expect(drawer, findsNothing);
        expect(rig.appExits, 0);
        if (withPage) expect(find.text('page under'), findsOneWidget);
      }
      await rig.systemBack();
      expect(find.text('page under'), findsNothing);
      await rig.systemBack();
      expect(rig.appExits, 1);
    });
  });

  group('compact', () {
    testWidgets('the bottom bar hides under a pushed page only', (t) async {
      final rig = await pumpShell(t);
      await rig.push(page('a'));
      expect(bottomBar, findsNothing);
      rig.content.pop();
      await t.pumpAndSettle();
      expect(bottomBar, findsOneWidget);

      // A popup on the content navigator is not a page.
      unawaited(
        showMenu<int>(
          context: rig.nav.content.currentContext!,
          position: const RelativeRect.fromLTRB(10, 10, 10, 10),
          items: const [PopupMenuItem(value: 1, child: Text('entry'))],
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('entry'), findsOneWidget);
      expect(bottomBar, findsOneWidget);
      await rig.systemBack();
      expect(find.text('entry'), findsNothing);

      // A replaced page still counts as one page.
      await rig.push(page('b'));
      unawaited(rig.content.pushReplacement(page('c')));
      await t.pumpAndSettle();
      expect(bottomBar, findsNothing);
      rig.content.pop();
      await t.pumpAndSettle();
      expect(bottomBar, findsOneWidget);
    });

    testWidgets('toasts sit above the bar and survive a root push', (t) async {
      final rig = await pumpShell(t);
      final context = t.element(find.text('tab 0 row 1'));
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('toast')));
      await t.pumpAndSettle();
      expect(find.text('toast'), findsOneWidget);
      expect(
        t.getBottomLeft(find.byType(SnackBar)).dy,
        lessThanOrEqualTo(t.getTopLeft(bottomBar).dy),
      );
      // As the player is pushed.
      unawaited(
        Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('player')),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('player'), findsOneWidget);
      await rig.systemBack();
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
    });

    testWidgets('unfinished downloads are counted on the bar', (t) async {
      await pumpShell(t, downloads: _running);
      expect(inside(bottomBar, '2'), findsOneWidget);
    });

    testWidgets('no badge without unfinished downloads', (t) async {
      await pumpShell(t);
      expect(find.byKey(const Key('download-count')), findsNothing);
    });
  });

  group('wide chrome', () {
    testWidgets('a guide destination pops the pages and switches', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      await rig.push(page('a'));
      await rig.push(page('b'));
      await t.tap(inside(guide, 'Settings'));
      await t.pumpAndSettle();
      expect(find.text('page a'), findsNothing);
      expect(find.text('page b'), findsNothing);
      expect(rig.tab, tabSettings);
    }, variant: pointer);

    testWidgets('a rail destination does too', (t) async {
      final rig = await pumpShell(t, size: const Size(900, 700));
      await rig.push(page('a'));
      await t.tap(inside(rail, 'Search'));
      await t.pumpAndSettle();
      expect(find.text('page a'), findsNothing);
      expect(rig.tab, tabSearch);
      // Wide: the tab shows no box of its own, the top bar has it.
      expect(find.byKey(const Key('tab-search')), findsNothing);
    }, variant: pointer);

    testWidgets('categories: A-Z with counts; a click picks the chip', (
      t,
    ) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      expect(inside(guide, 'Categories'), findsOneWidget);
      expect(inside(guide, '14,832'), findsOneWidget);
      expect(inside(guide, '900'), findsOneWidget);
      expect(
        t.getTopLeft(inside(guide, 'Anime')).dy,
        lessThan(t.getTopLeft(inside(guide, 'English Movies')).dy),
      );
      final ref = t.element(guide);
      await rig.goTab(tabSettings);
      rig.container.read(homeKindProvider.notifier).set(TitleKind.series);
      await rig.push(page('a'));
      await t.tap(find.byKey(const Key('guide-category-1')));
      await t.pumpAndSettle();
      expect(ref.mounted, isTrue);
      expect(find.text('page a'), findsNothing);
      expect(rig.tab, tabHome);
      expect(rig.container.read(selectedCategoryProvider), 1);
      expect(rig.container.read(homeKindProvider), isNull);
    }, variant: pointer);

    testWidgets('the selected category is marked for screen readers', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await pumpShell(t, size: const Size(1280, 720));
      await t.tap(find.byKey(const Key('guide-category-2')));
      await t.pumpAndSettle();
      // One node per row: name and count together.
      expect(
        t.getSemantics(inside(guide, 'Anime')),
        isSemantics(label: 'Anime\n900', isSelected: true, isButton: true),
      );
      expect(
        t.getSemantics(inside(guide, 'English Movies')),
        isSemantics(
          label: 'English Movies\n14,832',
          isSelected: false,
          isButton: true,
        ),
      );
      handle.dispose();
    }, variant: pointer);

    testWidgets('screen readers reach the chrome beside the content', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final rig = await pumpShell(t, size: const Size(1280, 720));
      for (final withPage in [false, true]) {
        if (withPage) await rig.push(page('a'));
        expect(find.semantics.byLabel('Anime\n900'), findsOne);
        expect(find.semantics.byLabel('watchdog'), findsOne);
        expect(
          find.semantics.byPredicate((n) => n.tooltip.contains('Ctrl+B')),
          findsOne,
        );
        expect(
          find.semantics.byLabel(withPage ? 'page a' : 'tab 0 row 1'),
          findsOne,
        );
      }
      rig.content.pop();
      for (final size in const [Size(800, 600), Size(400, 800)]) {
        // The rail, then the bottom bar.
        await rig.resize(size);
        expect(
          find.semantics.byLabel(RegExp('^Settings')),
          findsOne,
          reason: '$size',
        );
      }
      handle.dispose();
    }, variant: pointer);

    testWidgets('the guide collapses to the rail and stays so', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      await t.tap(menuButton);
      await t.pumpAndSettle();
      expect(guide, findsNothing);
      expect(rail, findsOneWidget);
      expect(drawer, findsNothing);
      expect(rig.prefs.value.guideCollapsed, isTrue);
      await t.tap(menuButton);
      await t.pumpAndSettle();
      expect(guide, findsOneWidget);
      expect(rig.prefs.value.guideCollapsed, isFalse);
    }, variant: pointer);

    testWidgets('a remembered collapse applies on start', (t) async {
      await pumpShell(t, size: const Size(1280, 720), collapsed: true);
      expect(rail, findsOneWidget);
      expect(guide, findsNothing);
    }, variant: pointer);

    testWidgets('rail: the menu opens the guide as a drawer', (t) async {
      final rig = await pumpShell(
        t,
        size: const Size(900, 700),
        downloads: _running,
      );
      expect(inside(rail, '2'), findsOneWidget);
      await t.tap(menuButton);
      await t.pumpAndSettle();
      expect(inside(drawer, 'Categories'), findsOneWidget);
      expect(inside(drawer, '2'), findsOneWidget);
      await t.tap(inside(drawer, 'Anime'));
      await t.pumpAndSettle();
      expect(drawer, findsNothing);
      expect(rig.container.read(selectedCategoryProvider), 2);
      await t.tap(menuButton);
      await t.pumpAndSettle();
      await t.tap(inside(drawer, 'Downloads'));
      await t.pumpAndSettle();
      expect(drawer, findsNothing);
      expect(rig.tab, tabDownloads);
      expect(rig.prefs.value.guideCollapsed, isFalse);
    }, variant: pointer);

    testWidgets('title page: guide and rail hide, the menu opens a drawer', (
      t,
    ) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      for (final size in const [Size(1280, 720), Size(900, 700)]) {
        await rig.resize(size);
        await rig.push(page('movie', route: titleRouteName));
        expect(guide, findsNothing);
        expect(rail, findsNothing);
        expect(topBar, findsOneWidget);
        expect(t.getSize(find.byType(FakePage)).width, size.width);
        await t.tap(menuButton);
        await t.pumpAndSettle();
        expect(inside(drawer, 'English Movies'), findsOneWidget);
        await t.tap(find.byKey(const Key('drawer-close')));
        await t.pumpAndSettle();
        expect(drawer, findsNothing);
        expect(rig.prefs.value.guideCollapsed, isFalse);

        // A popup over it keeps it a title page; another page does not.
        unawaited(
          showMenu<int>(
            context: rig.nav.content.currentContext!,
            position: const RelativeRect.fromLTRB(10, 10, 10, 10),
            items: const [PopupMenuItem(value: 1, child: Text('entry'))],
          ),
        );
        await t.pumpAndSettle();
        expect(guide, findsNothing);
        expect(rail, findsNothing);
        rig.content.pop();
        await t.pumpAndSettle();
        await rig.push(page('other'));
        expect(size.width >= 1200 ? guide : rail, findsOneWidget);
        rig.content.pop();
        await t.pumpAndSettle();
        expect(rail, findsNothing);
        rig.content.pop();
        await t.pumpAndSettle();
        expect(size.width >= 1200 ? guide : rail, findsOneWidget);
      }
    }, variant: pointer);

    testWidgets('a drawer left behind by a resize closes for good', (t) async {
      final rig = await pumpShell(t, size: const Size(900, 700));
      for (final other in const [Size(1280, 720), Size(400, 800)]) {
        await t.tap(menuButton);
        await t.pumpAndSettle();
        expect(drawer, findsOneWidget);
        await rig.resize(other);
        expect(drawer, findsNothing, reason: '$other');
        await rig.resize(const Size(900, 700));
        expect(drawer, findsNothing, reason: 'back from $other');
      }
      await t.tap(menuButton);
      await t.pumpAndSettle();
      await rig.setFullscreen(true);
      expect(drawer, findsNothing);
    }, variant: pointer);

    testWidgets('top bar: back and the name', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      expect(t.widget<IconButton>(backButton).onPressed, isNull);
      expect(find.byType(BackButton), findsNothing);
      await rig.goTab(tabSettings);
      await rig.push(page('a'));
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('page a'), findsNothing);
      expect(rig.tab, tabSettings);
      await rig.push(page('b'));
      await t.tap(find.byKey(const Key('shell-home')));
      await t.pumpAndSettle();
      expect(find.text('page b'), findsNothing);
      expect(rig.tab, tabHome);
      expect(inside(topBar, 'Offline'), findsOneWidget);
    }, variant: pointer);

    testWidgets('top bar back leaves fullscreen state to ShellNav', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      await rig.push(page('video', route: titleRouteName));
      await rig.setFullscreen(true);
      expect(backButton, findsNothing);
      expect(rig.exits, 0);
    }, variant: pointer);

    testWidgets('refresh button: pointer, off title pages', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      final refresh = find.byKey(const Key('shell-refresh'));
      await t.tap(refresh);
      await t.pumpAndSettle();
      expect(rig.index.reindexed, 1);
      rig.index.emit(indexing);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(t.widget<IconButton>(refresh).onPressed, isNull);
      await rig.push(page('movie', route: titleRouteName));
      expect(refresh, findsNothing);
    }, variant: pointer);

    testWidgets('no refresh button on a touch tablet', (t) async {
      await pumpShell(t, size: const Size(1280, 800));
      expect(guide, findsOneWidget);
      expect(find.byKey(const Key('shell-refresh')), findsNothing);
    });

    testWidgets('the bar takes the top inset from the content', (t) async {
      final rig = await pumpShell(t, size: const Size(800, 1280));
      t.view.padding = const FakeViewPadding(top: 40, bottom: 24);
      t.view.viewPadding = const FakeViewPadding(top: 40, bottom: 24);
      await t.pumpAndSettle();
      await rig.push(page('a'));
      MediaQueryData media() => MediaQuery.of(t.element(find.text('page a')));
      expect(_height(t, topBar), 56 + 40);
      expect(media().padding.top, 0);
      expect(media().padding.bottom, 24);
      expect(media().size, const Size(800, 1280));
      await rig.resize(const Size(400, 800));
      expect(media().padding.top, 40);
      await rig.resize(const Size(800, 1280));
      await rig.setFullscreen(true);
      expect(media().padding.top, 40);
    });
  });

  group('index chip', () {
    final chip = find.byKey(const Key('index-chip'));

    testWidgets('guide: with the count; tap opens the sheet', (t) async {
      await pumpShell(t, size: const Size(1280, 720), state: indexing);
      expect(inside(topBar, '18,400 / ~39,000'), findsOneWidget);
      expect(
        t.widget<Tooltip>(
          find.ancestor(of: chip, matching: find.byType(Tooltip)),
        ),
        isA<Tooltip>().having(
          (w) => w.message,
          'message',
          'Updating library 18,400 / ~39,000 titles',
        ),
      );
      expect(
        t
            .widget<LinearProgressIndicator>(
              find.descendant(
                of: chip,
                matching: find.byType(LinearProgressIndicator),
              ),
            )
            .value,
        closeTo(18400 / 39000, 0.001),
      );
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('index-sheet-title')), findsOneWidget);
    }, variant: pointer);

    testWidgets('rail: no count', (t) async {
      await pumpShell(t, size: const Size(800, 1280), state: indexing);
      expect(chip, findsOneWidget);
      expect(find.text('18,400 / ~39,000'), findsNothing);
    });

    testWidgets('compact has none (the banner is the pages\')', (t) async {
      await pumpShell(t, state: indexing);
      expect(chip, findsNothing);
    });

    testWidgets('shows and hides with a run, debounced', (t) async {
      final rig = await pumpShell(t, size: const Size(1280, 720));
      expect(chip, findsNothing);
      rig.index.emit(indexing);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump(const Duration(milliseconds: 100));
      expect(chip, findsNothing);
      await t.pump(const Duration(milliseconds: 300));
      expect(chip, findsOneWidget);
      rig.index.emit(
        const IndexState(
          phase: IndexPhase.done,
          hasUsableData: true,
          outcome: IndexOutcome.success,
        ),
      );
      await t.pump(const Duration(milliseconds: 1));
      await t.pump(const Duration(milliseconds: 100));
      expect(chip, findsOneWidget);
      await t.pump(const Duration(milliseconds: 300));
      expect(chip, findsNothing);
      await t.pumpAndSettle();
    });
  });
}
