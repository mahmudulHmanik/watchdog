// The session logic B1 added or changed, over a fake `Player`: the boot race,
// the pause hold, autoplay following the setting, progress epochs, the initial
// volume. libmpv is never loaded.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/player_session.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

import '../ui/fakes.dart';
import 'session_fakes.dart';

MediaFile _f(int id, [int title = 1]) => mkFile(id, title, 'E0$id.mkv');

Playlist _q([int index = 0, int title = 1]) =>
    Playlist([_f(1, title), _f(2, title), _f(3, title)], index: index);

List<String> _opens(FakePlayer p) => [
  for (final c in p.calls)
    if (c.startsWith('open:')) c,
];

String _open(MediaFile f, {bool play = true}) => 'open:${f.url}:$play';

void main() {
  late PlayerSession session;
  late FakePlayer player;

  Future<void> make(
    Playlist p, {
    PlayerSettings settings = const PlayerSettings(),
    double? initialVolume,
  }) async {
    final f = fakeSession(p, settings: settings, initialVolume: initialVolume);
    session = f.session;
    player = f.player;
  }

  tearDown(() async => session.dispose());

  /// Disposes the session (its timers go with it) and lets its awaits finish:
  /// in a widget test a plain `await` makes no progress without a pump.
  Future<void> finish(WidgetTester t) async {
    unawaited(session.dispose());
    await t.pump();
  }

  group('boot race', () {
    testWidgets('a load made while booting is opened once, not undone', (
      t,
    ) async {
      await make(_q());
      final other = Playlist([_f(9, 2), _f(10, 2)], index: 1);
      await session.load(other);
      await t.pump();
      await t.pump();
      expect(_opens(player), [_open(other.current)]);
      expect(session.playlist.current.id, 10);
      await finish(t);
    });

    testWidgets('jumps and next/prev while booting only move the target', (
      t,
    ) async {
      await make(_q());
      // All in one turn: boot has not had a chance to finish.
      unawaited(session.playIndex(2));
      unawaited(session.prev());
      expect(session.playlist.index, 1, reason: 'the UI shows what will open');
      unawaited(session.next());
      unawaited(session.next());
      await t.pump();
      await t.pump();
      expect(_opens(player), [_open(_f(3))]);
      await finish(t);
    });

    testWidgets('after boot a load starts straight away (latest wins)', (
      t,
    ) async {
      await make(_q());
      await t.pump();
      await t.pump();
      expect(_opens(player), [_open(_f(1))]);
      await session.playIndex(2);
      await t.pump();
      await t.pump();
      expect(_opens(player).last, _open(_f(3)));
      expect(session.playlist.index, 2);
      await finish(t);
    });
  });

  group('pause is a hold', () {
    testWidgets('a start that is still booting opens paused', (t) async {
      await make(_q());
      unawaited(session.pause());
      await t.pump();
      await t.pump();
      expect(_opens(player), [_open(_f(1), play: false)]);
      expect(player.state.playing, isFalse);
      await finish(t);
    });

    testWidgets('the user pressing play ends it', (t) async {
      await make(_q());
      unawaited(session.pause());
      await t.pump();
      await t.pump();
      await session.togglePlay();
      expect(player.state.playing, isTrue);
      // a later start plays again
      await session.playIndex(1);
      await t.pump();
      await t.pump();
      expect(_opens(player).last, _open(_f(2)));
      await finish(t);
    });

    testWidgets('a new request ends it too', (t) async {
      await make(_q());
      unawaited(session.pause());
      unawaited(session.load(Playlist([_f(9, 2)])));
      await t.pump();
      await t.pump();
      expect(_opens(player), [_open(_f(9, 2))]);
      await finish(t);
    });

    testWidgets('it cancels a running next-episode countdown', (t) async {
      await make(_q());
      await t.pump();
      await t.pump();
      player.emitDuration(const Duration(minutes: 40));
      player.emitCompleted();
      await t.pump();
      expect(session.state.value.countdownLabel, kNextCountdownLabel);
      expect(session.state.value.countdown, 3);

      await session.pause();
      expect(session.state.value.countdown, isNull);
      await t.pump(const Duration(seconds: 5));
      expect(_opens(player), hasLength(1), reason: 'nothing advanced');
      await finish(t);
    });

    testWidgets('a held session does not start a countdown at the end', (
      t,
    ) async {
      await make(_q());
      await t.pump();
      await t.pump();
      await session.pause();
      player.emitCompleted();
      await t.pump();
      expect(session.state.value.countdown, isNull);
      await finish(t);
    });

    testWidgets('the countdown still advances when nobody paused', (t) async {
      await make(_q());
      await t.pump();
      await t.pump();
      player.emitCompleted();
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      await t.pump();
      expect(_opens(player).last, _open(_f(2)));
      await finish(t);
    });
  });

  group('autoplay follows the setting', () {
    testWidgets('turning it off cancels a running next-episode countdown', (
      t,
    ) async {
      await make(_q());
      await t.pump();
      await t.pump();
      player.emitCompleted();
      await t.pump();
      expect(session.state.value.countdown, isNotNull);
      session.setAutoplayNext(false);
      expect(session.state.value.countdown, isNull);
      await t.pump(const Duration(seconds: 5));
      expect(_opens(player), hasLength(1));
      await finish(t);
    });

    testWidgets('off: the end of a file starts no countdown', (t) async {
      await make(_q());
      await t.pump();
      await t.pump();
      session.setAutoplayNext(false);
      player.emitCompleted();
      await t.pump();
      expect(session.state.value.countdown, isNull);
      await finish(t);
    });

    testWidgets('turned back on it counts down again', (t) async {
      await make(_q(), settings: const PlayerSettings(autoplayNext: false));
      await t.pump();
      await t.pump();
      session.setAutoplayNext(true);
      player.emitCompleted();
      await t.pump();
      expect(session.state.value.countdownLabel, kNextCountdownLabel);
      await finish(t);
    });
  });

  group('progress epoch', () {
    testWidgets('moves at an episode switch and at completion, not at start', (
      t,
    ) async {
      await make(_q());
      await t.pump();
      await t.pump();
      expect(session.progressEpoch.value, 0, reason: 'the first start');

      await session.playIndex(1);
      await t.pump();
      await t.pump();
      expect(session.progressEpoch.value, 1);

      player.emitCompleted();
      await t.pump();
      expect(session.progressEpoch.value, 2);
      await finish(t);
    });
  });

  group('initial volume', () {
    testWidgets('is applied before the first file opens', (t) async {
      await make(_q(), initialVolume: 35);
      await t.pump();
      await t.pump();
      final v = player.calls.indexOf('volume:35.0');
      final o = player.calls.indexWhere((c) => c.startsWith('open:'));
      expect(v, isNonNegative);
      expect(v, lessThan(o));
      await finish(t);
    });

    testWidgets('null leaves the player alone', (t) async {
      await make(_q());
      await t.pump();
      await t.pump();
      expect(player.calls.where((c) => c.startsWith('volume:')), isEmpty);
      await finish(t);
    });

    testWidgets('is clamped to 0..100', (t) async {
      await make(_q(), initialVolume: 400);
      await t.pump();
      await t.pump();
      expect(player.calls, contains('volume:100.0'));
      await finish(t);
    });
  });
}
