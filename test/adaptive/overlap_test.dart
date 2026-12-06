// Two players never overlap. A page that goes away (back, a tab, a related
// card) is disposed only when its transition has ended; a player started in
// the meantime must still wait for the old one to be gone.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/features/player/player_launcher.dart';

import 'real_player_rig.dart';
import 'watch_harness.dart';

Future<RealRig> _playing(WidgetTester t) async {
  final r = await pumpRealPlayer(t);
  await t.tap(previewPlay);
  await t.pumpAndSettle();
  expect(r.sessions.created, hasLength(1));
  r.log.clear();
  return r;
}

void main() {
  for (final delay in [0, 16, 100, 200]) {
    testWidgets(
      'a title opened $delay ms after back waits for the old player',
      (t) async {
        final r = await _playing(t);
        r.navigator.pop();
        await t.pump(Duration(milliseconds: delay + 1));
        unawaited(PlayerLauncher.openPlaylist(r.context, playlistOf(2)));
        await t.pumpAndSettle();
        expect(r.sessions.created, hasLength(2));
        expect(
          r.log.indexOf('create'),
          greaterThan(r.log.indexOf('dispose:done')),
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('a slow dispose holds the next player back', (t) async {
    final gate = Completer<void>();
    final r = await pumpRealPlayer(
      t,
      setup: (s) => s.onCreate = (x) {
        if (s.created.length == 1) x.disposeGate = gate;
      },
    );
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    r.log.clear();
    r.navigator.pop();
    await t.pump(const Duration(milliseconds: 400));
    unawaited(PlayerLauncher.openPlaylist(r.context, playlistOf(2)));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(
      r.log,
      isNot(contains('create')),
      reason: 'the old one is still going',
    );
    gate.complete();
    await t.pumpAndSettle();
    expect(r.log.indexOf('create'), greaterThan(r.log.indexOf('dispose:done')));
  });

  testWidgets('going back before the player exists takes no hold', (t) async {
    final r = await pumpRealPlayer(t);
    await t.tap(previewPlay);
    r.navigator.pop();
    await t.pumpAndSettle();
    expect(r.ui.holds, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('the page itself is not a Tab stop', (t) async {
    await pumpRealPlayer(t, size: const Size(1280, 800));
    final start = FocusManager.instance.primaryFocus;
    expect(start, isNotNull);
    expect(start!.skipTraversal, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    final next = FocusManager.instance.primaryFocus;
    expect(next, isNot(same(start)));
    expect(next!.skipTraversal, isFalse);
  });
}
