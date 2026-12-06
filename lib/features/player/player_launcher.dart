import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/title/ui/title_host.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';

/// Public entry points for starting playback (used by title/episode UI).
///
/// Playback happens in a title page ([TitleScreen]): every method ends in
/// [openPlaylist], which plays in the page that is already open for the title,
/// replaces a page of another title (closing its player first), or pushes a
/// page that starts playing at once. The media_kit Player is created by that
/// page and disposed with it. Resume position is applied automatically from
/// `Repository.watchState`.
///
/// Title files are loaded lazily (`Repository.upsertTitleFiles`): the entry
/// points that read a title's file rows take [EnsureLoaded] (e.g.
/// `TitleFilesLoader.ensureLoaded`) and wait for it before reading, so
/// playback never starts from an empty list. It may throw (offline); callers
/// show the error.
typedef EnsureLoaded = Future<void> Function(int titleId);

abstract final class PlayerLauncher {
  /// Play [playlist] (non-playable files are dropped) starting at
  /// [startIndex] of the list as given. Returns false when nothing playable.
  /// Earlier items stay reachable through "previous"; use
  /// `Playlist.fromIndex` semantics yourself if you want them dropped.
  static Future<bool> open(
    BuildContext context, {
    required List<MediaFile> playlist,
    int startIndex = 0,
    MediaTitle? title,
  }) async {
    final startId = startIndex >= 0 && startIndex < playlist.length
        ? playlist[startIndex].id
        : null;
    final pl = PlaylistBuilder.fromFiles(playlist, startFileId: startId);
    if (pl == null) return false;
    await openPlaylist(context, pl, title: title);
    return true;
  }

  /// Play a file that is already on this device (a finished download).
  /// [fileId] links it to the indexed `MediaFile` so resume / watched marks
  /// work; without it the file just plays.
  static Future<void> openLocal(
    BuildContext context, {
    required String path,
    int? fileId,
    MediaTitle? title,
  }) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    final file = MediaFile(
      id: fileId ?? -1,
      titleId: title?.id ?? -1,
      name: name,
      url: path,
      ext: dot < 0 ? '' : name.substring(dot + 1).toLowerCase(),
      playable: true,
    );
    return openPlaylist(context, PlaylistBuilder.single(file), title: title);
  }

  /// Play one file (e.g. a movie).
  static Future<void> openFile(
    BuildContext context,
    MediaFile file, {
    MediaTitle? title,
  }) => openPlaylist(context, PlaylistBuilder.single(file), title: title);

  /// Play an episode of a series: queue is its season plus following seasons
  /// of the same language variant (specials stay separate). Prev/next and
  /// autoplay work across the whole queue. Returns false when [fileId] is not
  /// a playable episode of [titleId].
  static Future<bool> openEpisode(
    BuildContext context,
    Repository repo, {
    required int titleId,
    required int fileId,
    MediaTitle? title,
    EnsureLoaded? ensureLoaded,
  }) async {
    await ensureLoaded?.call(titleId);
    if (!context.mounted) return false;
    final pl = PlaylistBuilder.forEpisode(await repo.seasons(titleId), fileId);
    if (pl == null || !context.mounted) return false;
    await openPlaylist(context, pl, title: title);
    return true;
  }

  /// Play a season from its first playable episode ("Play season").
  static Future<bool> openSeason(
    BuildContext context,
    Repository repo, {
    required int titleId,
    required int seasonId,
    MediaTitle? title,
    EnsureLoaded? ensureLoaded,
  }) async {
    await ensureLoaded?.call(titleId);
    if (!context.mounted) return false;
    final pl = PlaylistBuilder.forSeason(await repo.seasons(titleId), seasonId);
    if (pl == null || !context.mounted) return false;
    await openPlaylist(context, pl, title: title);
    return true;
  }

  /// Play a movie/event title from its first playable file (or [startFileId]),
  /// loading its files first. False when nothing is playable.
  static Future<bool> openTitle(
    BuildContext context,
    Repository repo, {
    required MediaTitle title,
    int? startFileId,
    EnsureLoaded? ensureLoaded,
  }) async {
    await ensureLoaded?.call(title.id);
    if (!context.mounted) return false;
    final files = await repo.titleFiles(title.id);
    if (!context.mounted) return false;
    return open(
      context,
      playlist: files,
      startIndex: startFileId == null
          ? 0
          : files.indexWhere((f) => f.id == startFileId),
      title: title,
    );
  }

  /// Lowest-level: plays [playlist] in a title page.
  ///
  /// - A page of the same title is above (the one [context] sits in, or the one
  ///   on top of [context]'s navigator): it plays the queue itself.
  /// - A page of another title is above: it is closed and replaced by the new
  ///   one (its player is gone before the next one starts).
  /// - Otherwise a page is pushed on [context]'s navigator (never the root one,
  ///   so it also works without the shell). Files that belong to no indexed
  ///   title get a page with only the player and the queue.
  ///
  /// Completes once the queue is handed over or the route pushed, not when
  /// playback ends.
  static Future<void> openPlaylist(
    BuildContext context,
    Playlist playlist, {
    MediaTitle? title,
  }) async {
    final scope = PlaybackScope.maybeOf(context);
    if (scope != null && scope.accepts(playlist)) return scope.play(playlist);
    final above = scope is TitlePageHost ? scope : titlePageAbove(context);
    if (above != null && above.accepts(playlist)) return above.play(playlist);
    final id = title?.id ?? playlist.current.titleId;
    final page = id > 0
        ? TitleScreen(titleId: id, autoplay: playlist)
        : TitleScreen.local(playlist);
    if (above != null) return above.replaceWith(page);
    unawaited(Navigator.of(context).push<void>(titleRoute(page)));
  }
}
