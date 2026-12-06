/// Pure helpers behind the title page: what Play starts, which season is open,
/// the line under the title. No widgets, no providers.
library;

import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

import 'episode_title.dart';
import 'resume.dart';

/// What the Play / Resume button starts: the file, its queue, and whether it
/// carries progress.
class PlayTarget {
  const PlayTarget(this.file, this.playlist, {required this.resuming});
  final MediaFile file;
  final Playlist playlist;

  /// The file was started and not finished: the button says Resume.
  final bool resuming;
}

/// The movie file Play starts: one that was started and not finished, else the
/// first playable one. Null when nothing is playable.
MediaFile? pickMovieFile(List<MediaFile> files, Map<int, WatchState> states) {
  MediaFile? first;
  for (final f in files) {
    if (!f.playable) continue;
    first ??= f;
    final s = states[f.id];
    if (s != null && !s.watched && s.positionMs > 0) return f;
  }
  return first;
}

/// What Play starts for a title whose files are loaded. A series starts at its
/// first unwatched episode with the queue of its season variant; a movie or
/// event at [pickMovieFile], alone in its queue. Null when there is nothing
/// playable.
PlayTarget? playTarget({
  required TitleKind kind,
  required List<SeasonEpisodes> seasons,
  required List<MediaFile> files,
  required Map<int, WatchState> states,
}) {
  if (kind == TitleKind.series) {
    final f = pickResume(seasons, states);
    if (f == null) return null;
    final pl = PlaylistBuilder.forEpisode(seasons, f.id);
    if (pl == null) return null;
    return PlayTarget(f, pl, resuming: _started(states[f.id]));
  }
  final f = pickMovieFile(files, states);
  if (f == null) return null;
  // One file at a time: the other files of a movie are versions of it.
  return PlayTarget(
    f,
    PlaylistBuilder.single(f),
    resuming: _started(states[f.id]),
  );
}

bool _started(WatchState? s) => s != null && !s.watched && s.positionMs > 0;

/// The chip that is open. [chosenSeasonId] (the user's pick) wins while that
/// season still exists. Touch opens on the first season, as it always did;
/// pointer opens on the season of [resume].
int seasonIndexFor(
  List<SeasonEpisodes> ordered, {
  int? chosenSeasonId,
  MediaFile? resume,
  required bool pointer,
}) {
  if (ordered.isEmpty) return 0;
  if (chosenSeasonId != null) {
    final i = ordered.indexWhere((s) => s.season.id == chosenSeasonId);
    if (i >= 0) return i;
  }
  if (pointer && resume != null) {
    final i = ordered.indexWhere((s) => s.files.any((f) => f.id == resume.id));
    if (i >= 0) return i;
  }
  return 0;
}

/// `S02 · E05 — Title` for [file] of a series (the season number and the
/// episode label, then the cleaned episode title unless it is generic).
String? episodeLine({
  required MediaFile file,
  required String showName,
  required List<SeasonEpisodes> seasons,
}) {
  final season = seasons
      .where((s) => s.files.any((f) => f.id == file.id))
      .firstOrNull;
  if (season == null) return null;
  String two(int v) => v.toString().padLeft(2, '0');
  final head = [
    if (season.season.number > 0) 'S${two(season.season.number)}',
    if (episodeLabel(file).isNotEmpty) episodeLabel(file),
  ].join(' · ');
  final title = cleanEpisodeTitle(
    file.name,
    showName,
    episode: file.episode,
    special: season.season.number == 0,
  );
  final generic = RegExp(r'^(?:Episode|Special)(?: \d+)?$');
  return generic.hasMatch(title) ? head : '$head — $title';
}
