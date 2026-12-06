import 'dart:math' as math;

import 'package:watchdog/features/browse/ui/app_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/search/search_providers.dart';
import 'package:watchdog/features/settings/settings_target.dart';
import 'package:watchdog/features/settings/tmdb_ui_providers.dart';
import 'package:watchdog/tmdb/tmdb_images.dart';
import 'package:watchdog/tmdb/tmdb_models.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';
import 'package:watchdog/tmdb/tmdb_sync.dart';

import '../tmdb_title_providers.dart';
import 'tmdb_match_sheet.dart';
import 'watch_layout.dart';

/// Show the search tab filtered by [f] (genre / actor tap).
void openSearchWith(BuildContext context, WidgetRef ref, BrowseFilter f) {
  // Read everything before popping: this widget is gone afterwards.
  ref.read(searchFilterProvider.notifier).set(f);
  ref.read(navIndexProvider.notifier).go(tabSearch);
  Navigator.of(context).popUntil((r) => r.isFirst);
}

void openSettingsTab(BuildContext context, WidgetRef ref) {
  ref.read(settingsTargetProvider.notifier).open(SettingsPage.tmdb);
  ref.read(navIndexProvider.notifier).go(tabSettings);
  Navigator.of(context).popUntil((r) => r.isFirst);
}

/// ISO 639-1 codes TMDB uses for `original_language`; unknown codes show as is.
const _langNames = {
  'en': 'English',
  'hi': 'Hindi',
  'bn': 'Bengali',
  'ta': 'Tamil',
  'te': 'Telugu',
  'ml': 'Malayalam',
  'kn': 'Kannada',
  'mr': 'Marathi',
  'pa': 'Punjabi',
  'ur': 'Urdu',
  'ko': 'Korean',
  'ja': 'Japanese',
  'zh': 'Chinese',
  'cn': 'Cantonese',
  'es': 'Spanish',
  'fr': 'French',
  'de': 'German',
  'it': 'Italian',
  'pt': 'Portuguese',
  'ru': 'Russian',
  'ar': 'Arabic',
  'tr': 'Turkish',
  'th': 'Thai',
  'id': 'Indonesian',
};

String languageName(String code) => _langNames[code] ?? code.toUpperCase();

String formatRuntime(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// Everything TMDB adds below the title block: tagline, overview, genres and
/// cast, or one line saying why there is none (no key, looking up, failed,
/// unmatched). Shows nothing for events and while the key setting is still
/// loading.
class TmdbBlock extends ConsumerWidget {
  const TmdbBlock(this.t, {super.key});
  final MediaTitle t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(tmdbConfigProvider).value;
    if (cfg == null || t.kind == TitleKind.event) return const SizedBox();
    final pad = PagePad.of(context);
    if (cfg.auth == null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            key: const Key('tmdb-hint'),
            onTap: () => openSettingsTab(context, ref),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Add a TMDB key in Settings for details',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final info = ref.watch(tmdbInfoProvider(t.id)).value;
    final fetch = ref.watch(tmdbFetchProvider(t.id));
    final matched = info != null && info.status != TmdbStatus.unmatched;
    if (matched) return TmdbDetailsView(t, info);
    return _StatusRow(
      t,
      loading: fetch.isLoading,
      failed: fetch.value?.status == TmdbFetchStatus.failed
          ? fetch.value!.error
          : null,
    );
  }
}

/// One line (at least 48 px, so the area does not jump between loading,
/// unmatched and failed) for the states without details; it wraps under big
/// text.
class _StatusRow extends ConsumerWidget {
  const _StatusRow(this.t, {required this.loading, this.failed});
  final MediaTitle t;
  final bool loading;
  final Object? failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final style = TextStyle(fontSize: 13, color: muted);
    final pad = PagePad.of(context);
    Widget child;
    if (loading) {
      child = Row(
        key: const Key('tmdb-loading'),
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              'Looking up on TMDB...',
              style: style,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    } else if (failed != null) {
      // Wraps under big text: the button drops under the message.
      child = Wrap(
        key: const Key('tmdb-failed'),
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off, size: 16, color: muted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  tmdbErrorText(failed!),
                  style: style,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          TextButton(
            key: const Key('tmdb-retry'),
            onPressed: () => ref.invalidate(tmdbFetchProvider(t.id)),
            child: const Text('Retry'),
          ),
        ],
      );
    } else {
      child = Wrap(
        key: const Key('tmdb-unmatched'),
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('No match on TMDB', style: style),
          TextButton(
            key: const Key('tmdb-find'),
            onPressed: () => showTmdbMatchSheet(context, t),
            child: const Text('Find on TMDB'),
          ),
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(alignment: Alignment.centerLeft, child: child),
      ),
    );
  }
}

/// The tagline, a two-line overview, genre chips and the cast. The facts
/// (rating, runtime, original language) are in the title block, "Fix match" is
/// among the action chips.
class TmdbDetailsView extends ConsumerWidget {
  const TmdbDetailsView(this.t, this.info, {super.key});
  final MediaTitle t;
  final TmdbInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final pad = PagePad.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (info.tagline != null)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 4, pad, 8),
            child: Text(
              info.tagline!,
              key: const Key('tmdb-tagline'),
              style: TextStyle(fontStyle: FontStyle.italic, color: muted),
            ),
          ),
        if (info.overview != null) _Overview(info.overview!),
        if (info.genres.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in info.genres)
                  ActionChip(
                    key: Key('genre-${g.id}'),
                    label: Text(g.name),
                    onPressed: () => openSearchWith(
                      context,
                      ref,
                      BrowseFilter(genreIds: {g.id}),
                    ),
                  ),
              ],
            ),
          ),
        if (info.cast.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 8, pad, 4),
            child: Semantics(
              header: true,
              child: const Text(
                'Cast',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          SizedBox(
            height: _castHeight(MediaQuery.textScalerOf(context)),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: math.max(0, pad - 4)),
              itemCount: info.cast.length,
              itemBuilder: (context, i) => _CastTile(
                info.cast[i],
                onTap: () => openSearchWith(
                  context,
                  ref,
                  BrowseFilter(personId: info.cast[i].personId),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Two lines of the overview (at most [Dim.prose] wide) and, when there is
/// more, "more" / "less".
class _Overview extends StatefulWidget {
  const _Overview(this.text);
  final String text;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pad = PagePad.of(context);
    final style = DefaultTextStyle.of(context).style;
    final accent = context.tokens.accent;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Dim.prose),
          child: LayoutBuilder(
            builder: (context, c) {
              final painter = TextPainter(
                text: TextSpan(text: widget.text, style: style),
                maxLines: 2,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout(maxWidth: c.maxWidth);
              final more = painter.didExceedMaxLines;
              painter.dispose();
              return InkWell(
                key: const Key('tmdb-overview'),
                onTap: more || _open
                    ? () => setState(() => _open = !_open)
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.text,
                      maxLines: _open ? null : 2,
                      overflow: _open
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                    ),
                    if (more || _open)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          _open ? 'less' : 'more',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A cast tile: the photo, two lines for the name and one for the character,
/// which grow with the text size.
double _castHeight(TextScaler scaler) =>
    (8 + 64 + 4 + 1.45 * (2 * scaler.scale(12) + scaler.scale(11)) + 4)
        .ceilToDouble();

class _CastTile extends StatelessWidget {
  const _CastTile(this.c, {required this.onTap});
  final TmdbCastMember c;
  final VoidCallback onTap;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final l = parts.toList();
    if (l.isEmpty) return '?';
    if (l.length == 1) return l.first.characters.first.toUpperCase();
    return (l.first.characters.first + l.last.characters.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tk = context.tokens;
    final url = tmdbImageUrl(c.profilePath, TmdbImageSize.profile);
    final fallback = Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      color: cs.surfaceContainerHigh,
      child: Text(
        initials(c.name),
        style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurface),
      ),
    );
    return InkWell(
      key: Key('cast-${c.personId}'),
      onTap: onTap,
      child: SizedBox(
        width: 84,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: tk.radius(999),
                child: url == null
                    ? fallback
                    : AppImage(
                        url,
                        width: 64,
                        height: 64,
                        cacheWidth: 128,
                        fallback: fallback,
                      ),
              ),
              const SizedBox(height: 4),
              Text(
                c.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (c.character != null)
                Text(
                  c.character!,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Backdrop artwork. [fill]: fills the box it is given (the player slot's
/// preview); otherwise a 180 px band that fades into the page background.
class TmdbBackdrop extends StatelessWidget {
  const TmdbBackdrop(this.url, {super.key, this.fill = false});
  final String url;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final image = AppImage(
      url,
      cacheWidth: 1080,
      fallback: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
      ),
    );
    if (fill) {
      return SizedBox.expand(key: const Key('tmdb-backdrop'), child: image);
    }
    return SizedBox(
      key: const Key('tmdb-backdrop'),
      height: 180,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          image,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg.withValues(alpha: 0), bg],
                stops: const [0.5, 1],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
