import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:watchdog/features/player/domain/player_speeds.dart';
import 'package:watchdog/features/player/ui/player_keys.dart';

KeyEvent _down(LogicalKeyboardKey k, {String? character}) => KeyDownEvent(
  physicalKey: PhysicalKeyboardKey.keyA,
  logicalKey: k,
  character: character,
  timeStamp: Duration.zero,
);

KeyEvent _repeat(LogicalKeyboardKey k) => KeyRepeatEvent(
  physicalKey: PhysicalKeyboardKey.keyA,
  logicalKey: k,
  timeStamp: Duration.zero,
);

KeyEvent _up(LogicalKeyboardKey k) => KeyUpEvent(
  physicalKey: PhysicalKeyboardKey.keyA,
  logicalKey: k,
  timeStamp: Duration.zero,
);

PlayerKeyHit? _map(
  LogicalKeyboardKey k, {
  bool local = false,
  bool shift = false,
  bool ctrl = false,
  bool alt = false,
  bool meta = false,
  bool textField = false,
  bool canTheater = true,
  String? character,
}) => playerKeyFor(
  _down(k, character: character),
  local: local,
  mods: PlayerKeyMods(shift: shift, ctrl: ctrl, alt: alt, meta: meta),
  textField: textField,
  canTheater: canTheater,
);

void main() {
  group('page-wide keys', () {
    final table = <LogicalKeyboardKey, PlayerKey>{
      LogicalKeyboardKey.keyK: PlayerKey.playPause,
      LogicalKeyboardKey.keyJ: PlayerKey.back10,
      LogicalKeyboardKey.keyL: PlayerKey.forward10,
      LogicalKeyboardKey.keyM: PlayerKey.mute,
      LogicalKeyboardKey.keyF: PlayerKey.fullscreen,
      LogicalKeyboardKey.keyT: PlayerKey.theater,
      LogicalKeyboardKey.keyC: PlayerKey.subtitles,
    };
    for (final e in table.entries) {
      test('${e.key.keyLabel} is ${e.value.name} with or without local', () {
        expect(_map(e.key), PlayerKeyHit(e.value));
        expect(_map(e.key, local: true), PlayerKeyHit(e.value));
      });
    }

    test(
      'Shift+N and Shift+P are next and previous; plain N and P are not',
      () {
        expect(
          _map(LogicalKeyboardKey.keyN, shift: true),
          const PlayerKeyHit(PlayerKey.next),
        );
        expect(
          _map(LogicalKeyboardKey.keyP, shift: true),
          const PlayerKeyHit(PlayerKey.previous),
        );
        expect(_map(LogicalKeyboardKey.keyN), isNull);
        expect(_map(LogicalKeyboardKey.keyP), isNull);
      },
    );

    test('Shift on a plain letter key is not ours', () {
      for (final k in [
        LogicalKeyboardKey.keyK,
        LogicalKeyboardKey.keyF,
        LogicalKeyboardKey.keyM,
      ]) {
        expect(_map(k, shift: true), isNull);
      }
    });

    test('0-9 (and the keypad) seek to that tenth of the duration', () {
      const digits = [
        LogicalKeyboardKey.digit0,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit9,
      ];
      for (var i = 0; i < 10; i++) {
        expect(_map(digits[i]), PlayerKeyHit(PlayerKey.seekPercent, i));
      }
      expect(
        _map(LogicalKeyboardKey.numpad7),
        const PlayerKeyHit(PlayerKey.seekPercent, 7),
      );
      expect(_map(LogicalKeyboardKey.digit5, shift: true), isNull);
    });

    test('< and > step the speed, however the layout produces them', () {
      expect(
        _map(LogicalKeyboardKey.less),
        const PlayerKeyHit(PlayerKey.speedDown),
      );
      expect(
        _map(LogicalKeyboardKey.greater),
        const PlayerKeyHit(PlayerKey.speedUp),
      );
      expect(
        _map(LogicalKeyboardKey.comma, shift: true, character: '<'),
        const PlayerKeyHit(PlayerKey.speedDown),
      );
      expect(
        _map(LogicalKeyboardKey.period, shift: true),
        const PlayerKeyHit(PlayerKey.speedUp),
      );
      expect(_map(LogicalKeyboardKey.comma), isNull);
      expect(_map(LogicalKeyboardKey.period), isNull);
    });

    test('T is free when the page has no theater mode', () {
      expect(_map(LogicalKeyboardKey.keyT, canTheater: false), isNull);
    });

    test(
      'a layout that reports another logical key still maps by character',
      () {
        // A Cyrillic layout: the logical key is not the Latin letter.
        expect(
          _map(LogicalKeyboardKey.keyA, character: 'k'),
          const PlayerKeyHit(PlayerKey.playPause),
        );
      },
    );
  });

  group('keys that need the page or the video to be focused', () {
    final table = <LogicalKeyboardKey, PlayerKey>{
      LogicalKeyboardKey.space: PlayerKey.playPause,
      LogicalKeyboardKey.arrowLeft: PlayerKey.back5,
      LogicalKeyboardKey.arrowRight: PlayerKey.forward5,
      LogicalKeyboardKey.arrowUp: PlayerKey.volumeUp,
      LogicalKeyboardKey.arrowDown: PlayerKey.volumeDown,
      LogicalKeyboardKey.home: PlayerKey.toStart,
      LogicalKeyboardKey.end: PlayerKey.toEnd,
    };
    for (final e in table.entries) {
      test('${e.key.keyLabel}: ${e.value.name} only with local', () {
        expect(_map(e.key), isNull, reason: 'a focused button keeps it');
        expect(_map(e.key, local: true), PlayerKeyHit(e.value));
      });
    }

    test('Shift+arrow is left alone', () {
      expect(
        _map(LogicalKeyboardKey.arrowLeft, local: true, shift: true),
        isNull,
      );
    });
  });

  group('rules', () {
    test('key-up is ignored', () {
      expect(playerKeyFor(_up(LogicalKeyboardKey.keyK), local: true), isNull);
    });

    test('nothing is ours while a text field has the focus', () {
      for (final k in [
        LogicalKeyboardKey.keyK,
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.digit3,
      ]) {
        expect(_map(k, local: true, textField: true), isNull);
      }
      expect(
        _map(LogicalKeyboardKey.keyN, shift: true, textField: true),
        isNull,
      );
    });

    test('Ctrl, Alt and Meta make a key someone else\'s', () {
      for (final mods in [
        (ctrl: true, alt: false, meta: false),
        (ctrl: false, alt: true, meta: false),
        (ctrl: false, alt: false, meta: true),
      ]) {
        expect(
          _map(
            LogicalKeyboardKey.keyK,
            ctrl: mods.ctrl,
            alt: mods.alt,
            meta: mods.meta,
          ),
          isNull,
        );
        expect(
          _map(
            LogicalKeyboardKey.arrowLeft,
            local: true,
            ctrl: mods.ctrl,
            alt: mods.alt,
            meta: mods.meta,
          ),
          isNull,
        );
      }
    });

    test('only seeking and volume take the held-key repeat', () {
      final repeats = {
        for (final k in PlayerKey.values)
          if (k.repeats) k,
      };
      expect(repeats, {
        PlayerKey.back10,
        PlayerKey.forward10,
        PlayerKey.back5,
        PlayerKey.forward5,
        PlayerKey.volumeUp,
        PlayerKey.volumeDown,
      });
      // The mapping reports repeats too: the glue decides.
      final hit = playerKeyFor(_repeat(LogicalKeyboardKey.keyK), local: false);
      expect(hit, const PlayerKeyHit(PlayerKey.playPause));
      expect(hit!.repeats, isFalse);
    });

    test('the local-only keys are the ones that need focus', () {
      expect(
        {
          for (final k in PlayerKey.values)
            if (k.localOnly) k,
        },
        {
          PlayerKey.back5,
          PlayerKey.forward5,
          PlayerKey.volumeUp,
          PlayerKey.volumeDown,
          PlayerKey.toStart,
          PlayerKey.toEnd,
        },
        reason: 'Space is local too but shares playPause with K',
      );
    });
  });

  group('speed steps', () {
    test('walk the list and stop at its ends', () {
      expect(stepSpeed(1.0, 1), 1.25);
      expect(stepSpeed(1.0, -1), 0.75);
      expect(stepSpeed(2.0, 1), 2.0);
      expect(stepSpeed(0.5, -1), 0.5);
      expect(stepSpeed(0.5, 1), 0.75);
    });

    test('a speed that is not in the list goes to its neighbour', () {
      expect(stepSpeed(1.1, 1), 1.25);
      expect(stepSpeed(1.1, -1), 1.0);
      expect(stepSpeed(3.0, -1), 2.0);
      expect(stepSpeed(0.25, 1), 0.5);
    });
  });

  group('subtitle toggle', () {
    final eng = SubtitleTrack('1', 'English', 'eng');
    final hin = SubtitleTrack('2', 'Hindi', 'hin');
    final def = SubtitleTrack('3', null, 'ben', isDefault: true);

    test('on: switches off', () {
      final t = subtitleToggleTarget(subs: [eng, hin], selectedId: '2');
      expect(t?.id, 'no');
    });

    test(
      'off: back to the track that was on, else the default, else the first',
      () {
        expect(
          subtitleToggleTarget(subs: [eng, hin], selectedId: 'no', lastId: '2'),
          hin,
        );
        expect(
          subtitleToggleTarget(subs: [eng, hin, def], selectedId: 'no'),
          def,
        );
        expect(subtitleToggleTarget(subs: [eng, hin], selectedId: 'no'), eng);
        expect(
          subtitleToggleTarget(subs: [eng, hin], selectedId: 'no', lastId: '9'),
          eng,
          reason: 'the remembered track is gone from this file',
        );
      },
    );

    test('auto counts as on when the file flags a default track', () {
      expect(
        subtitleToggleTarget(subs: [eng, def], selectedId: 'auto')?.id,
        'no',
      );
      expect(subtitleToggleTarget(subs: [eng, hin], selectedId: 'auto'), eng);
    });

    test('a file without subtitles has nothing to toggle', () {
      expect(subtitleToggleTarget(subs: const [], selectedId: 'auto'), isNull);
    });

    test('activeSubtitleId', () {
      expect(activeSubtitleId([eng, def], 'auto'), '3');
      expect(activeSubtitleId([eng], 'no'), isNull);
      expect(activeSubtitleId([eng], '1'), '1');
    });
  });
}
