/// The title page, and the watch page: the player slot, what the title is, and
/// its episodes or files, in one route.
///
/// A click on a title opens the page and waits for Play: the slot shows a
/// preview (no player exists). Play, an episode, a resume card or a "Play" menu
/// item hand the page a queue; from then on one `InlinePlayer` lives in the
/// slot under one `GlobalKey`, so it survives every change of layout: pinned
/// on top (narrow windows), in the left column (wide), above both columns
/// (theater), or alone on the page (fullscreen). The slot is never inside a
/// lazy list.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/player/domain/boot_queue.dart' show sameQueue;
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/player/player_session.dart' show SessionState;
import 'package:watchdog/features/player/system_ui.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/player/ui/playlist_view.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/series/domain/playlist_labels.dart';
import 'package:watchdog/features/shell/shell_nav.dart'
    show shellFullscreenProvider;
import 'package:watchdog/features/shell/shortcuts.dart' show textFieldFocused;
import 'package:watchdog/tmdb/tmdb_images.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';

import '../resume.dart';
import '../series_state.dart';
import '../title_providers.dart';
import '../tmdb_title_providers.dart';
import 'episode_panel.dart';
import 'file_actions_sheet.dart' show showToast;
import 'preview.dart';
import 'related.dart';
import 'series_view.dart';
import 'title_actions_row.dart';
import 'title_header.dart';
import 'title_host.dart';
import 'tmdb_block.dart';
import 'watch_layout.dart';

class TitleScreen extends ConsumerStatefulWidget {
  /// The page of an indexed title. [autoplay] starts playing at once (resume
  /// cards and "Play" menu items); without it the page waits for Play.
  const TitleScreen({super.key, required this.titleId, this.autoplay})
    : queue = null;

  /// Ad-hoc local files that belong to no title (a download): only the player
  /// and its queue. The id is below 1.
  const TitleScreen.local(Playlist this.queue, {super.key})
    : titleId = -1,
      autoplay = null;

  final int titleId;
  final Playlist? autoplay;
  final Playlist? queue;

  @override
  ConsumerState<TitleScreen> createState() => _TitleScreenState();
}

class _TitleScreenState extends ConsumerState<TitleScreen>
    implements TitlePageHost {
  late final ProviderContainer _container;
  late final PlayerHandle _handle;
  final _slotKey = GlobalKey(debugLabel: 'player slot');
  final _pinnedScroll = ScrollController();
  final _leftScroll = ScrollController();
  final _panelScroll = ScrollController();

  NavigatorState? _navigator;
  ModalRoute<Object?>? _route;
  bool _fullscreen = false;
  bool _gone = false;
  bool _replacing = false;

  /// The season chip the user picked.
  int? _season;

  /// The file highlighted in the lists when the page was last built.
  int? _shownPlaying;

  bool get _local => widget.queue != null;
  int get _id => widget.titleId;

  // -------------------------------------------------------------- lifecycle

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _handle = PlayerHandle(
      initial: widget.queue ?? widget.autoplay,
      onProgressSaved: _progressSaved,
    );
    _handle.addListener(_rebuild);
    _handle.state.addListener(_onSession);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nav = Navigator.of(context);
    if (!identical(nav, _navigator)) {
      final old = _navigator;
      if (old != null) unregisterTitleHost(old, this);
      _navigator = nav;
      registerTitleHost(nav, this);
    }
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _gone = true;
    _handle.removeListener(_rebuild);
    _handle.state.removeListener(_onSession);
    final nav = _navigator;
    if (nav != null) unregisterTitleHost(nav, this);
    if (_fullscreen) _leaveFullscreenLater();
    // Children are disposed before their parent: the player is already gone
    // from the tree, its teardown is still running, and a session that starts
    // next waits for it. Progress is reported (and the lists refresh) only
    // once it has finished.
    final handle = _handle;
    try {
      _container
          .read(playerDisposalProvider)
          .track(handle.close())
          .whenComplete(handle.dispose);
    } catch (_) {
      // The app is shutting down.
      handle.dispose();
    }
    _pinnedScroll.dispose();
    _leftScroll.dispose();
    _panelScroll.dispose();
    super.dispose();
  }

  /// The player saved progress (an episode switch, completion, or the close):
  /// ticks, bars, Resume and Continue watching are read again.
  void _progressSaved() {
    try {
      if (!_local) _container.invalidate(titleDetailProvider(_id));
      _container.invalidate(continueWatchingProvider);
    } catch (_) {
      // The app is shutting down.
    }
  }

  /// A rebuild that is safe from a listener, whatever the phase.
  void _rebuild() {
    if (_gone || !mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  int? get _playingId =>
      _handle.state.value?.file.id ?? _handle.requested?.current.id;

  void _onSession() {
    if (_playingId != _shownPlaying) _rebuild();
  }

  // ---------------------------------------------------------- PlaybackHost

  @override
  int get titleId => _id;

  @override
  bool get isTop => _route?.isCurrent ?? false;

  @override
  bool accepts(Playlist p) {
    final q = widget.queue;
    if (q != null) return sameQueue(p, q);
    return _id > 0 && p.current.titleId == _id;
  }

  @override
  Future<void> play(Playlist p) => _handle.play(p);

  @override
  Future<void> pause() => _handle.pause();

  @override
  Future<void> replaceWith(Widget page) async {
    if (_gone || _replacing) return;
    _replacing = true;
    await _setFullscreen(false);
    // The old player is gone before the next page exists.
    await _handle.close();
    if (_gone || !mounted) return;
    unawaited(
      Navigator.of(context).pushReplacement<void, void>(titleRoute(page)),
    );
  }

  // ------------------------------------------------------------- fullscreen

  /// The one way in and out of fullscreen: the button, F, Esc, back, the
  /// error card, the shell ending it, the page going away.
  Future<void> _setFullscreen(bool on) async {
    if (_gone || _fullscreen == on) return;
    final shell = ref.read(shellFullscreenProvider.notifier);
    final ui = ref.read(playerSystemUiProvider);
    setState(() => _fullscreen = on);
    shell.set(on);
    await ui.fullscreen(on);
  }

  /// The page is leaving while in fullscreen: nothing may be written from
  /// `dispose`, so the shell and the window are told right after.
  void _leaveFullscreenLater() {
    final c = _container;
    scheduleMicrotask(() {
      try {
        c.read(shellFullscreenProvider.notifier).set(false);
        unawaited(c.read(playerSystemUiProvider).fullscreen(false));
      } catch (_) {
        // The app is shutting down.
      }
    });
  }

  void _setTheater(bool on) =>
      ref.read(uiPrefsProvider.notifier).setTheater(on);

  void _back() => unawaited(Navigator.maybePop(context));

  void _reload() {
    if (!_local) reloadTitleFiles(ref, _id);
  }

  // ------------------------------------------------------------------- keys

  bool _isReload(KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (kb.isAltPressed || kb.isMetaPressed || kb.isShiftPressed) return false;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.f5) return !kb.isControlPressed;
    return k == LogicalKeyboardKey.keyR && kb.isControlPressed;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (textFieldFocused) return KeyEventResult.ignored;
    // Reload the files, and keep the shell from refreshing the whole library.
    if (e is! KeyUpEvent && _isReload(e)) {
      if (e is KeyDownEvent) _reload();
      return KeyEventResult.handled;
    }
    return _handle.onKey(e, local: node.hasPrimaryFocus);
  }

  // ---------------------------------------------------------------- playing

  void _playPrimary(PlayTarget t) => unawaited(_handle.play(t.playlist));

  void _playFile(MediaFile f, TitleDetail d) {
    final pl = f.seasonId != null
        ? PlaylistBuilder.forEpisode(d.seasons, f.id)
        : PlaylistBuilder.single(f);
    if (pl != null) unawaited(_handle.play(pl));
  }

  void _playSeason(int seasonId, TitleDetail d) {
    final pl = PlaylistBuilder.forSeason(d.seasons, seasonId);
    if (pl != null) unawaited(_handle.play(pl));
  }

  Future<void> _refresh() async {
    _reload();
    try {
      await ref.read(titleFilesProvider(_id).future);
    } catch (_) {
      // The error row says it.
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    ref.listen(shellFullscreenProvider, (_, on) {
      // The shell ended it (back, a tab click, the page leaving).
      if (!on && _fullscreen) unawaited(_setFullscreen(false));
    });
    final pointer = isPointer(context);
    final showBack = chromeOf(context) == Chrome.compact;
    final theaterPref = ref.watch(uiPrefsProvider.select((p) => p.theater));
    final makePlayer = ref.watch(inlinePlayerBuilderProvider);
    final playing = _shownPlaying = _playingId;

    final detail = _local ? null : ref.watch(titleDetailProvider(_id));
    final load = _local ? null : ref.watch(titleFilesProvider(_id));
    if (!_local) {
      ref.listen(titleFilesProvider(_id), (prev, next) {
        // A failed refresh over files that are already shown: say so.
        if (next.hasError &&
            !next.isLoading &&
            (ref.read(titleDetailProvider(_id)).value?.title.filesLoaded ??
                false)) {
          showToast(
            context,
            describeLoadError(next.error!).message,
            error: true,
          );
        }
      });
      // Keeps the on-open TMDB lookup alive while the page is open.
      ref.watch(tmdbFetchProvider(_id));
    }
    final hasKey = ref.watch(tmdbConfigProvider).value?.auth != null;
    final info = !_local && hasKey && detail?.value != null
        ? ref.watch(tmdbInfoProvider(_id)).value
        : null;
    // Keep showing the previous data while a refresh is in flight.
    final d = detail?.value;

    final Widget body;
    if (!_local && d == null) {
      body = _Message(
        showBack: showBack,
        onBack: _back,
        child: detail!.when(
          loading: () => const CircularProgressIndicator(),
          error: (e, _) => Text('Error: $e'),
          data: (_) => const Text('Title not found.'),
        ),
      );
    } else {
      body = LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= Dim.twoColumn;
          final canTheater = pointer && wide;
          final theater = canTheater && theaterPref;
          final TitleDetail? td = d;
          final matched = info != null && info.status != TmdbStatus.unmatched;
          final phase = td == null ? FilesPhase.ready : filesPhase(td, load!);
          final series = td?.title.kind == TitleKind.series;
          final target = td == null || phase != FilesPhase.ready
              ? null
              : playTarget(
                  kind: td.title.kind,
                  seasons: td.seasons,
                  files: td.files,
                  states: td.states,
                );

          // ---- the slot
          Widget slot() {
            if (_handle.requested == null) {
              final art = td == null
                  ? null
                  : _artwork(td.title, matched ? info : null);
              return WatchPreview(
                name: td?.title.name ?? 'the video',
                backdropUrl: art?.$1,
                posterUrl: art?.$2,
                line: target == null ? null : _previewLine(td!, target),
                resuming: target?.resuming ?? false,
                loading: phase == FilesPhase.loading,
                onPlay: target == null ? null : () => _playPrimary(target),
                onBack: showBack ? _back : null,
              );
            }
            return KeyedSubtree(
              key: _slotKey,
              child: Semantics(
                container: true,
                label: 'Video player',
                child: makePlayer(
                  _handle,
                  fullscreen: _fullscreen,
                  onFullscreen: _setFullscreen,
                  theater: theater,
                  onTheater: canTheater ? _setTheater : null,
                  onBack: showBack ? _back : null,
                  title: td?.title,
                ),
              ),
            );
          }

          if (_fullscreen) return SizedBox.expand(child: slot());

          // ---- local files: the player and the queue
          if (td == null) {
            return _localLayout(c, slot(), wide: wide, theater: theater);
          }

          // ---- an indexed title
          final t = td.title;
          final seasons = displayOrder(td.seasons);
          final selected = seasonIndexFor(
            seasons,
            chosenSeasonId: _season,
            resume: target?.file,
            pointer: pointer,
          );
          final shown = playing == null
              ? target?.file
              : _fileById(td, playing) ?? target?.file;
          final subtitle = series && shown != null
              ? episodeLine(file: shown, showName: t.name, seasons: td.seasons)
              : null;
          final section = series
              ? SeriesView(
                  title: t,
                  seasons: seasons,
                  states: td.states,
                  phase: phase,
                  loadError: load!.error,
                  selected: selected,
                  onSelect: (id) => setState(() => _season = id),
                  resume: target?.file,
                  playingId: playing,
                  onPlayFile: (f) => _playFile(f, td),
                  onPlaySeason: (id) => _playSeason(id, td),
                  onReload: _reload,
                )
              : FilesSection(
                  title: t,
                  files: td.files,
                  states: td.states,
                  phase: phase,
                  loadError: load!.error,
                  playingId: playing,
                  onPlayFile: (f) => _playFile(f, td),
                  onReload: _reload,
                );
          final head = <Widget>[
            TitleHeader(t, subtitle: subtitle),
            TitleActionsRow(
              title: t,
              files: series ? const [] : td.files,
              states: td.states,
              target: target,
              phase: phase,
              onPlay: () => _playPrimary(target!),
              onPause: _handle.pause,
              wrap: pointer || wide,
            ),
            TmdbBlock(t),
          ];
          if (wide) {
            return WideLayout(
              constraints: c,
              slot: slot(),
              theater: theater,
              leftController: _leftScroll,
              left: [...head, if (series) RelatedRail(t.id)],
              panelController: _panelScroll,
              panel: [section, if (!series) RelatedGrid(t.id)],
            );
          }
          return PinnedLayout(
            constraints: c,
            slot: slot(),
            controller: _pinnedScroll,
            onRefresh: _refresh,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: head,
                ),
              ),
              section,
              SliverToBoxAdapter(child: RelatedRail(t.id)),
            ],
          );
        },
      );
    }

    return PlaybackScope(
      host: this,
      child: PopScope(
        // In fullscreen, back (button, gesture, Esc) first leaves fullscreen.
        canPop: !_fullscreen,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            // The page is on its way out, but is disposed only when the
            // transition has ended. A player that starts meanwhile (a tap on
            // the page underneath) must wait for this one: close it now.
            unawaited(_handle.close());
          } else if (_fullscreen) {
            unawaited(_setFullscreen(false));
          }
        },
        child: Focus(
          autofocus: true,
          // Holds the page's keys without being a Tab stop of its own.
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: Scaffold(
            backgroundColor: _fullscreen ? Colors.black : null,
            body: SafeArea(
              top: false,
              bottom: false,
              left: !_fullscreen,
              right: !_fullscreen,
              child: body,
            ),
          ),
        ),
      ),
    );
  }

  MediaFile? _fileById(TitleDetail d, int id) {
    for (final s in d.seasons) {
      for (final f in s.files) {
        if (f.id == id) return f;
      }
    }
    for (final f in d.files) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// What the preview names: the episode or the file that Play starts.
  String _previewLine(TitleDetail d, PlayTarget target) {
    if (d.title.kind == TitleKind.series) {
      return episodeLine(
            file: target.file,
            showName: d.title.name,
            seasons: d.seasons,
          ) ??
          target.file.name;
    }
    return target.file.name;
  }

  /// (backdrop, poster) of the preview: TMDB's backdrop, else the poster.
  (String?, String?) _artwork(MediaTitle t, TmdbInfo? info) {
    final backdrop = info == null
        ? null
        : tmdbImageUrl(info.backdropPath, TmdbImageSize.backdrop);
    final poster =
        t.posterUrl ??
        (info == null
            ? null
            : tmdbImageUrl(info.posterPath, TmdbImageSize.posterLarge));
    return (backdrop, poster);
  }

  /// The page of files that belong to no title: the player and its queue.
  Widget _localLayout(
    BoxConstraints c,
    Widget slot, {
    required bool wide,
    required bool theater,
  }) {
    final header = ValueListenableBuilder<SessionState?>(
      valueListenable: _handle.state,
      builder: (context, st, _) {
        final pl = st?.playlist ?? _handle.requested;
        if (pl == null) return const SizedBox.shrink();
        final labels = PlaylistLabels(pl, '');
        final pad = PagePad.of(context);
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        return Padding(
          padding: EdgeInsets.fromLTRB(pad, 14, pad, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  labels.rowLabel(pl.current),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                labels.line(pl.current),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: muted),
              ),
            ],
          ),
        );
      },
    );
    final queue = ValueListenableBuilder<SessionState?>(
      valueListenable: _handle.state,
      builder: (context, st, _) {
        final pl = st?.playlist ?? _handle.requested;
        if (pl == null || pl.length < 2) return const SizedBox.shrink();
        final labels = PlaylistLabels(pl, '');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(PagePad.of(context), 8, 16, 4),
              child: Text(
                'Playlist · ${pl.index + 1}/${pl.length}',
                key: const Key('queue-count'),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: PlaylistView(
                key: const Key('queue'),
                rows: labels.rows(),
                index: pl.index,
                onPick: _handle.playIndex,
              ),
            ),
          ],
        );
      },
    );
    if (wide) {
      return WideLayout(
        constraints: c,
        slot: slot,
        theater: theater,
        leftController: _leftScroll,
        left: [header],
        panelController: _panelScroll,
        panel: [SliverFillRemaining(hasScrollBody: true, child: queue)],
      );
    }
    return PagePad(
      pad: padFor(c.maxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SlotArea(size: slotSize(c.maxWidth, c.maxHeight), child: slot),
          header,
          const Divider(),
          Expanded(child: queue),
        ],
      ),
    );
  }
}

/// A line of text in the middle of the page (loading, error, not found), with
/// a back arrow where the page has no app bar.
class _Message extends StatelessWidget {
  const _Message({
    required this.showBack,
    required this.onBack,
    required this.child,
  });
  final bool showBack;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBack)
          Align(
            alignment: Alignment.centerLeft,
            child: BackButton(onPressed: onBack),
          ),
        Expanded(child: Center(child: child)),
      ],
    ),
  );
}
