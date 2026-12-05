import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/ui/horizontal_rail.dart';
import 'package:watchdog/core/ui/hover_frame.dart';
import 'package:watchdog/core/ui/page_scaffold.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart';

import '../ui/fakes.dart';
import 'harness.dart';

Future<TestGesture> _mouse(WidgetTester t, Offset at) async {
  final g = await t.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  await g.moveTo(at);
  await t.pumpAndSettle();
  return g;
}

final _built = <int>{};

/// A rail inside a scrolling page.
Widget _railPage(ScrollController page, {int count = 1000}) => Scaffold(
  body: ListView(
    controller: page,
    children: [
      HorizontalRail(
        itemCount: count,
        itemWidth: 100,
        height: 80,
        itemBuilder: (_, i) {
          _built.add(i);
          return Text('item $i', key: ValueKey('item-$i'));
        },
      ),
      const SizedBox(height: 2000),
    ],
  ),
);

double _railOffset(WidgetTester t) => t
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(HorizontalRail),
        matching: find.byType(Scrollable),
      ),
    )
    .position
    .pixels;

void main() {
  group('HoverFrame', () {
    late bool hovered, focused;
    var taps = 0;

    Future<void> pump(WidgetTester t) async {
      taps = 0;
      await t.pumpWidget(
        host(
          Scaffold(
            body: Center(
              child: HoverFrame(
                onTap: () => taps++,
                builder: (_, h, f) {
                  hovered = h;
                  focused = f;
                  return const SizedBox(width: 100, height: 100);
                },
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('touch: tap activates, nothing is hovered or ringed', (
      t,
    ) async {
      await pump(t);
      await t.tap(find.byType(HoverFrame));
      await t.pumpAndSettle();
      expect((taps, hovered, focused), (1, false, false));
      expect(
        t.getSemantics(find.byType(HoverFrame)),
        isSemantics(isButton: true, hasTapAction: true),
      );
    });

    testWidgets('pointer: hover, Tab focus, Enter and Space', (t) async {
      await pump(t);
      final g = await _mouse(t, t.getCenter(find.byType(HoverFrame)));
      expect(hovered, isTrue);
      await g.moveTo(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(hovered, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(focused, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      expect(taps, 2);
    }, variant: pointer);
  });

  group('HorizontalRail', () {
    late ScrollController page;
    setUp(() {
      _built.clear();
      page = ScrollController();
      addTearDown(page.dispose);
    });

    testWidgets('touch: lazy, swipes, no arrows', (t) async {
      useView(t, const Size(400, 800));
      await t.pumpWidget(host(_railPage(page)));
      await t.pumpAndSettle();
      expect(_built.length, lessThan(20));
      expect(
        t.getSize(find.byKey(const ValueKey('item-0'))),
        const Size(100, 80),
      );
      expect(t.getTopLeft(find.byKey(const ValueKey('item-0'))).dx, 12);
      await t.drag(find.byType(HorizontalRail), const Offset(-300, 0));
      await t.pumpAndSettle();
      expect(_railOffset(t), greaterThan(200));
      expect(find.byKey(const Key('rail-back')), findsNothing);
      expect(find.byKey(const Key('rail-forward')), findsNothing);
    });

    testWidgets('pointer: arrows on hover page through the row', (t) async {
      useView(t, const Size(800, 600));
      await t.pumpWidget(host(_railPage(page, count: 12)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('rail-forward')), findsNothing);
      final g = await _mouse(t, t.getCenter(find.byType(HorizontalRail)));
      expect(find.byKey(const Key('rail-back')), findsNothing);
      await t.tap(find.byKey(const Key('rail-forward')));
      await t.pumpAndSettle();
      expect(_railOffset(t), greaterThan(500));
      expect(find.byKey(const Key('rail-back')), findsOneWidget);
      // Twelve cards fit in two pages: the end has no forward arrow.
      expect(find.byKey(const Key('rail-forward')), findsNothing);
      await t.tap(find.byKey(const Key('rail-back')));
      await t.pumpAndSettle();
      expect(_railOffset(t), 0);
      await g.moveTo(const Offset(10, 500));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('rail-forward')), findsNothing);
    }, variant: pointer);

    testWidgets('pointer: no arrows when everything fits', (t) async {
      useView(t, const Size(800, 600));
      await t.pumpWidget(host(_railPage(page, count: 3)));
      await t.pumpAndSettle();
      await _mouse(t, t.getCenter(find.byType(HorizontalRail)));
      expect(find.byKey(const Key('rail-back')), findsNothing);
      expect(find.byKey(const Key('rail-forward')), findsNothing);
    }, variant: pointer);

    testWidgets('pointer: wheel scrolls the page, Shift+wheel the rail', (
      t,
    ) async {
      useView(t, const Size(800, 600));
      await t.pumpWidget(host(_railPage(page)));
      await t.pumpAndSettle();
      final at = t.getCenter(find.byType(HorizontalRail));
      final wheel = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
      await t.sendEventToBinding(wheel.scroll(const Offset(0, 30)));
      await t.pumpAndSettle();
      expect((page.offset, _railOffset(t)), (30, 0));
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendEventToBinding(wheel.scroll(const Offset(0, 40)));
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect((page.offset, _railOffset(t)), (30, 40));
    }, variant: pointer);
  });

  group('PageScaffold', () {
    Widget page() => PageScaffold(
      title: 'Continue watching with a rather long page title',
      actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.refresh))],
      body: const Text('body'),
    );

    for (final shape in ShapeMode.values) {
      testWidgets('compact has an AppBar (${shape.name})', (t) async {
        useView(t, const Size(360, 640), textScale: 2);
        await t.pumpWidget(host(page(), shape: shape));
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.text('body'), findsOneWidget);
        expect(find.byIcon(Icons.refresh), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('wide has a heading row (${shape.name})', (t) async {
        for (final size in [const Size(640, 900), const Size(2560, 1440)]) {
          useView(t, size, textScale: 2);
          await t.pumpWidget(host(page(), shape: shape));
          expect(find.byType(AppBar), findsNothing);
          expect(find.textContaining('Continue watching'), findsOneWidget);
          expect(find.byIcon(Icons.refresh), findsOneWidget);
          expect(
            t.getTopLeft(find.text('body')).dy,
            greaterThan(
              t.getBottomLeft(find.textContaining('Continue watching')).dy,
            ),
          );
          expect(t.takeException(), isNull);
        }
      }, variant: pointer);
    }
  });

  for (final shape in ShapeMode.values) {
    testWidgets('TitleTile trailing has its own tap (${shape.name})', (
      t,
    ) async {
      useView(t, const Size(360, 640), textScale: 2);
      var taps = 0;
      await t.pumpWidget(
        host(
          Scaffold(
            body: TitleTile(
              mkTitle(
                1,
                'A very long movie title that must ellipsize',
                year: 1,
              ),
              trailing: IconButton(
                tooltip: 'More',
                onPressed: () => taps++,
                icon: const Icon(Icons.more_vert),
              ),
            ),
          ),
          shape: shape,
          overrides: testOverrides(FakeRepository(), FakePlatform()),
        ),
      );
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      expect(taps, 1);
      expect(find.byType(TitleTile), findsOneWidget, reason: 'no page opened');
      expect(t.takeException(), isNull);
    });
  }

  group('component themes', () {
    test('Box mode keeps radius 0 and tokens in every palette', () {
      for (final p in allPalettes) {
        final th = buildTheme(p, ShapeMode.box);
        final rail = th.navigationRailTheme;
        expect(rail.backgroundColor, p.bar, reason: p.id);
        for (final shape in [
          rail.indicatorShape,
          th.navigationDrawerTheme.indicatorShape,
          th.popupMenuTheme.shape,
          th.menuTheme.style!.shape!.resolve({}),
        ]) {
          expect(
            (shape! as RoundedRectangleBorder).borderRadius,
            BorderRadius.zero,
            reason: p.id,
          );
        }
        // Plain edge borders have no corners at all.
        expect(th.drawerTheme.shape, isA<Border>());
        expect(th.drawerTheme.endShape, isA<Border>());
        expect(
          (th.tooltipTheme.decoration! as BoxDecoration).borderRadius,
          BorderRadius.zero,
        );
        expect(th.scrollbarTheme.radius, Radius.zero);
        expect(th.popupMenuTheme.color, p.card);
        expect(th.tooltipTheme.textStyle!.color, p.text);
        expect(th.tooltipTheme.textStyle!.fontFamily, 'JetBrainsMono');
        expect(rail.selectedLabelTextStyle!.fontFamily, 'JetBrainsMono');
        expect(rail.selectedLabelTextStyle!.color, p.accent);
      }
    });

    test('Rounded mode uses pills, 12 px menus and Inter', () {
      final th = buildTheme(everforest, ShapeMode.rounded);
      expect(th.navigationRailTheme.indicatorShape, isA<StadiumBorder>());
      expect(
        (th.popupMenuTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(12),
      );
      expect(th.tooltipTheme.textStyle!.fontFamily, 'Inter');
    });

    for (final shape in ShapeMode.values) {
      testWidgets('rail and drawer render (${shape.name})', (t) async {
        useView(t, const Size(800, 600));
        final scaffold = GlobalKey<ScaffoldState>();
        const items = [(Icons.home, 'Home'), (Icons.search, 'Search')];
        await t.pumpWidget(
          host(
            shape: shape,
            Scaffold(
              key: scaffold,
              drawer: NavigationDrawer(
                selectedIndex: 0,
                children: [
                  for (final (icon, label) in items)
                    NavigationDrawerDestination(
                      icon: Icon(icon),
                      label: Text(label),
                    ),
                ],
              ),
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: 0,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final (icon, label) in items)
                        NavigationRailDestination(
                          padding: EdgeInsets.zero,
                          icon: Icon(icon),
                          label: Text(label),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        expect(t.getSize(find.byType(NavigationRail)).width, 72);
        scaffold.currentState!.openDrawer();
        await t.pumpAndSettle();
        expect(t.getSize(find.byType(NavigationDrawer)).width, 240);
        expect(t.takeException(), isNull);
      }, variant: pointer);
    }
  });
}
