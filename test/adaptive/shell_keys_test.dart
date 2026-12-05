/// The shell's keyboard shortcuts and mouse back button.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/search/search_query.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import 'harness.dart';
import 'shell_harness.dart';

const _wide = Size(1280, 720);
const _medium = Size(900, 700);

Future<void> _slash(WidgetTester t) =>
    press(t, LogicalKeyboardKey.slash, character: '/');

Future<void> _question(WidgetTester t) => chord(
  t,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.slash,
  character: '?',
);

/// A dialog over everything, as the pickers and the player are.
Future<void> _dialog(WidgetTester t, Rig rig) async {
  unawaited(
    showDialog<void>(
      context: rig.nav.content.currentContext!,
      builder: (_) => const Dialog(child: Text('dialog')),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _rootPage(WidgetTester t, Rig rig) async {
  unawaited(
    Navigator.of(rig.nav.content.currentContext!, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('player')),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  group('search', () {
    testWidgets('/ and Ctrl+K focus the top bar box, on any page', (t) async {
      final rig = await pumpShell(t, size: _wide);
      await _slash(t);
      expect(focused(t, 'top-search'), isTrue);
      FocusManager.instance.primaryFocus!.unfocus();
      await rig.push(page('a'));
      await ctrl(t, LogicalKeyboardKey.keyK);
      expect(focused(t, 'top-search'), isTrue);
      expect(find.text('page a'), findsOneWidget, reason: 'no navigation');
      expect(rig.tab, tabHome);
    }, variant: pointer);

    testWidgets('compact: goes to the Search tab and focuses its box', (
      t,
    ) async {
      final rig = await pumpShell(t, size: const Size(400, 800));
      await _slash(t);
      expect(rig.tab, tabSearch);
      expect(focused(t, 'tab-search'), isTrue);
      // Again from a pushed page, with the tab already selected.
      FocusManager.instance.primaryFocus!.unfocus();
      await rig.push(page('a'));
      await ctrl(t, LogicalKeyboardKey.keyK);
      expect(find.text('page a'), findsNothing);
      expect(focused(t, 'tab-search'), isTrue);
      // And with nothing left to move.
      FocusManager.instance.primaryFocus!.unfocus();
      await t.pumpAndSettle();
      await _slash(t);
      expect(focused(t, 'tab-search'), isTrue);
    }, variant: pointer);

    testWidgets('touch with a keyboard: the same keys', (t) async {
      final rig = await pumpShell(t);
      await ctrl(t, LogicalKeyboardKey.digit3);
      expect(rig.tab, tabDownloads);
      await _slash(t);
      expect(rig.tab, tabSearch);
      expect(focused(t, 'tab-search'), isTrue);
    });
  });

  testWidgets('Ctrl+1..4 pop to the tabs and switch', (t) async {
    final rig = await pumpShell(t, size: _wide);
    for (final (tab, key) in [
      (tabSettings, LogicalKeyboardKey.digit4),
      (tabSearch, LogicalKeyboardKey.digit2),
      (tabDownloads, LogicalKeyboardKey.digit3),
      (tabHome, LogicalKeyboardKey.digit1),
    ]) {
      await rig.push(page('a'));
      await ctrl(t, key);
      expect(find.text('page a'), findsNothing);
      expect(rig.tab, tab);
    }
  }, variant: pointer);

  testWidgets('Ctrl+B: collapses the guide, or opens the drawer', (t) async {
    final rig = await pumpShell(t, size: _wide);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(rail, findsOneWidget);
    expect(rig.prefs.value.guideCollapsed, isTrue);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(guide, findsOneWidget);

    await rig.push(page('movie', route: titleRouteName));
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(drawer, findsOneWidget);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(drawer, findsNothing);
    rig.content.pop();

    await rig.resize(_medium);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(drawer, findsOneWidget);
    await press(t, LogicalKeyboardKey.escape);
    expect(drawer, findsNothing);

    await rig.resize(const Size(400, 800));
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(drawer, findsNothing);
    expect(rig.prefs.value.guideCollapsed, isFalse);
  }, variant: pointer);

  group('help', () {
    testWidgets('? and F1 open it; ?, F1 and Esc close it', (t) async {
      final rig = await pumpShell(t, size: _wide);
      await rig.push(page('a'));
      await _question(t);
      expect(help, findsOneWidget);
      expect(find.text('Keyboard shortcuts'), findsWidgets);
      // Inert underneath, and never twice.
      await ctrl(t, LogicalKeyboardKey.digit2);
      expect(rig.tab, tabHome);
      await _question(t);
      expect(help, findsNothing);
      await press(t, LogicalKeyboardKey.f1);
      expect(help, findsOneWidget);
      await press(t, LogicalKeyboardKey.f1);
      expect(help, findsNothing);
      await press(t, LogicalKeyboardKey.f1);
      await press(t, LogicalKeyboardKey.escape);
      expect(help, findsNothing);
      expect(find.text('page a'), findsOneWidget);
    }, variant: pointer);

    for (final scale in [1.0, 2.0]) {
      testWidgets('fits a small window, text x$scale', (t) async {
        final rig = await pumpShell(
          t,
          size: const Size(360, 480),
          textScale: scale,
        );
        await press(t, LogicalKeyboardKey.f1);
        expect(help, findsOneWidget);
        expect(t.takeException(), isNull);
        await rig.resize(const Size(800, 400), textScale: scale);
        expect(t.takeException(), isNull);
      }, variant: pointer);
    }

    testWidgets('a sheet on touch', (t) async {
      await pumpShell(t);
      await press(t, LogicalKeyboardKey.f1);
      expect(
        find.descendant(of: find.byType(BottomSheet), matching: help),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  });

  group('refresh', () {
    testWidgets('F5 and Ctrl+R refresh the library', (t) async {
      final rig = await pumpShell(t, size: _wide);
      await press(t, LogicalKeyboardKey.f5);
      expect(rig.index.reindexed, 1);
      await ctrl(t, LogicalKeyboardKey.keyR);
      expect(rig.index.reindexed, 2);
    }, variant: pointer);

    testWidgets('a page that handles F5 keeps it', (t) async {
      final rig = await pumpShell(t, size: _wide);
      var reloads = 0;
      await rig.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: titleRouteName),
          builder: (_) => CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.f5): () => reloads++,
            },
            child: const Focus(autofocus: true, child: Text('page title')),
          ),
        ),
      );
      await press(t, LogicalKeyboardKey.f5);
      expect(reloads, 1);
      expect(rig.index.reindexed, 0);
    }, variant: pointer);
  });

  testWidgets('a focused text field keeps the unmodified keys', (t) async {
    final rig = await pumpShell(t, size: _wide);
    await rig.push(page('a'));
    await t.tap(find.byKey(const Key('page-field-a')));
    await t.pumpAndSettle();
    await _slash(t);
    expect(focused(t, 'page-field-a'), isTrue);
    await _question(t);
    await press(t, LogicalKeyboardKey.f1);
    expect(help, findsNothing);
    await press(t, LogicalKeyboardKey.f5);
    expect(rig.index.reindexed, 0);
    await press(t, LogicalKeyboardKey.escape);
    expect(find.text('page a'), findsOneWidget);
    expect(focused(t, 'page-field-a'), isTrue);

    // Modified keys still work there.
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(focused(t, 'top-search'), isTrue);
    await ctrl(t, LogicalKeyboardKey.digit3);
    expect(rig.tab, tabDownloads);
  }, variant: pointer);

  testWidgets('Alt+Left goes back even from a text field', (t) async {
    final rig = await pumpShell(t, size: _wide);
    await rig.push(page('a'));
    await t.enterText(find.byKey(const Key('page-field-a')), 'text');
    await t.pumpAndSettle();
    expect(focused(t, 'page-field-a'), isTrue);
    await altLeft(t);
    expect(find.text('page a'), findsNothing);
    expect(rig.appExits, 0);
  }, variant: pointer);

  group('back', () {
    for (final (name, act) in <(String, Future<void> Function(WidgetTester))>[
      ('Alt+Left', altLeft),
      ('Esc', (t) => press(t, LogicalKeyboardKey.escape)),
      ('mouse back', mouseBack),
    ]) {
      testWidgets('$name pops one page; nothing at the root', (t) async {
        final rig = await pumpShell(t, size: _wide);
        await rig.push(page('a'));
        await rig.push(page('b'));
        await act(t);
        expect(find.text('page b'), findsNothing);
        expect(find.text('page a'), findsOneWidget);
        await act(t);
        expect(find.text('page a'), findsNothing);
        await act(t);
        expect(find.text('tab 0 row 1'), findsOneWidget);
        expect(rig.appExits, 0);
        expect(t.takeException(), isNull);
      }, variant: pointer);

      testWidgets('$name closes the drawer before the page', (t) async {
        final rig = await pumpShell(t, size: _medium);
        await rig.push(page('a'));
        await t.tap(menuButton);
        await t.pumpAndSettle();
        await act(t);
        expect(drawer, findsNothing);
        expect(find.text('page a'), findsOneWidget);
        await act(t);
        expect(find.text('page a'), findsNothing);
      }, variant: pointer);

      testWidgets('$name leaves fullscreen before the page', (t) async {
        final rig = await pumpShell(t, size: _wide);
        await rig.push(page('video', route: titleRouteName));
        await rig.setFullscreen(true);
        await act(t);
        expect(rig.fullscreen, isFalse);
        expect(rig.exits, 1);
        expect(find.text('page video'), findsOneWidget);
        await act(t);
        expect(find.text('page video'), findsNothing);
        expect(rig.exits, 1);
      }, variant: pointer);
    }

    testWidgets('a held key goes back once', (t) async {
      final rig = await pumpShell(t, size: _wide);
      await rig.push(page('a'));
      await rig.push(page('b'));
      await t.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await t.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('page a'), findsOneWidget);
    }, variant: pointer);

    testWidgets('touch: the mouse button is left to Android', (t) async {
      final rig = await pumpShell(t);
      await rig.push(page('a'));
      await mouseBack(t);
      expect(find.text('page a'), findsOneWidget);
    });

    testWidgets('over a dialog: keys and mouse close only that', (t) async {
      final rig = await pumpShell(t, size: _wide);
      await rig.push(page('a'));
      for (final act in [(WidgetTester t) => mouseBack(t), _esc]) {
        await _dialog(t, rig);
        await act(t);
        expect(find.text('dialog'), findsNothing);
        expect(find.text('page a'), findsOneWidget);
      }
    }, variant: pointer);

    testWidgets('over a root page (the player): the shell stays put', (
      t,
    ) async {
      final rig = await pumpShell(t, size: _wide);
      await rig.push(page('a'));
      await _rootPage(t, rig);
      await ctrl(t, LogicalKeyboardKey.digit4);
      await press(t, LogicalKeyboardKey.f5);
      await altLeft(t);
      await _slash(t);
      expect(rig.tab, tabHome);
      expect(rig.index.reindexed, 0);
      expect(rig.container.read(searchFocusProvider), 0);
      expect(find.text('player'), findsOneWidget);
      await mouseBack(t);
      expect(find.text('player'), findsNothing);
      expect(find.text('page a'), findsOneWidget);
    }, variant: pointer);
  });

  group('Esc order', () {
    testWidgets('dialog, fullscreen, theater, then back', (t) async {
      final rig = await pumpShell(t, size: _wide, theater: true);
      await rig.push(page('video', route: titleRouteName));
      await rig.setFullscreen(true);
      await _dialog(t, rig);
      bool theater() => rig.container.read(uiPrefsProvider).theater;

      await _esc(t);
      expect(find.text('dialog'), findsNothing);
      expect((rig.fullscreen, theater()), (true, true));
      await _esc(t);
      expect((rig.fullscreen, theater()), (false, true));
      expect(rig.exits, 1);
      await _esc(t);
      expect(theater(), isFalse);
      expect(rig.prefs.value.theater, isFalse);
      expect(find.text('page video'), findsOneWidget);
      await _esc(t);
      expect(find.text('page video'), findsNothing);
    }, variant: pointer);

    for (final (why, size, route) in [
      ('content under 1000', const Size(940, 700), titleRouteName),
      ('another page', _wide, null),
    ]) {
      testWidgets('theater is left alone: $why', (t) async {
        final rig = await pumpShell(t, size: size, theater: true);
        await rig.push(page('video', route: route));
        await _esc(t);
        expect(find.text('page video'), findsNothing);
        expect(rig.container.read(uiPrefsProvider).theater, isTrue);
      }, variant: pointer);
    }

    testWidgets('theater is left from 1000 up', (t) async {
      // A rail window: the title page has all of it.
      final rig = await pumpShell(
        t,
        size: const Size(1000, 700),
        theater: true,
      );
      await rig.push(page('video', route: titleRouteName));
      await _esc(t);
      expect(rig.container.read(uiPrefsProvider).theater, isFalse);
      expect(find.text('page video'), findsOneWidget);
    }, variant: pointer);
  });

  testWidgets('nothing is left listening after the shell goes', (t) async {
    await pumpShell(t, size: _wide);
    await t.pumpWidget(const SizedBox());
    await press(t, LogicalKeyboardKey.f5);
    await mouseBack(t);
    expect(t.takeException(), isNull);
  }, variant: pointer);
}

Future<void> _esc(WidgetTester t) => press(t, LogicalKeyboardKey.escape);
