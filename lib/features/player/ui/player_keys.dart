/// Keyboard shortcuts of the in-page player: a pure mapping from a key event to
/// what the player should do, so it is unit-testable without a widget. The
/// glue (what each action does to the session) lives in `InlinePlayer`.
///
/// | Scope | Keys |
/// |---|---|
/// | page-wide | K play/pause, J / L 10 s back / forward, M mute, F fullscreen, T theater (only when offered), Shift+N / Shift+P next / previous, 0-9 seek to that tenth, `<` / `>` speed, C subtitles on/off |
/// | page or video focused only (`local`) | Space play/pause, Left / Right 5 s, Up / Down volume, Home / End start / end |
///
/// Rules: key-up and every key while a text field has the focus are ignored;
/// keys with Ctrl, Alt or Meta are never ours; the held-key repeat is passed
/// on only to seeking and volume ([PlayerKey.repeats]).
library;

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:watchdog/features/player/domain/track_prefs.dart';

enum PlayerKey {
  playPause,
  back10,
  forward10,
  mute,
  fullscreen,
  theater,
  next,
  previous,

  /// 0-9: [PlayerKeyHit.digit] tenths of the duration.
  seekPercent,
  speedDown,
  speedUp,
  subtitles,
  back5,
  forward5,
  volumeUp,
  volumeDown,
  toStart,
  toEnd;

  /// A held key repeats this action (seeking and volume); every other action
  /// ignores the repeat, so a held key never toggles twice.
  bool get repeats => switch (this) {
    back10 || forward10 || back5 || forward5 || volumeUp || volumeDown => true,
    _ => false,
  };

  /// Needs the page or the video to have the focus.
  bool get localOnly => switch (this) {
    back5 || forward5 || volumeUp || volumeDown || toStart || toEnd => true,
    _ => false,
  };
}

class PlayerKeyHit {
  const PlayerKeyHit(this.key, [this.digit = 0]);
  final PlayerKey key;

  /// For [PlayerKey.seekPercent].
  final int digit;

  /// Space, the arrows, Home and End.
  bool get repeats => key.repeats;

  @override
  bool operator ==(Object other) =>
      other is PlayerKeyHit && other.key == key && other.digit == digit;

  @override
  int get hashCode => Object.hash(key, digit);

  @override
  String toString() =>
      key == PlayerKey.seekPercent ? 'seekPercent($digit)' : key.name;
}

/// Which modifier keys are held (read from `HardwareKeyboard` by the glue).
class PlayerKeyMods {
  const PlayerKeyMods({
    this.ctrl = false,
    this.alt = false,
    this.meta = false,
    this.shift = false,
  });

  factory PlayerKeyMods.of(HardwareKeyboard k) => PlayerKeyMods(
    ctrl: k.isControlPressed,
    alt: k.isAltPressed,
    meta: k.isMetaPressed,
    shift: k.isShiftPressed,
  );

  final bool ctrl, alt, meta, shift;
}

const _digits = [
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
const _numpad = [
  LogicalKeyboardKey.numpad0,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

/// What [e] means to the player, or null when it is none of its business.
///
/// [local]: the page or the video has the focus (a focused button or list
/// keeps Space and the arrows). [textField]: a text field has the focus.
/// [canTheater]: the page offers theater mode (T is free otherwise).
PlayerKeyHit? playerKeyFor(
  KeyEvent e, {
  required bool local,
  PlayerKeyMods mods = const PlayerKeyMods(),
  bool textField = false,
  bool canTheater = true,
}) {
  if (e is KeyUpEvent || textField) return null;
  if (mods.ctrl || mods.alt || mods.meta) return null;
  final k = e.logicalKey;
  final ch = e.character;
  final shift = mods.shift;
  final lower = ch?.toLowerCase();
  // The logical key of a letter follows the layout; the produced character
  // covers layouts where it does not.
  bool letter(LogicalKeyboardKey key, String c) => k == key || lower == c;

  if (!shift) {
    if (letter(LogicalKeyboardKey.keyK, 'k')) return _hit(PlayerKey.playPause);
    if (letter(LogicalKeyboardKey.keyJ, 'j')) return _hit(PlayerKey.back10);
    if (letter(LogicalKeyboardKey.keyL, 'l')) return _hit(PlayerKey.forward10);
    if (letter(LogicalKeyboardKey.keyM, 'm')) return _hit(PlayerKey.mute);
    if (letter(LogicalKeyboardKey.keyF, 'f')) {
      return _hit(PlayerKey.fullscreen);
    }
    if (letter(LogicalKeyboardKey.keyT, 't')) {
      return canTheater ? _hit(PlayerKey.theater) : null;
    }
    if (letter(LogicalKeyboardKey.keyC, 'c')) return _hit(PlayerKey.subtitles);
    for (var i = 0; i < 10; i++) {
      if (k == _digits[i] || k == _numpad[i]) {
        return PlayerKeyHit(PlayerKey.seekPercent, i);
      }
    }
  } else {
    if (letter(LogicalKeyboardKey.keyN, 'n')) return _hit(PlayerKey.next);
    if (letter(LogicalKeyboardKey.keyP, 'p')) return _hit(PlayerKey.previous);
  }
  // `<` and `>` are Shift+comma and Shift+period on a US layout.
  if (k == LogicalKeyboardKey.less ||
      ch == '<' ||
      (shift && k == LogicalKeyboardKey.comma)) {
    return _hit(PlayerKey.speedDown);
  }
  if (k == LogicalKeyboardKey.greater ||
      ch == '>' ||
      (shift && k == LogicalKeyboardKey.period)) {
    return _hit(PlayerKey.speedUp);
  }

  if (!local) return null;
  if (k == LogicalKeyboardKey.space) return _hit(PlayerKey.playPause);
  if (shift) return null;
  if (k == LogicalKeyboardKey.arrowLeft) return _hit(PlayerKey.back5);
  if (k == LogicalKeyboardKey.arrowRight) return _hit(PlayerKey.forward5);
  if (k == LogicalKeyboardKey.arrowUp) return _hit(PlayerKey.volumeUp);
  if (k == LogicalKeyboardKey.arrowDown) return _hit(PlayerKey.volumeDown);
  if (k == LogicalKeyboardKey.home) return _hit(PlayerKey.toStart);
  if (k == LogicalKeyboardKey.end) return _hit(PlayerKey.toEnd);
  return null;
}

PlayerKeyHit _hit(PlayerKey k) => PlayerKeyHit(k);

/// The subtitle track that is on (an id of [subs]), null when they are off.
/// mpv reports `auto` even after it picked one, so the default-flagged track
/// stands for it.
String? activeSubtitleId(List<SubtitleTrack> subs, String selectedId) =>
    effectiveTrackId(
      [for (final t in subs) (t.id, t.isDefault)],
      selectedId,
      autoPicksFirst: false,
    );

/// What the C key does to the subtitles: the track to select, or
/// [SubtitleTrack.no] to switch them off; null when the file has none.
///
/// [subs] are the file's real subtitle tracks, [selectedId] what mpv reports
/// (`auto`, `no` or an id), [lastId] the track that was on before it was last
/// switched off here.
SubtitleTrack? subtitleToggleTarget({
  required List<SubtitleTrack> subs,
  required String selectedId,
  String? lastId,
}) {
  if (subs.isEmpty) return null;
  if (activeSubtitleId(subs, selectedId) != null) return SubtitleTrack.no();
  if (lastId != null) {
    for (final t in subs) {
      if (t.id == lastId) return t;
    }
  }
  for (final t in subs) {
    if (t.isDefault == true) return t;
  }
  return subs.first;
}
