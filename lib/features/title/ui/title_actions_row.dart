import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/ui/actions_menu.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/format.dart';
import 'package:watchdog/platform/platform_api.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';

import '../series_state.dart';
import '../title_providers.dart';
import '../tmdb_title_providers.dart';
import 'file_actions_sheet.dart';
import 'tmdb_match_sheet.dart';
import 'watch_layout.dart';

/// The things to do with the whole title: Resume or Play, Download (a movie's
/// file), the external player, Copy link, Mark watched (a movie), Fix match
/// (with a TMDB key). One horizontally scrolling row, or a wrap on wide
/// windows and with a mouse. Episodes have their own menu.
class TitleActionsRow extends ConsumerWidget {
  const TitleActionsRow({
    super.key,
    required this.title,
    required this.files,
    required this.states,
    required this.target,
    required this.phase,
    required this.onPlay,
    required this.onPause,
    this.wrap = false,
  });
  final MediaTitle title;

  /// A movie's or event's files (empty for a series).
  final List<MediaFile> files;
  final Map<int, WatchState> states;

  /// What Play starts; null while there is nothing to play.
  final PlayTarget? target;
  final FilesPhase phase;
  final VoidCallback onPlay;

  /// Stops the in-app player before another app takes over.
  final Future<void> Function() onPause;
  final bool wrap;

  bool get _series => title.kind == TitleKind.series;

  /// The one file of [list], else the one picked from a menu.
  Future<MediaFile?> _choose(BuildContext context, List<MediaFile> list) async {
    if (list.length == 1) return list.single;
    MediaFile? picked;
    await showActions(context, [
      for (final f in list)
        MenuAction(
          f.name,
          Icons.insert_drive_file_outlined,
          () => picked = f,
          detail: [
            if (qualityOfName(f.name) != null) '${qualityOfName(f.name)}p',
            if (f.sizeKb != null) formatSizeKb(f.sizeKb),
            f.ext.toUpperCase(),
          ].join(' · '),
        ),
    ]);
    return picked;
  }

  Future<void> _guard(BuildContext context, Future<void> Function() run) async {
    try {
      await run();
    } catch (e) {
      if (context.mounted) showToast(context, describeError(e), error: true);
    }
  }

  void _refresh(WidgetRef ref) => ref
    ..invalidate(titleDetailProvider(title.id))
    ..invalidate(continueWatchingProvider);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = PagePad.of(context);
    final ready = phase == FilesPhase.ready;
    final loading = phase == FilesPhase.loading;
    final playable = ready && target != null;
    final platform = ref.read(platformApiProvider);
    final cfg = ref.watch(tmdbConfigProvider).value;
    final info = cfg?.auth == null
        ? null
        : ref.watch(tmdbInfoProvider(title.id)).value;
    final matched = info != null && info.status != TmdbStatus.unmatched;
    final hasFiles = files.isNotEmpty;
    final watched = target == null
        ? false
        : states[target!.file.id]?.watched ?? false;

    Widget chip(
      String key,
      IconData icon,
      String label,
      VoidCallback? onPressed, {
      String? tooltip,
    }) => ActionChip(
      key: Key(key),
      avatar: Icon(icon, size: 18),
      label: Text(label),
      tooltip: tooltip ?? label,
      onPressed: onPressed,
    );

    final items = <Widget>[
      FilledButton.icon(
        key: const Key('title-play'),
        icon: loading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.play_arrow),
        label: Text(target?.resuming ?? false ? 'Resume' : 'Play'),
        onPressed: playable ? onPlay : null,
      ),
      if (!_series)
        chip(
          'title-download',
          Icons.download,
          'Download',
          hasFiles
              ? () => _guard(context, () async {
                  final f = await _choose(context, files);
                  if (f != null && context.mounted) {
                    await startDownload(context, ref, f);
                  }
                })
              : null,
        ),
      chip(
        'title-external',
        Icons.open_in_new,
        'External player',
        playable
            ? () => _guard(context, () async {
                final f = target!.file;
                await onPause();
                await platform.openExternal([
                  ExternalMedia(url: f.url, title: '${title.name} - ${f.name}'),
                ]);
              })
            : null,
        tooltip: 'Open in external player',
      ),
      chip(
        'title-copy',
        Icons.link,
        'Copy link',
        _series || hasFiles
            ? () => _guard(context, () async {
                final url = _series
                    ? title.folderUrl
                    : (await _choose(context, files))?.url;
                if (url == null) return;
                await platform.copyUrl(url);
                if (context.mounted) showToast(context, 'Link copied');
              })
            : null,
      ),
      if (!_series)
        chip(
          'title-watched',
          watched ? Icons.visibility_off : Icons.check,
          watched ? 'Mark unwatched' : 'Mark watched',
          playable
              ? () => _guard(context, () async {
                  await ref
                      .read(repositoryProvider)
                      .markWatched(target!.file.id, watched: !watched);
                  _refresh(ref);
                })
              : null,
        ),
      if (matched)
        chip(
          'tmdb-fix',
          Icons.manage_search,
          'Fix match',
          () => showTmdbMatchSheet(context, title),
          tooltip: 'Fix the TMDB match',
        ),
    ];

    if (wrap) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, 8, pad, 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: items,
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 8),
      child: Row(
        children: [
          for (final (i, w) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            w,
          ],
        ],
      ),
    );
  }
}
