import 'package:material_ui/material_ui.dart';
import 'package:watchdog/data/models.dart';

import '../title_providers.dart';
import 'file_tile.dart';
import 'files_state.dart';
import 'series_view.dart' show SectionHeading;

/// The files of a movie or event, as slivers (the wide layout's side panel
/// scrolls them next to the player): one row per file (the loading,
/// error and empty states take their place before they are known).
class FilesSection extends StatelessWidget {
  const FilesSection({
    super.key,
    required this.title,
    required this.files,
    required this.states,
    required this.phase,
    required this.loadError,
    required this.playingId,
    required this.onPlayFile,
    required this.onReload,
  });
  final MediaTitle title;
  final List<MediaFile> files;
  final Map<int, WatchState> states;
  final FilesPhase phase;
  final Object? loadError;

  /// The file the player has loaded.
  final int? playingId;
  final ValueChanged<MediaFile> onPlayFile;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final ready = phase == FilesPhase.ready;
    final shown = ready && files.isNotEmpty ? files.length : 1;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: SectionHeading(
            ready && files.length > 1 ? 'Files (${files.length})' : 'Files',
            onReload: onReload,
          ),
        ),
        SliverList.builder(
          itemCount: shown,
          itemBuilder: (context, i) {
            switch (phase) {
              case FilesPhase.loading:
                return FilesLoadingRows(
                  label: 'Loading files…',
                  rows: title.fileCount.clamp(1, 4),
                );
              case FilesPhase.error:
                return FilesErrorRow(error: loadError, onRetry: onReload);
              case FilesPhase.ready:
                if (files.isEmpty) return FilesEmptyRow(onReload: onReload);
            }
            final f = files[i];
            return FileTile(
              key: ValueKey('file-${f.id}'),
              title: title,
              file: f,
              state: states[f.id],
              playing: playingId == f.id,
              onPlay: () => onPlayFile(f),
            );
          },
        ),
      ],
    );
  }
}
