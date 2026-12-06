import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/ui/format.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';

import '../tmdb_title_providers.dart';
import 'tmdb_block.dart' show formatRuntime, languageName;
import 'watch_layout.dart';

/// The title block under the player: the name, the episode that is up (series),
/// and one line of facts (year, quality, language, seasons, TMDB rating and
/// runtime). Everything TMDB adds appears only with a key and matched data.
class TitleHeader extends ConsumerWidget {
  const TitleHeader(this.t, {super.key, this.subtitle});
  final MediaTitle t;

  /// e.g. `S02 · E05 — The Heist` for the current or resume episode.
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = PagePad.of(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final accent = context.tokens.accent;
    final hasKey = ref.watch(tmdbConfigProvider).value?.auth != null;
    final info = hasKey ? ref.watch(tmdbInfoProvider(t.id)).value : null;
    final matched = info != null && info.status != TmdbStatus.unmatched;
    final style = TextStyle(fontSize: 13, color: muted);
    final facts = <Widget>[
      if (titleSubtitle(t).isNotEmpty) Text(titleSubtitle(t), style: style),
      if (t.kind == TitleKind.series && t.fileCount > 0)
        Text('${t.fileCount} episodes', style: style),
      if (matched && info.rating != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.star, size: 14, color: accent),
            const SizedBox(width: 3),
            Text(
              '${info.rating!.toStringAsFixed(1)}/10',
              key: const Key('tmdb-rating'),
              style: style.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      if (matched && info.runtime != null)
        Text(
          formatRuntime(info.runtime!),
          key: const Key('tmdb-runtime'),
          style: style,
        ),
      if (matched && info.originalLanguage != null)
        Text(
          'Original: ${languageName(info.originalLanguage!)}',
          key: const Key('tmdb-lang'),
          style: style,
        ),
      if (t.tags.isNotEmpty) Text(t.tags.join(', '), style: style),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 14, pad, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              t.name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              key: const Key('title-subtitle'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
          ],
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (i, f) in facts.indexed) ...[
                  if (i > 0) Text('·', style: style),
                  f,
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
