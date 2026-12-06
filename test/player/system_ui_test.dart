import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/features/player/system_ui.dart';

import 'player_fakes.dart';

void main() {
  late List<String> log;

  DefaultPlayerSystemUi ui({bool android = true}) => DefaultPlayerSystemUi(
    android: android,
    enter: () async => log.add('enter'),
    exit: () async => log.add('exit'),
    orient: (o) async => log.add(o.isEmpty ? 'free' : 'portrait'),
  );

  setUp(() => log = []);

  group('portrait hold (Android)', () {
    test('the first hold locks, the last release frees', () async {
      final u = ui();
      final a = u.holdPortrait();
      final b = u.holdPortrait();
      await pumpEventQueue();
      expect(log, ['portrait']);
      a();
      await pumpEventQueue();
      expect(log, ['portrait'], reason: 'one hold is still wanted');
      b();
      await pumpEventQueue();
      expect(log, ['portrait', 'free']);
    });

    test('giving a hold back twice counts once', () async {
      final u = ui();
      final a = u.holdPortrait();
      final b = u.holdPortrait();
      a();
      a();
      await pumpEventQueue();
      expect(log, ['portrait']);
      b();
      await pumpEventQueue();
      expect(log, ['portrait', 'free']);
    });

    test('a page that is replaced hands over without a flicker', () async {
      final u = ui();
      final old = u.holdPortrait();
      final next = u.holdPortrait(); // the successor starts first
      old(); // then the old page is disposed
      await pumpEventQueue();
      expect(log, ['portrait']);
      next();
    });

    test('desktop never touches orientation', () async {
      final u = ui(android: false);
      u.holdPortrait()();
      await pumpEventQueue();
      expect(log, isEmpty);
    });
  });

  group('fullscreen', () {
    test('enters once and leaves once', () async {
      final u = ui();
      await u.fullscreen(true);
      await u.fullscreen(true);
      await u.fullscreen(false);
      await u.fullscreen(false);
      expect(log, ['enter', 'exit']);
    });

    test('leaving gives a wanted portrait lock back', () async {
      final u = ui();
      u.holdPortrait();
      await u.fullscreen(true);
      await u.fullscreen(false);
      expect(log, ['portrait', 'enter', 'exit', 'portrait']);
    });

    test('a hold taken in fullscreen waits for the exit', () async {
      final u = ui();
      await u.fullscreen(true);
      final h = u.holdPortrait();
      await u.fullscreen(false);
      expect(log, ['enter', 'exit', 'portrait']);
      h();
      await pumpEventQueue();
      expect(log.last, 'free');
    });

    test('a release in fullscreen leaves the exit to free rotation', () async {
      final u = ui();
      final h = u.holdPortrait();
      await u.fullscreen(true);
      h();
      await pumpEventQueue();
      expect(log, ['portrait', 'enter'], reason: 'landscape stays');
      await u.fullscreen(false);
      expect(log, ['portrait', 'enter', 'exit']);
    });

    test('nothing to restore without a hold', () async {
      final u = ui();
      await u.fullscreen(true);
      await u.fullscreen(false);
      expect(log, ['enter', 'exit']);
    });
  });

  test('the fake keeps the same books', () async {
    final f = FakePlayerSystemUi();
    final a = f.holdPortrait();
    final b = f.holdPortrait();
    a();
    a();
    expect(f.holds, 1);
    expect(f.mostHolds, 2);
    b();
    await f.fullscreen(true);
    expect(f.calls, ['hold', 'hold', 'release', 'release', 'fullscreen:true']);
    expect(f.inFullscreen, isTrue);
    expect(f.holds, 0);
  });
}
