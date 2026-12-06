import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

class _Host implements PlaybackHost {
  @override
  bool accepts(Playlist p) => true;
  @override
  Future<void> play(Playlist p) async {}
  @override
  Future<void> pause() async {}
}

void main() {
  group('PlaybackScope', () {
    testWidgets('finds the page above, none when there is none', (t) async {
      PlaybackHost? inside, outside;
      final host = _Host();
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Builder(
                builder: (c) {
                  outside = PlaybackScope.maybeOf(c);
                  return const SizedBox();
                },
              ),
              PlaybackScope(
                host: host,
                child: Builder(
                  builder: (c) {
                    inside = PlaybackScope.maybeOf(c);
                    return const SizedBox();
                  },
                ),
              ),
            ],
          ),
        ),
      );
      expect(inside, same(host));
      expect(outside, isNull);
    });

    testWidgets('the nearest page wins', (t) async {
      PlaybackHost? seen;
      final outer = _Host(), inner = _Host();
      await t.pumpWidget(
        PlaybackScope(
          host: outer,
          child: PlaybackScope(
            host: inner,
            child: Builder(
              builder: (c) {
                seen = PlaybackScope.maybeOf(c);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(seen, same(inner));
    });
  });

  group('PlayerDisposals', () {
    test('idle is immediate when nothing is running', () async {
      await PlayerDisposals().idle;
    });

    test('idle waits for a teardown that is running', () async {
      final d = PlayerDisposals();
      final gate = Completer<void>();
      unawaited(d.track(gate.future));
      expect(d.busy, isTrue);
      var idle = false;
      unawaited(d.idle.then((_) => idle = true));
      await pumpEventQueue();
      expect(idle, isFalse);
      gate.complete();
      await pumpEventQueue();
      expect(idle, isTrue);
      expect(d.busy, isFalse);
    });

    test('idle also waits for one registered while it waits', () async {
      final d = PlayerDisposals();
      final first = Completer<void>(), second = Completer<void>();
      unawaited(d.track(first.future));
      var idle = false;
      unawaited(d.idle.then((_) => idle = true));
      await pumpEventQueue();
      unawaited(d.track(second.future));
      first.complete();
      await pumpEventQueue();
      expect(idle, isFalse);
      second.complete();
      await pumpEventQueue();
      expect(idle, isTrue);
    });

    test('a failed teardown still ends', () async {
      final d = PlayerDisposals();
      await d.track(Future<void>.error(StateError('x')));
      await d.idle;
      expect(d.busy, isFalse);
    });
  });
}
