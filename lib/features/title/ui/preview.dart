import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/features/browse/ui/app_image.dart';

import 'tmdb_block.dart' show TmdbBackdrop;

/// What the player slot shows before Play: artwork on black and one big Play
/// (or Resume) button. It creates no player; pressing it asks the page to.
///
/// The slot is on black whatever the theme, so the artwork scrim and the text
/// over it are black and white, like the player's own controls.
class WatchPreview extends StatelessWidget {
  const WatchPreview({
    super.key,
    required this.name,
    this.backdropUrl,
    this.posterUrl,
    this.line,
    this.resuming = false,
    this.loading = false,
    this.onPlay,
    this.onBack,
  });

  /// For the screen reader: "Play" and the name.
  final String name;

  /// TMDB backdrop, else the poster; on black.
  final String? backdropUrl, posterUrl;

  /// The file or episode that Play starts.
  final String? line;
  final bool resuming;

  /// The files are still being listed: the button waits, with a spinner.
  final bool loading;

  /// Null: nothing to play (yet).
  final VoidCallback? onPlay;

  /// A back arrow over the artwork (phones: the page has no app bar).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final enabled = onPlay != null && !loading;
    final verb = resuming ? 'Resume' : 'Play';
    final Widget art;
    if (backdropUrl != null) {
      art = TmdbBackdrop(backdropUrl!, fill: true);
    } else if (posterUrl != null) {
      art = AppImage(
        posterUrl!,
        fit: BoxFit.contain,
        cacheWidth: 600,
        fallback: const SizedBox.expand(),
      );
    } else {
      art = const SizedBox.expand();
    }
    final glyph = SizedBox(
      width: 64,
      height: 64,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: t.accent.withValues(alpha: enabled ? 1 : 0.5),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: loading
              ? SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: t.palette.onAccent,
                  ),
                )
              : Icon(Icons.play_arrow, size: 38, color: t.palette.onAccent),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        ExcludeSemantics(child: art),
        ExcludeSemantics(
          child: ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
        ),
        Semantics(
          button: true,
          enabled: enabled,
          label: loading ? 'Loading files' : '$verb $name',
          excludeSemantics: true,
          onTap: enabled ? onPlay : null,
          child: InkWell(
            key: const Key('preview-play'),
            onTap: enabled ? onPlay : null,
            child: Center(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        glyph,
                        if (line != null && line!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Text(
                              line!,
                              key: const Key('preview-line'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (onBack != null)
          Align(
            alignment: Alignment.topLeft,
            child: BackButton(color: Colors.white, onPressed: onBack),
          ),
      ],
    );
  }
}
