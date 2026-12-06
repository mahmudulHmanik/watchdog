// The in-page player: lifecycle, portrait hold, controls, keys, pointer and
// touch input, error and countdown cards. A fake session and a stand-in video
// replace libmpv (see session_fakes.dart).
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Playlist;
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/player/player_providers.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/player/ui/player_controls.dart';
import 'package:watchdog/features/player/ui/player_gestures.dart';
import 'package:watchdog/features/player/ui/pointer_surface.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/series/domain/playlist_labels.dart';

import '../adaptive/harness.dart';
import '../ui/fakes.dart';
import 'player_fakes.dart';
import 'session_fakes.dart';

MediaFile _f(int id, [int title = 1]) => mkFile(id, title, 'S01E0$id.mkv');

Playlist _q([int index = 0, int title = 1]) =>
    Playlist([_f(1, title), _f(2, title), _f(3, title)], index: index);

final _title = mkTitle(1, 'The Show', kind: TitleKind.series);

KeyEvent _down(LogicalKeyboardKey k) => KeyDownEvent(
  physicalKey: PhysicalKeyboardKey.keyA,
  logicalKey: k,
  timeStamp: Duration.zero,
);

KeyEvent _repeat(LogicalKeyboardKey k) => KeyRepeatEvent(
  physicalKey: PhysicalKeyboardKey.keyA,
  logicalKey: k,
  timeStamp: Duration.zero,
);

/// One player and everything it talks to. Its handle is never disposed: the
/// framework tears the widget tree down after the test's own teardowns, and
/// the player detaches from its handle then.
class Rig {
  Rig({PlayerSettings settings = const PlayerSettings(), Playlist? initial})
    : store = MemoryPlayerSettingsStore(settings) {
    handle = PlayerHandle(initial: initial, onProgressSaved: () => saved++);
  }

  final sessions = FakeSessions();
  final ui = FakePlayerSystemUi();
  final platform = FakePlatform();
  final disposals = PlayerDisposals();
  final MemoryPlayerSettingsStore store;
  late final PlayerHandle handle;
  var saved = 0;
  final fullscreen = ValueNotifier(false);
  final fullscreenAsked = <bool>[];
  final theaterAsked = <bool>[];
  final theater = ValueNotifier(false);
  final backs = <int>[0];

  List<String> get log => sessions.log;
  FakePlaybackSession get session => sessions.last;
  FakePlayer get player => session.player;

  List<Override> get overrides => sessions.overrides(
    ui: ui,
    store: store,
    disposals: disposals,
    platform: platform,
  );

  /// What the title page builds: the player in a box of [slot].
  Widget app({
    Size slot = const Size(400, 225),
    bool offerTheater = false,
    bool back = false,
    bool expand = false,
    AppPalette palette = claudeDark,
    double? textScale,
  }) => host(
    Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: expand ? null : slot.width,
          height: expand ? null : slot.height,
          child: ValueListenableBuilder<bool>(
            valueListenable: fullscreen,
            builder: (_, fs, _) => ValueListenableBuilder<bool>(
              valueListenable: theater,
              builder: (_, th, _) => InlinePlayer(
                handle: handle,
                fullscreen: fs,
                onFullscreen: (v) {
                  fullscreenAsked.add(v);
                  fullscreen.value = v;
                },
                theater: th,
                onTheater: offerTheater
                    ? (v) {
                        theaterAsked.add(v);
                        theater.value = v;
                      }
                    : null,
                onBack: back ? () => backs[0]++ : null,
                title: _title,
              ),
            ),
          ),
        ),
      ),
    ),
    overrides: overrides,
    palette: palette,
  );
}

/// Lets the boot (a few awaits) and a frame or two run.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump();
  }
}

/// A rig with a queue requested and mounted, session created.
Future<Rig> started(
  WidgetTester t, {
  Playlist? queue,
  PlayerSettings settings = const PlayerSettings(),
  Size slot = const Size(400, 225),
  bool offerTheater = false,
  bool back = false,
}) async {
  final r = Rig(settings: settings, initial: queue ?? _q());
  await t.pumpWidget(r.app(slot: slot, offerTheater: offerTheater, back: back));
  await settle(t);
  return r;
}

Future<void> closeIt(WidgetTester t, Rig r) async {
  unawaited(r.handle.close());
  await settle(t);
}

void main() {
  group('lifecycle', () {
    testWidgets('no session exists before the first request', (t) async {
      usePhoneView(t);
      final r = Rig();
      await t.pumpWidget(r.app());
      await settle(t);
      expect(r.sessions.created, isEmpty);
      expect(r.handle.attached, isTrue);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      unawaited(r.handle.play(_q(1)));
      await settle(t);
      expect(r.sessions.created, hasLength(1));
      expect(r.sessions.requests.single.playlist.index, 1);
      expect(find.byKey(const Key('stub-video')), findsOneWidget);
    });

    testWidgets('a queue the handle starts with creates the session', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t, queue: _q(2));
      expect(r.sessions.requests.single.playlist.index, 2);
      expect(r.sessions.requests.single.settings.autoplayNext, isTrue);
    });

    testWidgets('a request made while it boots is the one that starts', (
      t,
    ) async {
      usePhoneView(t);
      final gate = Completer<void>();
      final r = Rig(initial: _q());
      unawaited(r.disposals.track(gate.future));
      await t.pumpWidget(r.app());
      await settle(t);
      expect(r.sessions.created, isEmpty, reason: 'still waiting to boot');

      final other = Playlist([_f(9, 2), _f(10, 2)], index: 1);
      unawaited(r.handle.play(other));
      gate.complete();
      await settle(t);
      expect(r.sessions.created, hasLength(1));
      expect(r.sessions.requests.single.playlist.current.id, 10);
      expect(r.session.loads, isEmpty, reason: 'created with it, not loaded');
    });

    testWidgets('it waits for a player that is still being disposed', (
      t,
    ) async {
      usePhoneView(t);
      final gate = Completer<void>();
      final r = Rig(initial: _q());
      unawaited(r.disposals.track(gate.future));
      await t.pumpWidget(r.app());
      await settle(t);
      expect(r.sessions.created, isEmpty);
      gate.complete();
      await settle(t);
      expect(r.sessions.created, hasLength(1));
    });

    testWidgets('a pause asked for before it mounts is honoured', (t) async {
      usePhoneView(t);
      final r = Rig(initial: _q());
      await r.handle.pause();
      await t.pumpWidget(r.app());
      await settle(t);
      expect(r.session.pauses, 1);
    });

    testWidgets('a pause asked for while it boots is honoured', (t) async {
      usePhoneView(t);
      final gate = Completer<void>();
      final r = Rig(initial: _q());
      unawaited(r.disposals.track(gate.future));
      await t.pumpWidget(r.app());
      unawaited(r.handle.pause());
      gate.complete();
      await settle(t);
      expect(r.session.pauses, 1);
    });

    testWidgets('a request after the pause ends it', (t) async {
      usePhoneView(t);
      final gate = Completer<void>();
      final r = Rig(initial: _q());
      unawaited(r.disposals.track(gate.future));
      await t.pumpWidget(r.app());
      unawaited(r.handle.pause());
      unawaited(r.handle.play(_q(1)));
      gate.complete();
      await settle(t);
      expect(r.session.pauses, 0);
      expect(r.sessions.requests.single.playlist.index, 1);
    });

    testWidgets('the same queue at another index is a jump', (t) async {
      usePhoneView(t);
      final r = await started(t);
      unawaited(r.handle.play(_q(2)));
      await settle(t);
      expect(r.session.playIndexes, [2]);
      expect(r.session.loads, isEmpty);
    });

    testWidgets('another queue replaces the playlist', (t) async {
      usePhoneView(t);
      final r = await started(t);
      final other = Playlist([_f(7, 2), _f(8, 2)]);
      unawaited(r.handle.play(other));
      await settle(t);
      expect(r.session.loads.single, same(other));
      expect(r.session.playIndexes, isEmpty);
      expect(r.sessions.created, hasLength(1), reason: 'one session, reused');
    });

    testWidgets('asking for what plays already continues it', (t) async {
      usePhoneView(t);
      final r = await started(t);
      unawaited(r.handle.play(_q()));
      await settle(t);
      expect(r.session.plays, 1);
      expect(r.session.loads, isEmpty);
      expect(r.session.playIndexes, isEmpty);

      r.session.state.value = r.session.state.value.copyWith(error: 'boom');
      unawaited(r.handle.play(_q()));
      await settle(t);
      expect(
        r.session.retries,
        1,
        reason: 'the page asks again after a failure',
      );
    });

    testWidgets('handle.state mirrors the session and clears with it', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      expect(r.handle.state.value, same(r.session.state.value));
      r.session.state.value = r.session.state.value.copyWith(
        countdown: 4,
        countdownLabel: 'Next episode',
      );
      expect(r.handle.state.value?.countdown, 4);
      await closeIt(t, r);
      expect(r.handle.state.value, isNull);
    });

    testWidgets('a saved progress reaches the handle', (t) async {
      usePhoneView(t);
      final r = await started(t);
      expect(r.saved, 0);
      r.session.progressEpoch.value++;
      expect(r.saved, 1);
      r.session.progressEpoch.value++;
      expect(r.saved, 2);
    });

    testWidgets('the Autoplay setting reaches the live session', (t) async {
      usePhoneView(t);
      final r = await started(t);
      final c = ProviderScope.containerOf(t.element(find.byType(InlinePlayer)));
      unawaited(c.read(playerSettingsProvider.notifier).setAutoplayNext(false));
      await settle(t);
      expect(r.session.autoplay, [false]);
      unawaited(c.read(playerSettingsProvider.notifier).setAutoplayNext(true));
      await settle(t);
      expect(r.session.autoplay, [false, true]);
    });

    testWidgets('a lifecycle change away from resumed flushes progress', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      expect(r.session.flushes, 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(t);
      expect(r.session.flushes, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await settle(t);
      expect(r.session.flushes, 2);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t);
      expect(r.session.flushes, 2, reason: 'coming back writes nothing');
    });

    testWidgets('a decoder or settings failure does not leave a spinner', (
      t,
    ) async {
      usePhoneView(t);
      final r = Rig(initial: _q());
      r.sessions.onCreate = (_) => throw StateError('no libmpv');
      // The factory throws inside the boot: the slot says so.
      await t.pumpWidget(r.app());
      await settle(t);
      expect(find.text("Couldn't start the player"), findsOneWidget);
      expect(find.textContaining('no libmpv'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('close', () {
    testWidgets('flushes, drops the video, then disposes, in that order', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      expect(find.byKey(const Key('stub-video')), findsOneWidget);
      r.log.clear();
      await closeIt(t, r);
      expect(r.log, ['flush', 'video:dropped', 'dispose', 'dispose:done']);
      expect(find.byKey(const Key('stub-video')), findsNothing);
      expect(r.session.disposes, 1);
    });

    testWidgets('the portrait hold is given back after the session is gone', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      expect(r.ui.holds, 1);
      final gate = Completer<void>();
      r.session.disposeGate = gate;
      unawaited(r.handle.close());
      await settle(t);
      expect(r.ui.holds, 1, reason: 'still disposing');
      gate.complete();
      await settle(t);
      expect(r.ui.holds, 0);
      expect(r.ui.calls, ['hold', 'release']);
    });

    testWidgets('the page hears about it once the session is down', (t) async {
      usePhoneView(t);
      final r = await started(t);
      await closeIt(t, r);
      expect(r.saved, 1);
    });

    testWidgets('twice is the same close; it never throws', (t) async {
      usePhoneView(t);
      final r = await started(t);
      r.session.flushError = StateError('disk full');
      r.session.disposeError = StateError('player gone');
      final a = r.handle.close();
      final b = r.handle.close();
      expect(identical(a, b), isTrue);
      await settle(t);
      expect(r.session.disposes, 1);
      expect(r.session.flushes, 1);
      expect(t.takeException(), isNull);
      expect(r.ui.holds, 0);
      unawaited(r.handle.close());
      await settle(t);
      expect(r.session.disposes, 1);
    });

    testWidgets('closing the control directly twice is idempotent too', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      final c = t.state(find.byType(InlinePlayer)) as PlayerControl;
      final a = c.close();
      final b = c.close();
      expect(identical(a, b), isTrue);
      await settle(t);
      expect(r.session.disposes, 1);
    });

    testWidgets('while still booting, nothing is ever created', (t) async {
      usePhoneView(t);
      final gate = Completer<void>();
      final r = Rig(initial: _q());
      unawaited(r.disposals.track(gate.future));
      await t.pumpWidget(r.app());
      unawaited(r.handle.close());
      gate.complete();
      await settle(t);
      expect(r.sessions.created, isEmpty);
      expect(r.ui.calls, isEmpty);
    });

    testWidgets('a new session waits for the one that is closing', (t) async {
      usePhoneView(t);
      final r = await started(t);
      final gate = Completer<void>();
      r.session.disposeGate = gate;
      unawaited(r.handle.close());
      await settle(t);
      expect(r.disposals.busy, isTrue);

      final second = Rig(initial: _q());
      // Same container: the disposal chain is shared by the app.
      second.sessions.created.clear();
      await t.pumpWidget(
        host(
          Scaffold(
            body: SizedBox(
              width: 400,
              height: 225,
              child: InlinePlayer(
                handle: second.handle,
                fullscreen: false,
                onFullscreen: (_) {},
              ),
            ),
          ),
          overrides: second.sessions.overrides(
            ui: second.ui,
            store: second.store,
            disposals: r.disposals,
          ),
        ),
      );
      await settle(t);
      expect(second.sessions.created, isEmpty, reason: 'old player is going');
      gate.complete();
      await settle(t);
      expect(second.sessions.created, hasLength(1));
    });

    testWidgets('a page that is torn down without close() disposes it', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      final session = r.session;
      final gate = Completer<void>();
      session.disposeGate = gate;
      await t.pumpWidget(host(const SizedBox(), overrides: r.overrides));
      await settle(t);
      expect(r.ui.holds, 0, reason: 'the lock is given back at once');
      expect(session.disposes, 1);
      expect(r.disposals.busy, isTrue, reason: 'the next player waits');
      gate.complete();
      await settle(t);
      expect(r.disposals.busy, isFalse);
      expect(r.handle.attached, isFalse);
    });

    testWidgets('the player temp files go with the session', (t) async {
      usePhoneView(t);
      final r = Rig(initial: _q());
      final dir = Directory.systemTemp.createTempSync('wd-player');
      addTearDown(() => dir.deleteSync(recursive: true));
      Directory('${dir.path}/player').createSync();
      File('${dir.path}/player/frame.tmp').writeAsStringSync('x');
      Directory('${dir.path}/file_picker/abc').createSync(recursive: true);
      File('${dir.path}/file_picker/abc/sub.srt').writeAsStringSync('x');
      File('${dir.path}/keep.txt').writeAsStringSync('x');
      await t.pumpWidget(
        host(
          Scaffold(
            body: SizedBox(
              width: 400,
              height: 225,
              child: InlinePlayer(
                handle: r.handle,
                fullscreen: false,
                onFullscreen: (_) {},
              ),
            ),
          ),
          overrides: r.sessions.overrides(
            ui: r.ui,
            store: r.store,
            cacheDir: dir.path,
          ),
        ),
      );
      await settle(t);
      expect(File('${dir.path}/player/frame.tmp').existsSync(), isTrue);
      await closeIt(t, r);
      expect(File('${dir.path}/player/frame.tmp').existsSync(), isFalse);
      expect(File('${dir.path}/file_picker/abc/sub.srt').existsSync(), isFalse);
      expect(File('${dir.path}/keep.txt').existsSync(), isTrue);
    });
  });

  group('portrait hold', () {
    testWidgets('a phone holds it while a session exists', (t) async {
      usePhoneView(t);
      final r = await started(t);
      expect(r.ui.holds, 1);
      expect(r.ui.calls, ['hold']);
      await closeIt(t, r);
      expect(r.ui.holds, 0);
    });

    testWidgets('a tablet does not', (t) async {
      useView(t, const Size(800, 1280));
      final r = await started(t);
      expect(r.sessions.created, hasLength(1));
      expect(r.ui.calls, isEmpty);
    });

    testWidgets('a pointer device does not', (t) async {
      useView(t, const Size(400, 800));
      final r = await started(t);
      expect(r.sessions.created, hasLength(1));
      expect(r.ui.calls, isEmpty);
    }, variant: pointer);

    testWidgets('only once there is a session', (t) async {
      usePhoneView(t);
      final r = Rig();
      await t.pumpWidget(r.app());
      await settle(t);
      expect(r.ui.calls, isEmpty, reason: 'preview rotates freely');
      unawaited(r.handle.play(_q()));
      await settle(t);
      expect(r.ui.holds, 1);
    });

    testWidgets('fullscreen is the page\'s: the player only asks', (t) async {
      usePhoneView(t);
      final r = await started(t);
      await t.tap(find.byTooltip('Fullscreen (F)'));
      await settle(t);
      expect(r.fullscreenAsked, [true]);
      expect(r.ui.calls, ['hold'], reason: 'no PlayerSystemUi.fullscreen');
      await t.tap(find.byTooltip('Exit fullscreen'));
      await settle(t);
      expect(r.fullscreenAsked, [true, false]);
      expect(r.ui.calls, ['hold']);
    });

    testWidgets('a page replacing another overlaps the holds and ends at 0', (
      t,
    ) async {
      usePhoneView(t);
      final ui = FakePlayerSystemUi();
      final a = Rig(initial: _q());
      final b = Rig(initial: _q(0, 2));
      final sessions = FakeSessions();
      final disposals = PlayerDisposals();
      final showB = ValueNotifier(false);
      Widget slot(PlayerHandle h) => Expanded(
        child: InlinePlayer(handle: h, fullscreen: false, onFullscreen: (_) {}),
      );
      await t.pumpWidget(
        host(
          Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showB,
              builder: (_, both, _) =>
                  Column(children: [slot(a.handle), if (both) slot(b.handle)]),
            ),
          ),
          overrides: sessions.overrides(ui: ui, disposals: disposals),
        ),
      );
      await settle(t);
      expect(ui.holds, 1);
      showB.value = true;
      await settle(t);
      expect(sessions.created, hasLength(2));
      expect(ui.holds, 2);
      expect(ui.mostHolds, 2);

      unawaited(a.handle.close());
      await settle(t);
      expect(ui.holds, 1);
      unawaited(b.handle.close());
      await settle(t);
      expect(ui.holds, 0);
      expect(ui.mostHolds, 2);
    });
  });

  group('one State survives the page moving it', () {
    testWidgets('a GlobalKey move keeps the session, the video and the State', (
      t,
    ) async {
      usePhoneView(t);
      final r = Rig(initial: _q());
      final key = GlobalKey();
      final wide = ValueNotifier(false);
      Widget player() => SizedBox(
        key: const ValueKey('box'),
        width: 300,
        height: 170,
        child: InlinePlayer(
          key: key,
          handle: r.handle,
          fullscreen: false,
          onFullscreen: (_) {},
        ),
      );
      await t.pumpWidget(
        host(
          Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: wide,
              builder: (_, w, _) => w
                  ? Row(children: [const Text('side'), player()])
                  : Column(children: [const Text('side'), player()]),
            ),
          ),
          overrides: r.overrides,
        ),
      );
      await settle(t);
      final state = t.state(find.byType(InlinePlayer));
      expect(r.sessions.created, hasLength(1));
      r.log.clear();
      wide.value = true;
      await settle(t);
      expect(t.state(find.byType(InlinePlayer)), same(state));
      expect(r.sessions.created, hasLength(1));
      expect(r.log, isEmpty, reason: 'no video re-mounted, nothing disposed');
      expect(r.ui.holds, 1);
    });
  });

  group('controls, touch', () {
    testWidgets('the top row has audio and subtitles, speed, fullscreen', (
      t,
    ) async {
      usePhoneView(t);
      await started(t);
      expect(find.byTooltip('Audio & subtitles'), findsOneWidget);
      expect(find.byTooltip('Speed'), findsOneWidget);
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byTooltip('Mute (M)'), findsNothing, reason: 'pointer only');
      expect(find.text('The Show'), findsOneWidget);
      expect(find.text('1/3  S01E01.mkv'), findsOneWidget);
    });

    testWidgets('a back arrow only when the page gives onBack', (t) async {
      usePhoneView(t);
      final r = await started(t, back: true);
      expect(find.byType(BackButton), findsOneWidget);
      await t.tap(find.byType(BackButton));
      expect(r.backs[0], 1);
    });

    testWidgets('a tap shows and hides the controls', (t) async {
      usePhoneView(t);
      await started(t);
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      await t.tapAt(const Offset(200, 110));
      await t.pump(const Duration(milliseconds: 350));
      expect(find.byTooltip('Fullscreen (F)'), findsNothing);
      await t.tapAt(const Offset(200, 110));
      await t.pump(const Duration(milliseconds: 350));
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
    });

    testWidgets('they hide by themselves after 4 s of playing', (t) async {
      usePhoneView(t);
      final r = await started(t);
      r.player.emitPlaying(true);
      await t.pump(const Duration(seconds: 3));
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(find.byTooltip('Fullscreen (F)'), findsNothing);
    });

    testWidgets('they stay while paused', (t) async {
      usePhoneView(t);
      await started(t);
      await t.pump(const Duration(seconds: 10));
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
    });

    testWidgets('the transport buttons drive the session', (t) async {
      usePhoneView(t);
      final r = await started(t);
      r.player.setState(
        const PlayerState(
          position: Duration(minutes: 5),
          duration: Duration(minutes: 40),
        ),
      );
      await t.tap(find.byTooltip('Forward 10 s'));
      expect(r.session.seeks.last, const Duration(minutes: 5, seconds: 10));
      await t.tap(find.byTooltip('Next'));
      expect(r.session.nexts, 1);
      await t.tap(find.byTooltip('Previous'));
      expect(r.session.prevs, 1);
      await t.tap(find.byTooltip('Play'));
      expect(r.session.toggles, 1);
    });

    testWidgets('the gesture layer is mounted, the pointer surface is not', (
      t,
    ) async {
      usePhoneView(t);
      await started(t);
      expect(find.byType(PlayerGestureLayer), findsOneWidget);
      expect(find.byType(PointerSurface), findsNothing);
    });

    testWidgets('double tap on the left third seeks back 10 s', (t) async {
      usePhoneView(t);
      final r = await started(t);
      r.player.setState(
        const PlayerState(
          position: Duration(minutes: 5),
          duration: Duration(minutes: 40),
        ),
      );
      await t.tapAt(const Offset(40, 110));
      await t.pump(const Duration(milliseconds: 50));
      await t.tapAt(const Offset(40, 110));
      await t.pump(const Duration(milliseconds: 400));
      expect(r.session.seeks.last, const Duration(minutes: 4, seconds: 50));
    });
  });

  group('controls, pointer', () {
    testWidgets('the bar has play, volume, time, speed, tracks, fullscreen', (
      t,
    ) async {
      useView(t, const Size(900, 600));
      await started(t, slot: const Size(900, 506));
      for (final tip in [
        'Play (K)',
        'Previous',
        'Next',
        'Mute (M)',
        'Audio & subtitles (C)',
        'Speed',
        'Fullscreen (F)',
      ]) {
        expect(find.byTooltip(tip), findsOneWidget, reason: tip);
      }
      expect(find.byType(Slider), findsNWidgets(2), reason: 'seek + volume');
      expect(find.text('00:00 / 00:00'), findsOneWidget);
      expect(find.byType(PlayerGestureLayer), findsNothing);
      expect(find.byType(PointerSurface), findsOneWidget);
      expect(find.byType(SeekBar), findsOneWidget);
    }, variant: pointer);

    testWidgets('theater only when the page offers it', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(
        t,
        slot: const Size(900, 506),
        offerTheater: true,
      );
      await t.tap(find.byTooltip('Theater mode (T)'));
      await settle(t);
      expect(r.theaterAsked, [true]);
      expect(find.byTooltip('Default view (T)'), findsOneWidget);
    }, variant: pointer);

    testWidgets('no theater button without onTheater', (t) async {
      useView(t, const Size(900, 600));
      await started(t, slot: const Size(900, 506));
      expect(find.byTooltip('Theater mode (T)'), findsNothing);
    }, variant: pointer);

    testWidgets('the cursor and the controls hide after 3 s of no movement', (
      t,
    ) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      r.player.emitPlaying(true);
      await t.pump(const Duration(seconds: 2));
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      expect(
        t.widget<PointerSurface>(find.byType(PointerSurface)).hideCursor,
        isFalse,
      );
      await t.pump(const Duration(seconds: 2));
      expect(find.byTooltip('Fullscreen (F)'), findsNothing);
      expect(
        t.widget<PointerSurface>(find.byType(PointerSurface)).hideCursor,
        isTrue,
      );

      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(100, 100));
      await mouse.moveTo(const Offset(120, 120));
      await t.pump();
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      expect(
        t.widget<PointerSurface>(find.byType(PointerSurface)).hideCursor,
        isFalse,
      );
      await mouse.removePointer();
    }, variant: pointer);

    testWidgets('they stay while the pointer rests on the bar', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      r.player.emitPlaying(true);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(100, 100));
      await t.pump();
      await mouse.moveTo(t.getCenter(find.byTooltip('Next')));
      await t.pump();
      await t.pump(const Duration(seconds: 6));
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      await mouse.moveTo(const Offset(300, 150));
      await t.pump(const Duration(seconds: 4));
      expect(find.byTooltip('Fullscreen (F)'), findsNothing);
      await mouse.removePointer();
    }, variant: pointer);

    testWidgets('a click toggles play and pause', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      await t.tapAt(const Offset(300, 150), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 400));
      expect(r.session.toggles, 1);
      expect(r.fullscreenAsked, isEmpty);
    }, variant: pointer);

    testWidgets('a double click toggles fullscreen, not play', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      await t.tapAt(const Offset(300, 150), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 50));
      await t.tapAt(const Offset(300, 150), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 400));
      expect(r.fullscreenAsked, [true]);
      expect(r.session.toggles, 0);
    }, variant: pointer);

    testWidgets('a right click does nothing special', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      await t.tapAt(
        const Offset(300, 150),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await t.pump(const Duration(milliseconds: 400));
      expect(r.session.toggles, 0);
      expect(r.fullscreenAsked, isEmpty);
    }, variant: pointer);

    testWidgets(
      'a click on the bar between the buttons is not a click on the video',
      (t) async {
        useView(t, const Size(900, 600));
        final r = await started(t, slot: const Size(900, 506));
        final bar = t.getCenter(find.byTooltip('Next'));
        await t.tapAt(bar + const Offset(0, -2), kind: PointerDeviceKind.mouse);
        await t.pump(const Duration(milliseconds: 400));
        // The bar's own button took it (Next); the video was not toggled.
        expect(r.session.toggles, 0);
      },
      variant: pointer,
    );

    testWidgets('touch drags and holds are not mounted', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      r.player.setState(const PlayerState(volume: 50));
      final g = await t.startGesture(const Offset(600, 300));
      await g.moveBy(const Offset(0, -80));
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(r.player.calls.where((c) => c.startsWith('volume:')), isEmpty);
      expect(r.session.seeks, isEmpty);
    }, variant: pointer);
  });

  group('wheel', () {
    Widget scrollable(Rig r, {required Size slot}) => host(
      Scaffold(
        body: SingleChildScrollView(
          key: const Key('page-scroll'),
          child: Column(
            children: [
              SizedBox(
                width: slot.width,
                height: slot.height,
                child: ValueListenableBuilder<bool>(
                  valueListenable: r.fullscreen,
                  builder: (_, fs, _) => InlinePlayer(
                    handle: r.handle,
                    fullscreen: fs,
                    onFullscreen: (v) => r.fullscreen.value = v,
                  ),
                ),
              ),
              const SizedBox(height: 2000, width: 100),
            ],
          ),
        ),
      ),
      overrides: r.overrides,
    );

    Future<void> wheel(WidgetTester t, double dy) async {
      final p = TestPointer(1, PointerDeviceKind.mouse);
      await t.sendEventToBinding(p.hover(const Offset(300, 150)));
      await t.sendEventToBinding(p.scroll(Offset(0, dy)));
      await t.pump();
    }

    testWidgets('outside fullscreen the page scrolls and the volume stays', (
      t,
    ) async {
      useView(t, const Size(900, 600));
      final r = Rig(initial: _q());
      await t.pumpWidget(scrollable(r, slot: const Size(900, 506)));
      await settle(t);
      r.player.setState(const PlayerState(volume: 50));
      await wheel(t, 120);
      final scroll = t.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const Key('page-scroll')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scroll.position.pixels, greaterThan(0));
      expect(r.player.calls.where((c) => c.startsWith('volume:')), isEmpty);
    }, variant: pointer);

    testWidgets('in fullscreen the wheel is the volume, the page stays', (
      t,
    ) async {
      useView(t, const Size(900, 600));
      final r = Rig(initial: _q());
      r.fullscreen.value = true;
      await t.pumpWidget(scrollable(r, slot: const Size(900, 506)));
      await settle(t);
      r.player.setState(const PlayerState(volume: 50));
      await wheel(t, -120);
      expect(r.player.state.volume, 55);
      await wheel(t, 120);
      await wheel(t, 120);
      expect(r.player.state.volume, 45);
      final scroll = t.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const Key('page-scroll')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scroll.position.pixels, 0);
    }, variant: pointer);

    testWidgets('the volume is held between 0 and 100', (t) async {
      useView(t, const Size(900, 600));
      final r = Rig(initial: _q());
      r.fullscreen.value = true;
      await t.pumpWidget(scrollable(r, slot: const Size(900, 506)));
      await settle(t);
      r.player.setState(const PlayerState(volume: 98));
      await wheel(t, -120);
      await wheel(t, -120);
      expect(r.player.state.volume, 100);
    }, variant: pointer);
  });

  group('volume', () {
    testWidgets('the desktop session starts at the saved volume', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(
        t,
        settings: const PlayerSettings(volume: 40),
        slot: const Size(900, 506),
      );
      expect(r.sessions.requests.single.initialVolume, 40);
    }, variant: pointer);

    testWidgets('nothing saved: the player is left alone', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      expect(r.sessions.requests.single.initialVolume, isNull);
    }, variant: pointer);

    testWidgets('on Android the system volume is in charge', (t) async {
      usePhoneView(t);
      final r = await started(t, settings: const PlayerSettings(volume: 40));
      expect(r.sessions.requests.single.initialVolume, isNull);
    });

    testWidgets('Up and Down change it by 5 and the level is saved', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(
        t,
        settings: const PlayerSettings(volume: 40),
        slot: const Size(900, 506),
      );
      r.player.setState(const PlayerState(volume: 40));
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.arrowUp), local: true),
        KeyEventResult.handled,
      );
      expect(r.player.state.volume, 45);
      r.handle.onKey(_repeat(LogicalKeyboardKey.arrowUp), local: true);
      r.handle.onKey(_down(LogicalKeyboardKey.arrowDown), local: true);
      expect(r.player.state.volume, 45, reason: '+5 +5 -5');
      expect(r.store.value.volume, 40, reason: 'not yet: saved after a pause');
      await t.pump(const Duration(milliseconds: 600));
      expect(r.store.value.volume, 45);
    }, variant: pointer);

    testWidgets('M mutes and brings the old level back; mute is not saved', (
      t,
    ) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      r.player.setState(const PlayerState(volume: 70));
      r.handle.onKey(_down(LogicalKeyboardKey.keyM));
      expect(r.player.state.volume, 0);
      await t.pump(const Duration(seconds: 1));
      expect(r.store.value.volume, isNull);
      r.handle.onKey(_down(LogicalKeyboardKey.keyM));
      expect(r.player.state.volume, 70);
    }, variant: pointer);

    testWidgets('Android: the keys move the player volume, nothing is saved', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      r.player.setState(const PlayerState(volume: 40));
      r.handle.onKey(_down(LogicalKeyboardKey.arrowUp), local: true);
      expect(r.player.state.volume, 45);
      await t.pump(const Duration(seconds: 1));
      expect(r.store.value.volume, isNull);
    });
  });

  group('keys through the handle', () {
    testWidgets('the page-wide keys work without local', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(
        t,
        slot: const Size(900, 506),
        offerTheater: true,
      );
      r.player.setState(
        const PlayerState(
          position: Duration(minutes: 5),
          duration: Duration(minutes: 100),
          rate: 1.0,
        ),
      );
      KeyEventResult key(LogicalKeyboardKey k) => r.handle.onKey(_down(k));
      expect(key(LogicalKeyboardKey.keyK), KeyEventResult.handled);
      expect(r.session.toggles, 1);
      key(LogicalKeyboardKey.keyL);
      expect(r.session.seeks.last, const Duration(minutes: 5, seconds: 10));
      key(LogicalKeyboardKey.keyJ);
      expect(r.session.seeks.last, const Duration(minutes: 5));
      key(LogicalKeyboardKey.digit5);
      expect(r.session.seeks.last, const Duration(minutes: 50));
      key(LogicalKeyboardKey.greater);
      expect(r.player.state.rate, 1.25);
      key(LogicalKeyboardKey.less);
      key(LogicalKeyboardKey.less);
      expect(r.player.state.rate, 0.75);
      key(LogicalKeyboardKey.keyF);
      expect(r.fullscreenAsked, [true]);
      key(LogicalKeyboardKey.keyT);
      expect(r.theaterAsked, [true]);
    }, variant: pointer);

    testWidgets('Shift+N and Shift+P are next and previous', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyN)),
        KeyEventResult.handled,
      );
      expect(r.session.nexts, 1);
      r.handle.onKey(_down(LogicalKeyboardKey.keyP));
      expect(r.session.prevs, 1);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyN)),
        KeyEventResult.ignored,
      );
      expect(r.session.nexts, 1);
    }, variant: pointer);

    testWidgets('Space, arrows, Home and End need local', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      r.player.setState(
        const PlayerState(
          position: Duration(minutes: 5),
          duration: Duration(minutes: 100),
        ),
      );
      for (final k in [
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
      ]) {
        expect(r.handle.onKey(_down(k)), KeyEventResult.ignored, reason: '$k');
      }
      expect(r.session.toggles, 0);
      expect(r.session.seeks, isEmpty);

      r.handle.onKey(_down(LogicalKeyboardKey.space), local: true);
      expect(r.session.toggles, 1);
      r.handle.onKey(_down(LogicalKeyboardKey.arrowRight), local: true);
      expect(r.session.seeks.last, const Duration(minutes: 5, seconds: 5));
      r.handle.onKey(_down(LogicalKeyboardKey.arrowLeft), local: true);
      expect(r.session.seeks.last, const Duration(minutes: 5));
      r.handle.onKey(_down(LogicalKeyboardKey.end), local: true);
      expect(r.session.seeks.last, const Duration(minutes: 100));
      r.handle.onKey(_down(LogicalKeyboardKey.home), local: true);
      expect(r.session.seeks.last, Duration.zero);
    }, variant: pointer);

    testWidgets('a held toggle does not toggle again; a held seek repeats', (
      t,
    ) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      r.player.setState(
        const PlayerState(
          position: Duration(minutes: 5),
          duration: Duration(minutes: 100),
        ),
      );
      r.handle.onKey(_down(LogicalKeyboardKey.keyK));
      expect(
        r.handle.onKey(_repeat(LogicalKeyboardKey.keyK)),
        KeyEventResult.handled,
        reason: 'swallowed, so the platform does not act on it',
      );
      r.handle.onKey(_repeat(LogicalKeyboardKey.space), local: true);
      r.handle.onKey(_repeat(LogicalKeyboardKey.keyM));
      r.handle.onKey(_repeat(LogicalKeyboardKey.keyF));
      expect(r.session.toggles, 1);
      expect(r.fullscreenAsked, isEmpty);
      expect(r.player.calls.where((c) => c.startsWith('volume:')), isEmpty);

      r.handle.onKey(_repeat(LogicalKeyboardKey.arrowRight), local: true);
      r.handle.onKey(_repeat(LogicalKeyboardKey.arrowRight), local: true);
      expect(r.session.seeks, hasLength(2));
    }, variant: pointer);

    testWidgets('C switches the subtitles off and back on', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      final eng = SubtitleTrack('1', 'English', 'eng');
      final hin = SubtitleTrack('2', 'Hindi', 'hin');
      r.player.setState(
        PlayerState(
          tracks: Tracks(subtitle: [SubtitleTrack.no(), eng, hin]),
          track: Track(subtitle: hin),
        ),
      );
      r.handle.onKey(_down(LogicalKeyboardKey.keyC));
      expect(r.session.subtitles, ['no']);
      r.handle.onKey(_down(LogicalKeyboardKey.keyC));
      expect(r.session.subtitles, ['no', '2'], reason: 'the one that was on');
    }, variant: pointer);

    testWidgets('keys are ignored while a text field has the focus', (t) async {
      useView(t, const Size(900, 600));
      final r = Rig(initial: _q());
      await t.pumpWidget(
        host(
          Scaffold(
            body: Column(
              children: [
                const TextField(key: Key('field')),
                SizedBox(
                  height: 300,
                  child: InlinePlayer(
                    handle: r.handle,
                    fullscreen: false,
                    onFullscreen: (_) {},
                  ),
                ),
              ],
            ),
          ),
          overrides: r.overrides,
        ),
      );
      await settle(t);
      await t.tap(find.byKey(const Key('field')));
      await t.pump();
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyK), local: true),
        KeyEventResult.ignored,
      );
      expect(r.session.toggles, 0);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyK), local: true),
        KeyEventResult.handled,
      );
      expect(r.session.toggles, 1);
    }, variant: pointer);

    testWidgets('theater: T is free when the page has none', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyT)),
        KeyEventResult.ignored,
      );
    }, variant: pointer);

    testWidgets('before the session exists only fullscreen answers', (t) async {
      useView(t, const Size(900, 600));
      final r = Rig();
      await t.pumpWidget(r.app(slot: const Size(900, 506)));
      await settle(t);
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyK)),
        KeyEventResult.ignored,
      );
      expect(
        r.handle.onKey(_down(LogicalKeyboardKey.keyF)),
        KeyEventResult.handled,
      );
      expect(r.fullscreenAsked, [true]);
    }, variant: pointer);
  });

  group('keys through the focus tree', () {
    testWidgets('a clicked video takes the local keys itself', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      await t.tapAt(const Offset(300, 150), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 400));
      expect(r.session.toggles, 1);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      expect(r.session.toggles, 2);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      r.player.setState(const PlayerState(volume: 50));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(r.player.state.volume, 55);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      expect(r.session.toggles, 3);
    }, variant: pointer);

    testWidgets('an unfocused video hears nothing', (t) async {
      useView(t, const Size(900, 600));
      final r = await started(t, slot: const Size(900, 506));
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      expect(r.session.toggles, 0);
    }, variant: pointer);
  });

  group('error and countdown', () {
    testWidgets('no Close button when the page gives no onBack', (t) async {
      usePhoneView(t);
      final r = await started(t);
      r.session.state.value = r.session.state.value.copyWith(
        error: "Can't open this file.",
      );
      await t.pump();
      expect(find.text("Can't open this file."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Close'), findsNothing);
      await t.tap(find.text('Retry'));
      expect(r.session.retries, 1);
    });

    testWidgets('Close calls onBack', (t) async {
      usePhoneView(t);
      final r = await started(t, back: true);
      r.session.state.value = r.session.state.value.copyWith(
        error: "Can't open this file.",
      );
      await t.pump();
      await t.tap(find.text('Close'));
      expect(r.backs[0], 1);
    });

    testWidgets('external pauses the session first, then hands the file over', (
      t,
    ) async {
      usePhoneView(t);
      final r = await started(t);
      final gate = Completer<void>();
      r.session.pauseGate = gate;
      r.session.state.value = r.session.state.value.copyWith(
        error: "This phone can't decode this video format.\nraw",
        decoderFailure: true,
      );
      await t.pump();
      await t.tap(find.byKey(const Key('error-external')));
      await settle(t);
      expect(r.session.pauses, 1);
      expect(r.platform.opened, isEmpty, reason: 'still pausing');
      gate.complete();
      await settle(t);
      expect(r.platform.opened, hasLength(1));
      expect(r.platform.opened.single.single.url, _f(1).url);
      expect(r.platform.opened.single.single.title, 'The Show - S01E01.mkv');
    });

    testWidgets('the countdown card plays now or cancels', (t) async {
      usePhoneView(t);
      final r = await started(t);
      r.session.state.value = r.session.state.value.copyWith(
        countdown: 4,
        countdownLabel: 'Next episode',
      );
      await t.pump();
      expect(find.text('Next episode in 4s'), findsOneWidget);
      expect(
        find.text(PlaylistLabels(_q(), 'The Show').line(_f(2))),
        findsOneWidget,
      );
      await t.tap(find.text('Play now'));
      expect(r.session.nexts, 1);
      await t.tap(find.text('Cancel'));
      expect(r.session.cancels, 1);
      await t.pump();
      expect(find.text('Next episode in 4s'), findsNothing);
    });
  });

  group('size matrix', () {
    const touchSlots = [Size(360, 640), Size(915, 412), Size(800, 1280)];
    const pointerSlots = [Size(360, 480), Size(800, 400), Size(1920, 1080)];

    Future<void> smoke(
      WidgetTester t,
      Size size,
      AppPalette palette, {
      required bool expand,
      double textScale = 1,
    }) async {
      useView(t, size, textScale: textScale);
      final r = Rig(initial: _q(1));
      r.sessions.onCreate = (s) {
        s.player.setState(
          const PlayerState(
            position: Duration(minutes: 12, seconds: 4),
            duration: Duration(minutes: 45, seconds: 10),
            volume: 80,
          ),
        );
      };
      await t.pumpWidget(
        r.app(
          slot: expand ? size : Size(size.width, size.width * 9 / 16),
          expand: expand,
          palette: palette,
          offerTheater: true,
          back: true,
        ),
      );
      await settle(t);
      expect(r.sessions.created, hasLength(1));
      expect(t.takeException(), isNull);
      // The cards that sit on top.
      r.session.state.value = r.session.state.value.copyWith(
        countdown: 3,
        countdownLabel: 'Next episode',
      );
      await t.pump();
      expect(t.takeException(), isNull);
      r.session.state.value = r.session.state.value.copyWith(
        error: "Can't open this file. The server may be unreachable.",
        countdown: null,
        decoderFailure: true,
      );
      await t.pump();
      expect(t.takeException(), isNull);
      r.fullscreen.value = true;
      await t.pump();
      expect(t.takeException(), isNull);
    }

    for (final palette in allPalettes) {
      for (final size in touchSlots) {
        testWidgets('touch ${size.width.toInt()}x${size.height.toInt()} '
            'window, ${palette.id}', (t) async {
          await smoke(t, size, palette, expand: true);
        });
        testWidgets('touch 16:9 slot in ${size.width.toInt()}'
            ' wide window, ${palette.id}', (t) async {
          await smoke(t, size, palette, expand: false);
        });
      }
      for (final size in pointerSlots) {
        testWidgets('pointer ${size.width.toInt()}x${size.height.toInt()} '
            'window, ${palette.id}', (t) async {
          await smoke(t, size, palette, expand: true);
        }, variant: pointer);
        testWidgets('pointer 16:9 slot in ${size.width.toInt()}'
            ' wide window, ${palette.id}', (t) async {
          await smoke(t, size, palette, expand: false);
        }, variant: pointer);
      }
    }

    testWidgets('large text on a phone and on a narrow window', (t) async {
      await smoke(
        t,
        const Size(360, 640),
        claudeLight,
        expand: false,
        textScale: 2.0,
      );
    });
    testWidgets('large text on a narrow desktop window', (t) async {
      await smoke(
        t,
        const Size(360, 480),
        claudeDark,
        expand: false,
        textScale: 2.0,
      );
    }, variant: pointer);

    testWidgets('a very short slot keeps the top row and the seek bar', (
      t,
    ) async {
      useView(t, const Size(400, 800));
      final r = Rig(initial: _q());
      await t.pumpWidget(r.app(slot: const Size(400, 140)));
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      expect(find.byTooltip('Previous'), findsNothing);
    });

    testWidgets('a narrow pointer bar drops what does not fit', (t) async {
      useView(t, const Size(360, 480));
      final r = Rig(initial: _q());
      await t.pumpWidget(r.app(slot: const Size(260, 146), offerTheater: true));
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.byTooltip('Play (K)'), findsOneWidget);
      expect(find.byTooltip('Fullscreen (F)'), findsOneWidget);
      expect(find.byTooltip('Audio & subtitles (C)'), findsOneWidget);
    }, variant: pointer);
  });
}
