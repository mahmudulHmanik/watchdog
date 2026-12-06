/// How a title page and the players it hosts find each other.
///
/// The page implements [PlaybackHost] and provides it through
/// [PlaybackScope]; `PlayerLauncher` asks it whether it can play something
/// itself before it pushes a page of its own.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

/// A page that plays in place: the title page.
abstract interface class PlaybackHost {
  /// Whether [p] belongs on this page: the same title (id above zero), or the
  /// local queue this page was opened with.
  bool accepts(Playlist p);

  /// Plays [p] here. Completes once the load is queued, not when playback ends.
  Future<void> play(Playlist p);

  /// Pauses playback (the external player is about to start).
  Future<void> pause();
}

/// The nearest title page above a widget, if there is one.
class PlaybackScope extends InheritedWidget {
  const PlaybackScope({super.key, required this.host, required super.child});

  final PlaybackHost host;

  /// Null when [c] is not under a title page. Does not rebuild [c].
  static PlaybackHost? maybeOf(BuildContext c) =>
      c.getInheritedWidgetOfExactType<PlaybackScope>()?.host;

  @override
  bool updateShouldNotify(PlaybackScope old) => host != old.host;
}

/// Player teardowns that are still running. Disposing a media_kit player takes
/// a moment and a page that replaces another starts its own player first, so
/// the new session waits for [idle] before it creates one: two players never
/// overlap (weak phones have few hardware decoders).
class PlayerDisposals {
  final _running = <Future<void>>{};

  /// Registers [teardown]. Its failure is swallowed (nothing is left to undo)
  /// and it leaves the set when it ends.
  Future<void> track(Future<void> teardown) {
    final safe = teardown.catchError((Object _) {});
    _running.add(safe);
    unawaited(safe.whenComplete(() => _running.remove(safe)));
    return safe;
  }

  /// Completes when every teardown registered so far, and any registered while
  /// waiting, has ended.
  Future<void> get idle async {
    while (_running.isNotEmpty) {
      await Future.wait(_running.toList());
    }
  }

  bool get busy => _running.isNotEmpty;
}

final playerDisposalProvider = Provider<PlayerDisposals>(
  (ref) => PlayerDisposals(),
);
