/// Which playlist a session that is still starting up will open. Pure Dart.
///
/// A session spends its first moments tuning mpv before it opens anything.
/// Anything asked for in that time ("play this episode instead", next,
/// previous) must replace what the session was created for, and boot must then
/// open the latest target once. Without this, boot re-requested the original
/// playlist and undid a `load` issued meanwhile.
library;

import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

class BootQueue {
  BootQueue(Playlist first) : _target = first;

  Playlist _target;
  bool _done = false;

  /// Boot has not finished: requests only replace [target].
  bool get booting => !_done;

  /// The playlist boot will open (or the last one it opened).
  Playlist get target => _target;

  /// While booting: [p] becomes the target and true is returned, so the caller
  /// starts nothing. After boot: false, the caller acts as usual.
  bool load(Playlist p) {
    if (_done) return false;
    _target = p;
    return true;
  }

  /// As [load], for a jump to item [i] of the held queue (out of range keeps
  /// the target but is still absorbed).
  bool playIndex(int i) {
    if (_done) return false;
    _target = _target.jumpTo(i) ?? _target;
    return true;
  }

  /// As [load], for "next" (at the end of the queue: unchanged).
  bool next() {
    if (_done) return false;
    _target = _target.next() ?? _target;
    return true;
  }

  /// As [load], for "previous" (at the start: unchanged). There is no position
  /// to restart yet, so it never means "restart the file".
  bool prev() {
    if (_done) return false;
    _target = _target.prev() ?? _target;
    return true;
  }

  /// Boot is over: returns the one playlist to open. Later requests act on the
  /// session as usual.
  Playlist complete() {
    _done = true;
    return _target;
  }
}

/// Two queues are the same list of files (their current index may differ):
/// the page re-requests the queue it already plays to jump inside it.
bool sameQueue(Playlist a, Playlist b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_sameFile(a.items[i], b.items[i])) return false;
  }
  return true;
}

bool _sameFile(MediaFile a, MediaFile b) =>
    identical(a, b) || (a.id == b.id && a.url == b.url);
