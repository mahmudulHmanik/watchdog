import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/player/player_providers.dart';

import '../resume.dart';
import '../title_providers.dart';
import 'compact_switch.dart';
import 'file_actions_sheet.dart' show describeError, showToast;
import 'file_tile.dart';
import 'files_state.dart';
import 'watch_layout.dart';

/// The episodes of a series, as slivers: heading, season chips, the
/// "3 / 10 · Autoplay next" row, season actions, then the episode rows (lazy).
/// Metadata and season chips (with stored episode counts) show at once; the
/// rows show loading / error / empty states until the title's files are loaded.
class SeriesView extends ConsumerWidget {
  const SeriesView({
    super.key,
    required this.title,
    required this.seasons,
    required this.states,
    required this.phase,
    required this.loadError,
    required this.selected,
    required this.onSelect,
    required this.resume,
    required this.playingId,
    required this.onPlayFile,
    required this.onPlaySeason,
    required this.onReload,
  });
  final MediaTitle title;

  /// In display order (numbered seasons, then specials).
  final List<SeasonEpisodes> seasons;
  final Map<int, WatchState> states;
  final FilesPhase phase;
  final Object? loadError;

  /// Index of the open season chip, and its pick.
  final int selected;
  final ValueChanged<int> onSelect;

  /// What Play starts next, and the file the player has loaded.
  final MediaFile? resume;
  final int? playingId;
  final ValueChanged<MediaFile> onPlayFile;
  final ValueChanged<int> onPlaySeason;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = PagePad.of(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final ready = phase == FilesPhase.ready;
    final t = title;

    Widget stateRow(int expected) => switch (phase) {
      FilesPhase.loading => FilesLoadingRows(
        rows: expected <= 0 ? 3 : expected.clamp(1, 6),
      ),
      FilesPhase.error => FilesErrorRow(error: loadError, onRetry: onReload),
      FilesPhase.ready => FilesEmptyRow(onReload: onReload),
    };

    if (seasons.isEmpty) {
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeading('Episodes', onReload: onReload),
            stateRow(0),
          ],
        ),
      );
    }

    Future<void> guarded(Future<Object?> Function() f) async {
      try {
        await f();
      } catch (e) {
        if (context.mounted) showToast(context, describeError(e), error: true);
      }
      ref
        ..invalidate(titleDetailProvider(t.id))
        ..invalidate(continueWatchingProvider);
    }

    final sel = seasons[selected.clamp(0, seasons.length - 1)];
    final autoplay =
        ref.watch(playerSettingsProvider).value?.autoplayNext ?? true;
    final playable = sel.files.where((f) => f.playable).toList();
    final allWatched =
        playable.isNotEmpty &&
        playable.every((f) => states[f.id]?.watched ?? false);
    final here = playingId ?? resume?.id;
    final curIdx = here == null
        ? -1
        : sel.files.indexWhere((f) => f.id == here);
    final shown = ready && sel.files.isNotEmpty ? sel.files.length : 1;
    final pointer = isPointer(context);

    Widget chip(int k) => ChoiceChip(
      label: Text(_chipLabel(seasons[k].season, ready)),
      selected: k == selected,
      onSelected: (_) => onSelect(seasons[k].season.id),
    );

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading('Episodes', onReload: onReload),
              // A mouse cannot swipe: the chips wrap, all in view.
              if (pointer)
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var k = 0; k < seasons.length; k++) chip(k),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: 52,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.fromLTRB(pad, 8, pad, 8),
                    itemCount: seasons.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, k) => chip(k),
                  ),
                ),
              if (ready)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    pad,
                    0,
                    pad > 4 ? pad - 4 : 0,
                    0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          curIdx >= 0
                              ? '${curIdx + 1} / ${sel.files.length} · Autoplay next'
                              : '${sel.files.length} episodes · Autoplay next',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                      ),
                      CompactSwitch(
                        key: const Key('autoplay-switch'),
                        value: autoplay,
                        onChanged: (v) => ref
                            .read(playerSettingsProvider.notifier)
                            .setAutoplayNext(v),
                      ),
                    ],
                  ),
                ),
              if (ready)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: pad > 8 ? pad - 8 : 0,
                  ),
                  child: Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.playlist_play),
                        label: const Text('Play season'),
                        onPressed: () => onPlaySeason(sel.season.id),
                      ),
                      TextButton.icon(
                        icon: Icon(
                          allWatched ? Icons.visibility_off : Icons.check,
                        ),
                        label: Text(
                          allWatched
                              ? 'Mark season unwatched'
                              : 'Mark season watched',
                        ),
                        onPressed: () => guarded(
                          () => ref
                              .read(repositoryProvider)
                              .markTitleWatched(
                                t.id,
                                seasonId: sel.season.id,
                                watched: !allWatched,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: shown,
          itemBuilder: (context, i) {
            if (!ready || sel.files.isEmpty) {
              return stateRow(sel.season.episodeCount);
            }
            final f = sel.files[i];
            return FileTile(
              key: ValueKey('file-${f.id}'),
              title: t,
              file: f,
              state: states[f.id],
              current: resume?.id == f.id,
              playing: playingId == f.id,
              special: sel.season.number == 0,
              siblings: sel.files.skip(i).toList(),
              onPlay: () => onPlayFile(f),
            );
          },
        ),
      ],
    );
  }

  static String _chipLabel(Season s, bool ready) => !ready && s.episodeCount > 0
      ? '${seasonLabel(s)} (${s.episodeCount})'
      : seasonLabel(s);
}

/// A section heading with, for a mouse, a reload button (F5 does the same).
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, required this.onReload});
  final String text;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final pad = PagePad.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 12, pad > 8 ? pad - 8 : 0, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (isPointer(context))
              IconButton(
                key: const Key('files-reload'),
                tooltip: 'Reload files (F5)',
                icon: const Icon(Icons.refresh),
                onPressed: onReload,
              ),
          ],
        ),
      ),
    );
  }
}
