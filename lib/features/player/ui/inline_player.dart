/// The player that lives inside the title page.
///
/// The page owns a [PlayerHandle]. Until [PlayerHandle.requested] is set the
/// slot shows the page's own preview (artwork and a Play button) and no
/// [InlinePlayer] is mounted, so no media_kit `Player` exists. From the first
/// request on the page mounts one [InlinePlayer] (always with the same
/// `GlobalKey`, whatever the layout) and it creates its session from
/// [PlayerHandle.requested]. The widget attaches itself as the handle's
/// [PlayerControl] in `initState` and detaches in `dispose`. The page talks
/// only to the handle, so tests can swap the widget for a fake
/// (`inlinePlayerBuilderProvider`) and never load media_kit.
///
/// The page, not the player, owns fullscreen: the widget only asks for it
/// ([InlinePlayer.onFullscreen]) and the page applies it (`PlayerSystemUi`,
/// shell chrome). The player only takes the portrait hold (phones).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/domain/boot_queue.dart';
import 'package:watchdog/features/player/domain/player_speeds.dart';
import 'package:watchdog/features/player/player_providers.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/player/system_ui.dart';
import 'package:watchdog/features/player/ui/player_controls.dart';
import 'package:watchdog/features/player/ui/player_gestures.dart';
import 'package:watchdog/features/player/ui/player_keys.dart';
import 'package:watchdog/features/player/ui/player_overlays.dart';
import 'package:watchdog/features/player/ui/player_seams.dart';
import 'package:watchdog/features/player/ui/pointer_surface.dart';
import 'package:watchdog/features/player/ui/track_sheet.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/shell/shortcuts.dart' show textFieldFocused;
import 'package:watchdog/platform/app_dirs.dart' show pickerCopiesDir;
import 'package:watchdog/platform/platform_api.dart';
import 'package:watchdog/platform/storage.dart' show clearPlayerTemp;

import '../player_session.dart' show PlaybackSession, SessionState;

/// What the page needs from a mounted player. [InlinePlayer] implements it and
/// attaches itself to the handle.
abstract interface class PlayerControl {
  /// Plays [p] now: the same queue at another index is a jump, anything else
  /// replaces the queue. Latest request wins.
  Future<void> load(Playlist p);

  /// Pauses, and holds: a start that is queued, booting or retrying in
  /// software opens paused (or not at all) until the user presses play, and a
  /// running next-episode or skip countdown is cancelled.
  Future<void> pause();

  /// Saves the position, drops the video, disposes the session. Idempotent.
  Future<void> close();

  /// Shortcuts. The page-wide ones (K J L M F T, Shift+N/P, digits, `<` `>`,
  /// C) are always offered; Space, the arrows, Home and End only with
  /// [local]: the page itself or the video has the keyboard focus, so a
  /// focused button or list keeps them.
  KeyEventResult onKey(KeyEvent e, {bool local = false});
}

/// The page's end of the player: what was asked for, and the mounted control.
class PlayerHandle extends ChangeNotifier {
  PlayerHandle({Playlist? initial, required this._onProgressSaved})
    : _requested = initial;

  final VoidCallback _onProgressSaved;
  Playlist? _requested;
  PlayerControl? _control;
  PlayerControl? _detached;
  Future<void>? _closing;
  bool _pausePending = false;

  /// The queue the user asked to play; null while the page is only a preview.
  /// A control that is created later starts from this, read after its last
  /// `await`, so a request made while it boots is never lost.
  Playlist? get requested => _requested;

  /// A player is mounted and can be driven.
  bool get attached => _control != null;

  bool get closed => _closing != null;

  /// The session's state, mirrored by the mounted control (null: no session).
  /// The page reads the current file, errors and countdowns from here.
  final ValueNotifier<SessionState?> state = ValueNotifier(null);

  /// Silent: both calls come from the player's `initState` and `dispose`,
  /// where telling a listener to rebuild would be an error.
  void attach(PlayerControl c) {
    _control = c;
    _detached = null;
  }

  /// The control stays reachable for [close]: children are disposed before the
  /// page that owns the handle, so the page closes after the player is gone
  /// and must still wait for the session's teardown.
  void detach(PlayerControl c) {
    if (!identical(_control, c)) return;
    _control = null;
    _detached = c;
  }

  /// Starts [p]: the first call makes the slot create its session, later ones
  /// switch the file. Ignored once the handle is closed.
  Future<void> play(Playlist p) {
    if (closed) return Future.value();
    _requested = p;
    _pausePending = false;
    notifyListeners();
    return _control?.load(p) ?? Future.value();
  }

  /// Jumps to item [i] of the requested queue (no-op without one).
  void playIndex(int i) {
    final p = _requested?.jumpTo(i);
    if (p != null) unawaited(play(p));
  }

  /// Pauses (see [PlayerControl.pause]). Before the control is mounted the
  /// request is kept for it: [takePendingPause].
  Future<void> pause() {
    final c = _control;
    if (c != null) return c.pause();
    if (_requested != null) _pausePending = true;
    return Future.value();
  }

  /// For a control that is just being created: whether a pause was asked for
  /// while it was not there yet. Reading it clears it.
  bool takePendingPause() {
    final v = _pausePending;
    _pausePending = false;
    return v;
  }

  /// Saves progress and disposes the session, then reports it
  /// ([onProgressSaved]) so ticks, bars and Resume are refreshed. Idempotent:
  /// every call returns the same future. Never throws.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    final c = _control ?? _detached;
    final played = _requested != null;
    try {
      await c?.close();
    } catch (_) {
      // Nothing left to undo; the progress write is best effort.
    }
    if (played) _onProgressSaved();
  }

  /// The control saved progress at an episode switch or completion.
  void progressSaved() {
    if (!closed) _onProgressSaved();
  }

  KeyEventResult onKey(KeyEvent e, {bool local = false}) =>
      _control?.onKey(e, local: local) ?? KeyEventResult.ignored;

  @override
  void dispose() {
    state.dispose();
    super.dispose();
  }
}

/// The player slot: the video, its controls and gestures, the error and
/// countdown cards. It owns the session (created on the first request,
/// disposed by `close` or with the widget) and fills the constraints the page
/// gives it.
class InlinePlayer extends ConsumerStatefulWidget {
  const InlinePlayer({
    super.key,
    required this.handle,
    required this.fullscreen,
    required this.onFullscreen,
    this.theater = false,
    this.onTheater,
    this.onBack,
    this.title,
  });

  final PlayerHandle handle;

  /// The page is in fullscreen; the page owns this state.
  final bool fullscreen;
  final ValueChanged<bool> onFullscreen;

  /// Wide layout with the video taking the whole width (pointer only).
  final bool theater;
  final ValueChanged<bool>? onTheater;

  /// A back arrow in the top row of the controls (phones: the page has no
  /// app bar). Null: none.
  final VoidCallback? onBack;

  /// Shown above the file name.
  final MediaTitle? title;

  @override
  ConsumerState<InlinePlayer> createState() => _InlinePlayerState();
}

class _InlinePlayerState extends ConsumerState<InlinePlayer>
    with WidgetsBindingObserver
    implements PlayerControl {
  PlaybackSession? _session;
  bool _booting = false;

  /// `close()` was called: no new session, the video comes off the tree.
  bool _closed = false;

  /// This State was disposed.
  bool _gone = false;

  /// The `Video` widget is in the tree; `close()` takes it out before it
  /// disposes the session.
  bool _videoOn = true;
  Future<void>? _closing;

  /// `pause()` arrived while the session was still being created.
  bool _holdPause = false;
  String? _fatal;

  /// The app cache dir, whose player temp files are cleared on close.
  String? _cacheRoot;
  VoidCallback? _releasePortrait;
  bool _phone = false;
  bool _pointer = false;

  bool _controls = true;
  bool _overBar = false;
  Timer? _hide;
  Timer? _saveVolume;
  double? _volumeToSave;
  double _loudVolume = 100;
  String? _lastSubtitle;

  final _focus = FocusNode(debugLabel: 'player');
  late final PlayerDisposals _disposals;
  late final PlayerSystemUi _systemUi;
  late final PlayerSettingsNotifier _settings;

  bool get _stopped => _gone || _closed;

  // -------------------------------------------------------------- lifecycle

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _disposals = ref.read(playerDisposalProvider);
    _systemUi = ref.read(playerSystemUiProvider);
    _settings = ref.read(playerSettingsProvider.notifier);
    // The Autoplay switch on the page changes the live session.
    ref.listenManual(playerSettingsProvider, (_, next) {
      final on = next.value?.autoplayNext;
      if (on != null) _session?.setAutoplayNext(on);
    });
    widget.handle.attach(this);
    if (widget.handle.requested != null) _startBoot();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pointer = isPointer(context);
    _phone = isPhone(context);
    _updateHold();
  }

  @override
  void didUpdateWidget(InlinePlayer old) {
    super.didUpdateWidget(old);
    if (!identical(old.handle, widget.handle)) {
      old.handle.detach(this);
      widget.handle.attach(this);
      _mirror();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Backgrounding, screen off or an app switch: persist the position. (The
    // Video widget pauses playback in the background and frees the wakelock.)
    if (state != AppLifecycleState.resumed) _flush();
  }

  void _flush() {
    final s = _session;
    if (s == null) return;
    unawaited(
      s.flush().catchError((Object e) => debugPrint('player flush: $e')),
    );
  }

  @override
  void dispose() {
    _gone = true;
    WidgetsBinding.instance.removeObserver(this);
    _hide?.cancel();
    _flushVolume();
    _focus.dispose();
    widget.handle.detach(this);
    // A page that is torn down without close(): the session still has to go,
    // and a session created next waits for it.
    _closing ??= _disposals.track(_teardown());
    _releaseHold();
    super.dispose();
  }

  /// Creates the session from what the handle asks for. Idempotent.
  void _startBoot() {
    if (_booting || _session != null || _stopped) return;
    _booting = true;
    unawaited(_boot());
  }

  Future<void> _boot() async {
    try {
      final settings = await ref.read(playerSettingsProvider.future);
      if (_stopped) return;
      // The app's own cache dir; the player's temp files in it are cleared on
      // close.
      final root = await ref.read(playerCacheDirProvider)();
      if (_stopped) return;
      // A replaced page's player may still be disposing. Waited for last,
      // right before the factory call: a teardown that starts while the
      // settings or the cache dir load is waited for too.
      do {
        await _disposals.idle;
      } while (_disposals.busy);
      if (_stopped) return;
      // Read after the last await: a request made while booting is not lost.
      final start = widget.handle.requested;
      if (start == null) return;
      _cacheRoot = root;
      final latest = ref.read(playerSettingsProvider).value ?? settings;
      final s = ref.read(playerSessionFactoryProvider)(
        settings: latest,
        playlist: start,
        cacheDir: root == null ? null : pickerCopiesDir(root),
        // The desktop volume is ours; on Android the system volume rules.
        initialVolume: _pointer ? latest.volume : null,
        onHwdecAutoOff: () => unawaited(_settings.markHwdecAutoOff()),
        onSubtitleStyle: (st) => unawaited(_settings.setSubtitleStyle(st)),
      );
      _session = s;
      s.state.addListener(_mirror);
      s.progressEpoch.addListener(_onProgress);
      _fatal = null;
      _mirror();
      if (_holdPause || widget.handle.takePendingPause()) {
        _holdPause = false;
        unawaited(s.pause());
      }
      _updateHold();
      if (mounted) setState(() {});
      _poke();
    } catch (e, st) {
      debugPrint('player create failed: $e\n$st');
      if (mounted && !_stopped) setState(() => _fatal = '$e');
    } finally {
      _booting = false;
    }
  }

  void _mirror() {
    if (_gone) return;
    widget.handle.state.value = _session?.state.value;
  }

  void _onProgress() {
    if (!_gone) widget.handle.progressSaved();
  }

  /// Portrait is held on phones while a session exists (the hold is counted:
  /// a replaced page is disposed after its successor has started).
  void _updateHold() {
    final want = _phone && _session != null && !_gone;
    if (want && _releasePortrait == null) {
      _releasePortrait = _systemUi.holdPortrait();
    } else if (!want) {
      _releaseHold();
    }
  }

  void _releaseHold() {
    final r = _releasePortrait;
    _releasePortrait = null;
    r?.call();
  }

  // ---------------------------------------------------------- PlayerControl

  @override
  Future<void> load(Playlist p) async {
    if (_stopped) return;
    _holdPause = false;
    final s = _session;
    if (s == null) {
      // Not created yet: the handle already holds p and creation reads it.
      _fatal = null;
      _startBoot();
      return;
    }
    if (!sameQueue(s.playlist, p)) {
      await _guard(s.load(p));
    } else if (p.index != s.playlist.index) {
      await _guard(s.playIndex(p.index));
    } else if (s.state.value.error != null) {
      await _guard(s.retry());
    } else {
      await _guard(s.play());
    }
    if (mounted) _poke();
  }

  @override
  Future<void> pause() async {
    final s = _session;
    if (s == null) {
      _holdPause = true;
      return;
    }
    await _guard(s.pause());
  }

  @override
  Future<void> close() => _closing ??= _disposals.track(_close());

  Future<void> _close() async {
    _closed = true;
    _hide?.cancel();
    _flushVolume();
    final s = _session;
    if (s != null) {
      try {
        await s.flush();
      } catch (e) {
        debugPrint('player flush: $e');
      }
      // The texture goes first: disposing a player under a live Video widget
      // crashes the renderer.
      if (mounted) {
        setState(() => _videoOn = false);
        await _frame();
      }
    }
    await _teardown();
  }

  /// Completes after the next frame (or after half a second: no frames are
  /// drawn while the app is in the background).
  Future<void> _frame() => WidgetsBinding.instance.endOfFrame.timeout(
    const Duration(milliseconds: 500),
    onTimeout: () {},
  );

  /// Disposes the session, clears the player's temp files, frees the portrait
  /// hold. Never throws.
  Future<void> _teardown() async {
    final s = _session;
    if (s != null) {
      s.state.removeListener(_mirror);
      s.progressEpoch.removeListener(_onProgress);
      try {
        await s.dispose();
      } catch (e) {
        debugPrint('player dispose: $e');
      }
      _session = null;
      _mirror();
    }
    final root = _cacheRoot;
    if (root != null) {
      try {
        clearPlayerTemp(root);
      } catch (_) {}
    }
    _updateHold();
  }

  Future<void> _guard(Future<void> f) =>
      f.catchError((Object e) => debugPrint('player: $e'));

  // ------------------------------------------------------------------- keys

  @override
  KeyEventResult onKey(KeyEvent e, {bool local = false}) {
    final hit = playerKeyFor(
      e,
      local: local,
      mods: PlayerKeyMods.of(HardwareKeyboard.instance),
      textField: textFieldFocused,
      canTheater: widget.onTheater != null,
    );
    if (hit == null) return KeyEventResult.ignored;
    // A held key never toggles twice, and does not reach the platform.
    if (e is KeyRepeatEvent && !hit.repeats) return KeyEventResult.handled;
    return _run(hit) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _run(PlayerKeyHit hit) {
    switch (hit.key) {
      case PlayerKey.fullscreen:
        _toggleFullscreen();
        return true;
      case PlayerKey.theater:
        _toggleTheater();
        return true;
      default:
    }
    final s = _session;
    if (s == null) return false;
    final p = s.player;
    final dur = p.state.duration;
    switch (hit.key) {
      case PlayerKey.playPause:
        _do(s.togglePlay());
      case PlayerKey.back10:
        _do(s.seekBy(const Duration(seconds: -10)));
      case PlayerKey.forward10:
        _do(s.seekBy(const Duration(seconds: 10)));
      case PlayerKey.back5:
        _do(s.seekBy(const Duration(seconds: -5)));
      case PlayerKey.forward5:
        _do(s.seekBy(const Duration(seconds: 5)));
      case PlayerKey.mute:
        _toggleMute();
      case PlayerKey.next:
        _do(s.next());
      case PlayerKey.previous:
        _do(s.prev());
      case PlayerKey.seekPercent:
        if (dur > Duration.zero) {
          _do(
            s.seek(
              Duration(
                milliseconds: (dur.inMilliseconds * hit.digit / 10).round(),
              ),
            ),
          );
        }
      case PlayerKey.speedDown:
        _do(p.setRate(stepSpeed(p.state.rate, -1)));
      case PlayerKey.speedUp:
        _do(p.setRate(stepSpeed(p.state.rate, 1)));
      case PlayerKey.subtitles:
        _toggleSubtitles(s);
      case PlayerKey.volumeUp:
        _volumeBy(5);
      case PlayerKey.volumeDown:
        _volumeBy(-5);
      case PlayerKey.toStart:
        _do(s.seek(Duration.zero));
      case PlayerKey.toEnd:
        if (dur > Duration.zero) _do(s.seek(dur));
      case PlayerKey.fullscreen || PlayerKey.theater:
    }
    _poke();
    return true;
  }

  void _do(Future<void> f) => unawaited(_guard(f));

  void _toggleFullscreen() {
    widget.onFullscreen(!widget.fullscreen);
    _poke();
  }

  void _toggleTheater() {
    widget.onTheater?.call(!widget.theater);
  }

  void _toggleSubtitles(PlaybackSession s) {
    final st = s.player.state;
    final subs = [
      for (final t in st.tracks.subtitle)
        if (t.id != 'auto' && t.id != 'no') t,
    ];
    final target = subtitleToggleTarget(
      subs: subs,
      selectedId: st.track.subtitle.id,
      lastId: _lastSubtitle,
    );
    if (target == null) return;
    if (target.id == 'no') {
      _lastSubtitle = activeSubtitleId(subs, st.track.subtitle.id);
    }
    _do(s.selectSubtitle(target));
  }

  // ----------------------------------------------------------------- volume

  void _volumeBy(double delta) {
    final s = _session;
    if (s == null) return;
    final v = (s.player.state.volume + delta).clamp(0.0, 100.0);
    _do(s.player.setVolume(v));
    _persistVolume(v);
  }

  void _toggleMute() {
    final s = _session;
    if (s == null) return;
    final p = s.player;
    final v = p.state.volume;
    if (v > 0) {
      _loudVolume = v;
      _do(p.setVolume(0));
    } else {
      _do(p.setVolume(_loudVolume > 0 ? _loudVolume : 100));
    }
  }

  /// Desktop only: remembers the level for the next session. Muting is not
  /// remembered.
  void _persistVolume(double v) {
    if (!_pointer) return;
    _volumeToSave = v;
    _saveVolume?.cancel();
    _saveVolume = Timer(const Duration(milliseconds: 500), _flushVolume);
  }

  void _flushVolume() {
    _saveVolume?.cancel();
    final v = _volumeToSave;
    _volumeToSave = null;
    if (v != null) unawaited(_settings.setVolume(v));
  }

  // --------------------------------------------------------------- controls

  /// Shows the controls and arms the timer that hides them again while the
  /// video plays (4 s on touch, 3 s with a mouse).
  void _poke() {
    if (!mounted) return;
    _hide?.cancel();
    if (!_controls) setState(() => _controls = true);
    _hide = Timer(Duration(seconds: _pointer ? 3 : 4), () {
      if (mounted && !_overBar && (_session?.player.state.playing ?? false)) {
        setState(() => _controls = false);
      }
    });
  }

  void _onVideoTap() => _controls ? setState(() => _controls = false) : _poke();

  void _onOverBar(bool over) {
    _overBar = over;
    if (!over) _poke();
  }

  Future<void> _openTracks(PlaybackSession s) async {
    _hide?.cancel();
    await showTrackSheet(context, s);
    _poke();
  }

  Future<void> _openExternal(PlaybackSession s, MediaFile file) async {
    final platform = ref.read(platformApiProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Nothing keeps playing under the other app.
    await _guard(s.pause());
    await openFileExternally(platform, messenger, file, widget.title);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final Widget body;
    if (s != null && _videoOn) {
      body = _surface(context, s);
    } else if (_fatal != null) {
      body = _fatalView(_fatal!);
    } else if (_closed) {
      body = const Center();
    } else {
      body = const Center(child: CircularProgressIndicator());
    }
    return Focus(
      focusNode: _focus,
      onKeyEvent: (node, e) => onKey(e, local: node.hasPrimaryFocus),
      child: ColoredBox(color: Colors.black, child: body),
    );
  }

  Widget _fatalView(String msg) => SafeArea(
    child: Column(
      children: [
        if (widget.onBack != null)
          Align(
            alignment: Alignment.centerLeft,
            child: BackButton(color: Colors.white, onPressed: widget.onBack),
          ),
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 36,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 8),
                      const Text("Couldn't start the player"),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Text(
                          msg,
                          textAlign: TextAlign.center,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// Video, input, controls, cards. Fills what the page gives it.
  Widget _surface(BuildContext context, PlaybackSession s) {
    final video = ref.watch(videoSurfaceBuilderProvider)(
      context,
      s,
      fullscreen: widget.fullscreen,
    );
    final overlays = ValueListenableBuilder<SessionState>(
      valueListenable: s.state,
      builder: (context, st, _) => Stack(
        fit: StackFit.expand,
        children: [
          BufferingIndicator(session: s),
          if (_controls) _controlsLayer(s, st),
          if (st.error != null)
            PlayerErrorView(
              session: s,
              state: st,
              // Nothing to pop here: the page decides what Close means.
              onClose: widget.onBack,
              onExternal: () => unawaited(_openExternal(s, st.file)),
            ),
          if (st.countdown != null && st.error == null)
            CountdownCard(session: s, state: st, title: widget.title),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        video,
        if (_pointer)
          PointerSurface(
            hideCursor: !_controls,
            onMove: _poke,
            onFocus: _focus.requestFocus,
            onClick: () {
              _do(s.togglePlay());
              _poke();
            },
            onDoubleClick: _toggleFullscreen,
            // A vertical wheel scrolls the page, except in fullscreen.
            onWheel: widget.fullscreen
                ? (dy) {
                    _volumeBy(dy < 0 ? 5 : -5);
                    _poke();
                  }
                : null,
            child: overlays,
          )
        else ...[
          PlayerGestureLayer(session: s, onTap: _onVideoTap, onActivity: _poke),
          overlays,
        ],
      ],
    );
  }

  Widget _controlsLayer(PlaybackSession s, SessionState st) => _pointer
      ? PointerControls(
          session: s,
          state: st,
          title: widget.title,
          fullscreen: widget.fullscreen,
          onFullscreen: _toggleFullscreen,
          onTracks: () => unawaited(_openTracks(s)),
          onPoke: _poke,
          onMute: _toggleMute,
          onVolumeEnd: _persistVolume,
          onOverBar: _onOverBar,
          onBack: widget.onBack,
          theater: widget.theater,
          onTheater: widget.onTheater == null ? null : _toggleTheater,
        )
      : TouchControls(
          session: s,
          state: st,
          title: widget.title,
          fullscreen: widget.fullscreen,
          onFullscreen: _toggleFullscreen,
          onTracks: () => unawaited(_openTracks(s)),
          onPoke: _poke,
          onBack: widget.onBack,
        );
}

/// Builds the slot's widget. Tests replace it with a fake that attaches a
/// `PlayerControl` to the handle without media_kit.
typedef InlinePlayerBuilder = Widget Function(
  PlayerHandle handle, {
  required bool fullscreen,
  required ValueChanged<bool> onFullscreen,
  bool theater,
  ValueChanged<bool>? onTheater,
  VoidCallback? onBack,
  MediaTitle? title,
});

final inlinePlayerBuilderProvider = Provider<InlinePlayerBuilder>(
  (ref) =>
      (
        handle, {
        required fullscreen,
        required onFullscreen,
        theater = false,
        onTheater,
        onBack,
        title,
      }) => InlinePlayer(
        handle: handle,
        fullscreen: fullscreen,
        onFullscreen: onFullscreen,
        theater: theater,
        onTheater: onTheater,
        onBack: onBack,
        title: title,
      ),
);
