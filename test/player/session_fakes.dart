/// A player session and a `Player` that never load libmpv, for the tests of
/// the in-page player (`inline_player_test`, `player_session_test`).
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/domain/subtitle_style.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/player/player_providers.dart';
import 'package:watchdog/features/player/player_session.dart';
import 'package:watchdog/features/player/system_ui.dart';
import 'package:watchdog/features/player/ui/player_seams.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/platform/platform_api.dart';

import '../ui/fakes.dart' show FakePlatform;
import 'player_fakes.dart';

/// A media_kit `Player` whose state and streams the test drives, and whose
/// calls it can read.
class FakePlayer implements Player {
  FakePlayer() {
    stream = PlayerStream(
      Stream.empty(),
      _playing.stream,
      _completed.stream,
      _position.stream,
      _duration.stream,
      _volume.stream,
      _rate.stream,
      Stream.empty(),
      _buffering.stream,
      Stream.empty(),
      _buffer.stream,
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      _track.stream,
      _tracks.stream,
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      Stream.empty(),
      _error.stream,
    );
  }

  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _volume = StreamController<double>.broadcast();
  final _rate = StreamController<double>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _buffer = StreamController<Duration>.broadcast();
  final _track = StreamController<Track>.broadcast();
  final _tracks = StreamController<Tracks>.broadcast();
  final _error = StreamController<String>.broadcast();

  PlayerState _state = const PlayerState();

  /// `open:<url>:<play>`, `play`, `pause`, `seek:<ms>`, `volume:<v>`,
  /// `rate:<r>`, `dispose`, in order.
  final calls = <String>[];

  /// Holds [open] until completed.
  Completer<void>? openGate;
  bool disposed = false;

  @override
  PlayerState get state => _state;

  @override
  late final PlayerStream stream;

  @override
  PlatformPlayer? get platform => null;

  void _set(PlayerState s) => _state = s;

  void emitPlaying(bool v) {
    _set(_state.copyWith(playing: v));
    _playing.add(v);
  }

  void emitPosition(Duration d) {
    _set(_state.copyWith(position: d));
    _position.add(d);
  }

  void emitDuration(Duration d) {
    _set(_state.copyWith(duration: d));
    _duration.add(d);
  }

  void emitCompleted() {
    _set(_state.copyWith(completed: true));
    _completed.add(true);
  }

  void emitError(String msg) => _error.add(msg);

  void emitTracks(Tracks t, {Track? selected}) {
    _set(_state.copyWith(tracks: t, track: selected));
    _tracks.add(t);
    if (selected != null) _track.add(selected);
  }

  /// Sets the current state without an event (what the UI reads at build).
  void setState(PlayerState s) => _set(s);

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    final m = playable as Media;
    calls.add('open:${m.uri}:$play');
    await openGate?.future;
    emitPlaying(play);
  }

  @override
  Future<void> play({bool synchronized = true}) async {
    calls.add('play');
    emitPlaying(true);
  }

  @override
  Future<void> pause({bool synchronized = true}) async {
    calls.add('pause');
    emitPlaying(false);
  }

  @override
  Future<void> playOrPause({bool synchronized = true}) async {
    calls.add('playOrPause');
    emitPlaying(!_state.playing);
  }

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async {
    calls.add('seek:${duration.inMilliseconds}');
    emitPosition(duration);
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {
    calls.add('volume:$volume');
    _set(_state.copyWith(volume: volume));
    _volume.add(volume);
  }

  @override
  Future<void> setRate(double rate, {bool synchronized = true}) async {
    calls.add('rate:$rate');
    _set(_state.copyWith(rate: rate));
    _rate.add(rate);
  }

  @override
  Future<void> setSubtitleTrack(
    SubtitleTrack track, {
    bool synchronized = true,
  }) async {
    calls.add('sub:${track.id}');
    final sel = Track(
      audio: _state.track.audio,
      video: _state.track.video,
      subtitle: track,
    );
    _set(_state.copyWith(track: sel));
    _track.add(sel);
  }

  @override
  Future<void> dispose({bool synchronized = true}) async {
    calls.add('dispose');
    disposed = true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Only built, never touched: the fake `Player` has no texture.
class FakeVideoController implements VideoController {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// What the in-page player reads from a session, recording what it is told.
class FakePlaybackSession implements PlaybackSession {
  FakePlaybackSession(Playlist playlist, {List<String>? log})
    : log = log ?? [],
      state = ValueNotifier(SessionState(playlist: playlist));

  /// A timeline shared with the video stand-in: `create`, `flush`, `pause`,
  /// `video:mounted`, `video:dropped`, `dispose`.
  final List<String> log;

  @override
  final ValueNotifier<SessionState> state;
  @override
  final subStyle = ValueNotifier(const SubtitleStyle());
  @override
  final progressEpoch = ValueNotifier(0);
  @override
  final FakePlayer player = FakePlayer();

  final loads = <Playlist>[];
  final playIndexes = <int>[];
  final autoplay = <bool>[];
  final subtitles = <String>[];
  var pauses = 0;
  var plays = 0;
  var toggles = 0;
  var retries = 0;
  var nexts = 0;
  var prevs = 0;
  var flushes = 0;
  var disposes = 0;
  var cancels = 0;
  final seeks = <Duration>[];

  /// Holds [pause] / [flush] / [dispose] until completed.
  Completer<void>? pauseGate, flushGate, disposeGate;

  /// Make [flush] / [dispose] fail.
  Object? flushError, disposeError;

  @override
  Playlist get playlist => state.value.playlist;

  @override
  VideoController get video => FakeVideoController();

  void _queue(Playlist? p) {
    if (p != null) state.value = state.value.copyWith(playlist: p);
  }

  @override
  Future<void> load(Playlist p) async {
    log.add('load');
    loads.add(p);
    _queue(p);
  }

  @override
  Future<void> playIndex(int i) async {
    log.add('playIndex:$i');
    playIndexes.add(i);
    _queue(playlist.jumpTo(i));
  }

  @override
  Future<void> next() async {
    nexts++;
    _queue(playlist.next());
  }

  @override
  Future<void> prev() async {
    prevs++;
    _queue(playlist.prev());
  }

  @override
  Future<void> retry() async => retries++;

  @override
  Future<void> seek(Duration to) async {
    seeks.add(to);
    await player.seek(to);
  }

  @override
  Future<void> seekBy(Duration delta) async {
    final dur = player.state.duration;
    var t = player.state.position + delta;
    if (t < Duration.zero) t = Duration.zero;
    if (dur > Duration.zero && t > dur) t = dur;
    await seek(t);
  }

  @override
  Future<void> pause() async {
    log.add('pause');
    pauses++;
    await pauseGate?.future;
  }

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> togglePlay() async {
    toggles++;
    await player.playOrPause();
  }

  @override
  Future<void> flush() async {
    log.add('flush');
    flushes++;
    await flushGate?.future;
    if (flushError != null) throw flushError!;
  }

  @override
  void setAutoplayNext(bool on) => autoplay.add(on);

  @override
  void cancelCountdown() {
    cancels++;
    state.value = state.value.copyWith(countdown: null, countdownLabel: null);
  }

  @override
  Future<void> advanceNow() async => nexts++;

  @override
  Future<void> selectAudio(AudioTrack t) async {}

  @override
  Future<void> selectSubtitle(SubtitleTrack t) async {
    subtitles.add(t.id);
    await player.setSubtitleTrack(t);
  }

  @override
  Future<void> selectVideo(VideoTrack t) async {}

  @override
  Future<void> loadExternalSubtitle(String urlOrPath) async {}

  @override
  Future<void> setSubtitleStyle(SubtitleStyle st) async => subStyle.value = st;

  @override
  Future<void> dispose() async {
    log.add('dispose');
    disposes++;
    await disposeGate?.future;
    log.add('dispose:done');
    if (disposeError != null) throw disposeError!;
  }
}

/// The video surface stand-in: logs when it enters and leaves the tree.
class StubVideo extends StatefulWidget {
  const StubVideo(this.log, {super.key});
  final List<String> log;

  @override
  State<StubVideo> createState() => _StubVideoState();
}

class _StubVideoState extends State<StubVideo> {
  @override
  void initState() {
    super.initState();
    widget.log.add('video:mounted');
  }

  @override
  void dispose() {
    widget.log.add('video:dropped');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox.expand(key: Key('stub-video'));
}

/// The factory and the video surface for `playerSessionFactoryProvider` and
/// `videoSurfaceBuilderProvider`, with the sessions they made.
class FakeSessions {
  final created = <FakePlaybackSession>[];

  /// `(settings, playlist, cacheDir, initialVolume)` of each creation.
  final requests =
      <({PlayerSettings settings, Playlist playlist, double? initialVolume})>[];
  final log = <String>[];

  /// Applied to each new session.
  void Function(FakePlaybackSession s)? onCreate;

  FakePlaybackSession get last => created.last;

  PlayerSessionFactory get factory =>
      ({
        required settings,
        required playlist,
        cacheDir,
        initialVolume,
        onHwdecAutoOff,
        onSubtitleStyle,
      }) {
        log.add('create');
        requests.add((
          settings: settings,
          playlist: playlist,
          initialVolume: initialVolume,
        ));
        final s = FakePlaybackSession(playlist, log: log);
        created.add(s);
        onCreate?.call(s);
        return s;
      };

  VideoSurfaceBuilder get surface =>
      (context, session, {required fullscreen}) => StubVideo(log);

  List<Override> overrides({
    FakePlayerSystemUi? ui,
    PlayerSettingsStore? store,
    PlayerDisposals? disposals,
    PlatformApi? platform,
    String? cacheDir,
  }) => [
    playerCacheDirProvider.overrideWithValue(() async => cacheDir),
    playerSessionFactoryProvider.overrideWithValue(factory),
    videoSurfaceBuilderProvider.overrideWithValue(surface),
    playerSystemUiProvider.overrideWithValue(ui ?? FakePlayerSystemUi()),
    playerSettingsStoreProvider.overrideWithValue(
      store ?? MemoryPlayerSettingsStore(),
    ),
    if (disposals != null) playerDisposalProvider.overrideWithValue(disposals),
    platformApiProvider.overrideWithValue(platform ?? FakePlatform()),
  ];
}

/// The slice of `Repository` a [PlayerSession] uses.
class FakeSessionRepo implements Repository {
  final progress = <(int, int, int)>[];
  final watch = <int, WatchState>{};

  @override
  Future<WatchState?> watchState(int fileId) async => watch[fileId];

  @override
  Future<void> setProgress(
    int fileId, {
    required int positionMs,
    required int durationMs,
  }) async => progress.add((fileId, positionMs, durationMs));

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A [PlayerSession] over a [FakePlayer].
({PlayerSession session, FakePlayer player, FakeSessionRepo repo}) fakeSession(
  Playlist playlist, {
  PlayerSettings settings = const PlayerSettings(),
  double? initialVolume,
  int countdownSeconds = 3,
  FakeSessionRepo? repo,
  FakePlayer? player,
}) {
  final p = player ?? FakePlayer();
  final r = repo ?? FakeSessionRepo();
  final s = PlayerSession(
    repo: r,
    settings: settings,
    playlist: playlist,
    countdownSeconds: countdownSeconds,
    initialVolume: initialVolume,
    createPlayer: (_) => p,
    createVideo: (_, _) => FakeVideoController(),
  );
  return (session: s, player: p, repo: r);
}
