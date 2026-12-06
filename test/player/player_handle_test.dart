import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

import '../ui/fakes.dart';
import 'player_fakes.dart';

MediaFile _file(int id) => mkFile(id, 1, 'Show.S01E0$id.mkv');

Playlist _queue([int index = 0]) =>
    Playlist([_file(1), _file(2), _file(3)], index: index);

void main() {
  late int saved;
  late PlayerHandle handle;
  late FakePlayerControl control;

  setUp(() {
    saved = 0;
    handle = PlayerHandle(onProgressSaved: () => saved++);
    control = FakePlayerControl();
  });
  tearDown(() => handle.dispose());

  test('starts as a preview: nothing requested, nothing mounted', () {
    expect(handle.requested, isNull);
    expect(handle.attached, isFalse);
    expect(handle.closed, isFalse);
    expect(handle.state.value, isNull);
  });

  test('an initial queue is what a control mounts with', () {
    final h = PlayerHandle(initial: _queue(1), onProgressSaved: () {});
    expect(h.requested!.index, 1);
    h.dispose();
  });

  test('play before anything is mounted only records the request', () async {
    var notified = 0;
    handle.addListener(() => notified++);
    await handle.play(_queue());
    expect(handle.requested, isNotNull);
    expect(notified, 1);
    handle.attach(control);
    expect(control.loads, isEmpty, reason: 'the control starts from requested');
  });

  test('play on a mounted control loads it', () async {
    handle.attach(control);
    await handle.play(_queue(2));
    expect(control.loads.single.index, 2);
    expect(handle.requested!.index, 2);
  });

  test('playIndex jumps inside the requested queue', () async {
    handle.attach(control);
    await handle.play(_queue());
    handle.playIndex(2);
    await pumpEventQueue();
    expect(control.loads.last.index, 2);
    expect(control.loads.last.items, handle.requested!.items);
    handle.playIndex(9);
    await pumpEventQueue();
    expect(control.loads, hasLength(2), reason: 'out of range does nothing');
  });

  test('playIndex without a queue does nothing', () async {
    handle.attach(control);
    handle.playIndex(0);
    await pumpEventQueue();
    expect(control.loads, isEmpty);
    expect(handle.requested, isNull);
  });

  group('pause', () {
    test('goes to the mounted control', () async {
      handle.attach(control);
      await handle.pause();
      expect(control.pauses, 1);
    });

    test('is kept for a control that is still being created', () async {
      await handle.play(_queue());
      await handle.pause();
      expect(handle.takePendingPause(), isTrue);
      expect(handle.takePendingPause(), isFalse, reason: 'read once');
    });

    test('a preview has nothing to pause', () async {
      await handle.pause();
      expect(handle.takePendingPause(), isFalse);
    });

    test('a new play lifts the hold', () async {
      await handle.play(_queue());
      await handle.pause();
      await handle.play(_queue(1));
      expect(handle.takePendingPause(), isFalse);
    });
  });

  group('close', () {
    test('closes the control, then reports the saved progress', () async {
      handle.attach(control);
      await handle.play(_queue());
      control.closeGate = Completer();
      final done = handle.close();
      await pumpEventQueue();
      expect(control.closes, 1);
      expect(saved, 0, reason: 'not before the session is gone');
      control.closeGate!.complete();
      await done;
      expect(saved, 1);
      expect(handle.closed, isTrue);
    });

    test('is idempotent and shares one future', () async {
      handle.attach(control);
      await handle.play(_queue());
      final a = handle.close();
      final b = handle.close();
      expect(identical(a, b), isTrue);
      await a;
      await handle.close();
      expect(control.closes, 1);
      expect(saved, 1);
    });

    test('a page that never played reports nothing', () async {
      handle.attach(control);
      await handle.close();
      expect(saved, 0);
      expect(control.closes, 1);
    });

    test('works with no control at all', () async {
      await handle.play(_queue());
      await handle.close();
      expect(saved, 1);
    });

    test('a failing close still ends and reports', () async {
      final bad = _Failing();
      handle.attach(bad);
      await handle.play(_queue());
      await handle.close();
      expect(saved, 1);
    });

    test('play after close is ignored', () async {
      handle.attach(control);
      await handle.close();
      await handle.play(_queue());
      expect(control.loads, isEmpty);
      expect(handle.requested, isNull);
    });
  });

  group('progressSaved', () {
    test('is passed on', () {
      handle.progressSaved();
      handle.progressSaved();
      expect(saved, 2);
    });

    test('is left to close once closing has begun', () async {
      handle.attach(control);
      await handle.play(_queue());
      final done = handle.close();
      handle.progressSaved();
      await done;
      expect(saved, 1);
    });
  });

  group('control', () {
    test('keys go to the mounted control, else they are ignored', () {
      const e = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyK,
        logicalKey: LogicalKeyboardKey.keyK,
        timeStamp: Duration.zero,
      );
      expect(handle.onKey(e), KeyEventResult.ignored);
      control.keyResult = KeyEventResult.handled;
      handle.attach(control);
      expect(handle.onKey(e), KeyEventResult.handled);
      expect(handle.onKey(e, local: true), KeyEventResult.handled);
      expect(control.keys, [e, e]);
      expect(control.localKeys, [false, true]);
    });

    test('detach lets go of its own control only', () {
      final other = FakePlayerControl();
      handle.attach(control);
      handle.detach(other);
      expect(handle.attached, isTrue, reason: 'someone else detached');
      handle.detach(control);
      expect(handle.attached, isFalse);
    });

    test('attaching and detaching are silent (they run while building)', () {
      var notified = 0;
      handle.addListener(() => notified++);
      handle.state.addListener(() => notified++);
      handle.attach(control);
      handle.detach(control);
      expect(notified, 0);
    });

    test('a page closes after its player is gone and still waits for it', () async {
      // Children are disposed before their parent: the control detaches first.
      handle.attach(control);
      await handle.play(_queue());
      handle.detach(control);
      control.closeGate = Completer();
      final done = handle.close();
      await pumpEventQueue();
      expect(control.closes, 1);
      expect(saved, 0, reason: 'the teardown is still running');
      control.closeGate!.complete();
      await done;
      expect(saved, 1);
    });
  });
}

class _Failing extends FakePlayerControl {
  @override
  Future<void> close() async => throw StateError('player is gone');
}
