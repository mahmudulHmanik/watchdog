import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/app.dart';

import 'adaptive/harness.dart';
import 'ui/fakes.dart';

int _stackIndex(WidgetTester t) =>
    t.widget<IndexedStack>(find.byType(IndexedStack)).index!;

Widget _app() => ProviderScope(
  overrides: testOverrides(FakeRepository(), FakePlatform()),
  child: const WatchdogApp(),
);

/// Enough frames for a tap, a resize or a page transition.
Future<void> _settle(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 50));
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('nav switches tabs and keeps tab state alive', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(_app());
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(_stackIndex(tester), 0);

    final nav = find.byType(NavigationBar);
    await tester.tap(find.descendant(of: nav, matching: find.text('Search')));
    await tester.pump();
    expect(_stackIndex(tester), 1);
    expect(find.byKey(const Key('search-screen')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('search-field')), 'dune');
    await tester.pump();

    await tester.tap(find.descendant(of: nav, matching: find.text('Settings')));
    await tester.pump();
    expect(_stackIndex(tester), 3);

    await tester.tap(find.descendant(of: nav, matching: find.text('Search')));
    await tester.pump();
    expect(_stackIndex(tester), 1);
    expect(find.text('dune'), findsOneWidget);
  });

  testWidgets('wide: the guide and keys drive the same tabs', (tester) async {
    useView(tester, const Size(1280, 720));
    await tester.pumpWidget(_app());
    await _settle(tester);
    expect(find.byType(NavigationBar), findsNothing);
    final guide = find.byKey(const Key('shell-guide'));
    expect(guide, findsOneWidget);

    await tester.tap(find.descendant(of: guide, matching: find.text('Search')));
    await _settle(tester);
    expect(_stackIndex(tester), 1);
    expect(find.byKey(const Key('search-screen')), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester);
    expect(_stackIndex(tester), 3);
  }, variant: pointer);

  testWidgets('resizing between layouts keeps the tab and its state', (
    tester,
  ) async {
    useView(tester, const Size(400, 800));
    await tester.pumpWidget(_app());
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Search'),
      ),
    );
    await _settle(tester);
    await tester.enterText(find.byKey(const Key('search-field')), 'dune');
    await _settle(tester);

    useView(tester, const Size(940, 1050));
    await _settle(tester);
    expect(find.byKey(const Key('shell-rail')), findsOneWidget);
    expect(_stackIndex(tester), 1);

    useView(tester, const Size(400, 800));
    await _settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(_stackIndex(tester), 1);
    expect(find.text('dune'), findsOneWidget);
  }, variant: pointer);

  testWidgets('Android back leaves a pushed page and the bar returns', (
    tester,
  ) async {
    usePhoneView(tester);
    await tester.pumpWidget(_app());
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Settings'),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const Key('settings-appearance')));
    await _settle(tester);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byKey(const Key('settings-appearance')), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(_stackIndex(tester), 3);
  });
}
