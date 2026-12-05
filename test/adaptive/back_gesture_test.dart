// Android 16 sends the back swipe as a predictive gesture. It must close what is
// on top, never a page of the shell's navigator behind it.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/app.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import '../ui/fakes.dart';
import 'harness.dart';

Future<void> _send(WidgetTester t, String method, [Object? args]) async {
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, args),
  );
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    message,
    (_) {},
  );
}

/// A back swipe from the left edge, carried through.
Future<void> _swipeBack(WidgetTester t) async {
  Map<String, Object?> at(double progress) => {
    'touchOffset': <double>[5 + progress * 200, 300],
    'progress': progress,
    'swipeEdge': 0,
  };
  await _send(t, 'startBackGesture', at(0));
  await t.pump();
  await _send(t, 'updateBackGestureProgress', at(0.6));
  await t.pump();
  await _send(t, 'commitBackGesture');
  await t.pumpAndSettle();
}

Future<ShellNav> _app(WidgetTester t, Size size) async {
  useView(t, size);
  await t.pumpWidget(
    ProviderScope(
      overrides: testOverrides(FakeRepository(), FakePlatform()),
      child: const WatchdogApp(),
    ),
  );
  await t.pumpAndSettle();
  return ProviderScope.containerOf(t.element(find.byType(WatchdogApp)))
      .read(shellNavProvider);
}

/// Settings -> Playback, a page inside the shell.
Future<ShellNav> _onPlaybackPage(WidgetTester t) async {
  final shell = await _app(t, const Size(400, 800));
  await t.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Settings'),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('settings-playback')));
  await t.pumpAndSettle();
  expect(_page, findsOneWidget);
  return shell;
}

final _page = find.byKey(const Key('preferred-audio'));

/// A tablet with a page pushed inside the shell.
Future<void> _tabletWithPage(WidgetTester t) async {
  final shell = await _app(t, const Size(800, 1280));
  shell.content.currentState!.push<void>(
    MaterialPageRoute(builder: (_) => const Scaffold(body: Text('PAGE'))),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a pushed page closes', (t) async {
    await _onPlaybackPage(t);
    await _swipeBack(t);
    expect(_page, findsNothing);
    expect(find.byKey(const Key('settings-playback')), findsOneWidget);
  });

  testWidgets('a sheet closes, the page under it stays', (t) async {
    await _onPlaybackPage(t);
    await t.tap(_page);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await _swipeBack(t);
    expect(find.byType(BottomSheet), findsNothing);
    expect(_page, findsOneWidget);
  });

  testWidgets('a full screen route closes, the page under it stays', (t) async {
    final shell = await _onPlaybackPage(t);
    Navigator.of(shell.content.currentContext!, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const Scaffold(body: Text('PLAYER')),
      ),
    );
    await t.pumpAndSettle();
    await _swipeBack(t);
    expect(find.text('PLAYER'), findsNothing);
    expect(_page, findsOneWidget);
  });

  testWidgets('a dialog that refuses back stays, and so does the page', (
    t,
  ) async {
    await _onPlaybackPage(t);
    showDialog<void>(
      context: t.element(_page),
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(title: Text('BUSY')),
      ),
    );
    await t.pumpAndSettle();
    await _swipeBack(t);
    expect(find.text('BUSY'), findsOneWidget);
    expect(_page, findsOneWidget);
  });

  testWidgets('the suggestion list closes before the page', (t) async {
    await _tabletWithPage(t);
    final box = find.byKey(const Key('search-field'));
    await t.tap(box);
    await t.pump();
    await t.enterText(box, 'dune');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    final list = find.byKey(const Key('suggestions'));
    expect(list, findsOneWidget);
    await _swipeBack(t);
    expect(list, findsNothing);
    expect(find.text('PAGE'), findsOneWidget);
    await _swipeBack(t);
    expect(find.text('PAGE'), findsNothing);
  });

  testWidgets('the drawer closes before the page', (t) async {
    await _tabletWithPage(t);
    await t.tap(find.byKey(const Key('shell-menu')));
    await t.pumpAndSettle();
    final close = find.byKey(const Key('drawer-close'));
    expect(close, findsOneWidget);
    await _swipeBack(t);
    expect(close, findsNothing);
    expect(find.text('PAGE'), findsOneWidget);
  });
}
