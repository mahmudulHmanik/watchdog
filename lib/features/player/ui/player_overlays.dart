/// What is drawn over (and as) the video besides the controls: the video with
/// its subtitle view, the buffering spinner, the error card and the
/// next-episode countdown. Shared by the full-screen player and the in-page
/// one.
library;

import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/domain/subtitle_style.dart';
import 'package:watchdog/features/player/player_session.dart';
import 'package:watchdog/features/player/ui/player_error_card.dart';
import 'package:watchdog/features/series/domain/playlist_labels.dart';
import 'package:watchdog/platform/external_player.dart';
import 'package:watchdog/platform/platform_api.dart';

/// The video, with the Flutter subtitle view on Android (Linux: mpv draws the
/// subtitles). Subtitles are bigger in [fullscreen]. No media_kit controls:
/// ours sit on top.
Widget buildPlayerVideo(PlaybackSession s, {required bool fullscreen}) =>
    ValueListenableBuilder<SubtitleStyle>(
      valueListenable: s.subStyle,
      builder: (_, st, _) => Video(
        controller: s.video,
        controls: NoVideoControls,
        fill: Colors.black,
        wakelock: true,
        subtitleViewConfiguration: SubtitleViewConfiguration(
          visible: !PlayerSession.useMpvSubtitles,
          style: TextStyle(
            height: 1.4,
            fontSize: (fullscreen ? 32.0 : 20.0) * st.scale,
            color: st.yellow
                ? const Color(0xFFFFFF00)
                : const Color(0xFFFFFFFF),
            backgroundColor: st.box ? const Color(0xAA000000) : null,
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            24 + (100 - st.pos) * (fullscreen ? 3.0 : 1.0),
          ),
        ),
      ),
    );

/// Spinner while the player buffers. Never takes a tap.
class BufferingIndicator extends StatelessWidget {
  const BufferingIndicator({super.key, required this.session});
  final PlaybackSession session;

  @override
  Widget build(BuildContext context) {
    final p = session.player;
    return IgnorePointer(
      child: StreamBuilder<bool>(
        stream: p.stream.buffering,
        initialData: p.state.buffering,
        builder: (_, b) => Center(
          child: (b.data ?? false)
              ? const CircularProgressIndicator()
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// The error card, centred and scaled down to fit a small slot. [onClose] null
/// hides the Close button (nothing to close).
class PlayerErrorView extends StatelessWidget {
  const PlayerErrorView({
    super.key,
    required this.session,
    required this.state,
    required this.onExternal,
    this.onClose,
  });
  final PlaybackSession session;
  final SessionState state;
  final VoidCallback? onClose;
  final VoidCallback onExternal;

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: PlayerErrorCard(
        message: state.error!,
        countdown: state.countdown,
        countdownLabel: state.countdownLabel,
        hasNext: state.playlist.hasNext,
        decoderFailure: state.decoderFailure,
        onRetry: session.retry,
        onCancel: session.cancelCountdown,
        onSkip: session.next,
        onClose: onClose,
        onExternal: onExternal,
      ),
    ),
  );
}

/// Hands the failing [file] to an installed external player (VLC, MX, mpv). A
/// failure is shown on [messenger].
Future<void> openFileExternally(
  PlatformApi platform,
  ScaffoldMessengerState? messenger,
  MediaFile file,
  MediaTitle? title,
) async {
  try {
    if (file.url.startsWith('http')) {
      await platform.openExternal([
        ExternalMedia(
          url: file.url,
          title: title == null ? file.name : '${title.name} - ${file.name}',
        ),
      ]);
    } else {
      await platform.openLocalFile(file.url);
    }
  } catch (e) {
    final msg = e is ExternalPlayerException ? e.userMessage : 'Failed: $e';
    messenger?.showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// "Next episode in 5s" with Play now / Cancel, bottom right above the seek bar.
class CountdownCard extends StatelessWidget {
  const CountdownCard({
    super.key,
    required this.session,
    required this.state,
    this.title,
  });
  final PlaybackSession session;
  final SessionState state;
  final MediaTitle? title;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Align(
      alignment: Alignment.bottomRight,
      child: SafeArea(
        child: Padding(
          // Clear of the controls; a short slot keeps the card on screen.
          padding: EdgeInsets.fromLTRB(16, 16, 16, c.maxHeight < 300 ? 56 : 96),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${state.countdownLabel} in ${state.countdown}s'),
                      Text(
                        state.playlist.nextFile == null
                            ? ''
                            : PlaylistLabels(
                                state.playlist,
                                title?.name ?? '',
                              ).line(state.playlist.nextFile!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      // A Wrap: at a large text scale the two buttons go on
                      // two lines instead of overflowing the card.
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            onPressed: session.advanceNow,
                            child: const Text('Play now'),
                          ),
                          TextButton(
                            onPressed: session.cancelCountdown,
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
