/// Stand-ins for the in-page player, so title page tests never load media_kit.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/system_ui.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

/// Records what the player asks of the window.
class FakePlayerSystemUi implements PlayerSystemUi {
  /// `fullscreen:true`, `fullscreen:false`, `hold`, `release`, in order.
  final calls = <String>[];

  /// Portrait holds that are not given back yet.
  int holds = 0;

  /// The most holds there were at once.
  int mostHolds = 0;

  bool inFullscreen = false;

  @override
  Future<void> fullscreen(bool on) async {
    calls.add('fullscreen:$on');
    inFullscreen = on;
  }

  @override
  VoidCallback holdPortrait() {
    calls.add('hold');
    holds++;
    if (holds > mostHolds) mostHolds = holds;
    var given = false;
    return () {
      if (given) return;
      given = true;
      calls.add('release');
      holds--;
    };
  }
}

/// A mounted player that records what it is told.
class FakePlayerControl implements PlayerControl {
  /// What was started: the queue the handle had at mount, then each `load`.
  final loads = <Playlist>[];
  var pauses = 0;
  var closes = 0;
  final keys = <KeyEvent>[];

  /// The `local` flag of each key in [keys].
  final localKeys = <bool>[];

  /// Holds [close] until completed, to show who waits for it.
  Completer<void>? closeGate;

  /// What [onKey] answers.
  KeyEventResult keyResult = KeyEventResult.ignored;

  @override
  Future<void> load(Playlist p) async => loads.add(p);

  @override
  Future<void> pause() async => pauses++;

  @override
  Future<void> close() async {
    closes++;
    await closeGate?.future;
  }

  @override
  KeyEventResult onKey(KeyEvent e, {bool local = false}) {
    keys.add(e);
    localKeys.add(local);
    return keyResult;
  }
}

/// Replaces `inlinePlayerBuilderProvider`: `overrideWithValue(fake.builder)`.
/// Counts how many player widgets were mounted and unmounted, so a test can
/// tell a page that keeps its player from one that rebuilds it.
class FakeInlinePlayers {
  /// Widgets mounted so far, and unmounted so far.
  var created = 0;
  var disposed = 0;

  /// The mounted one's control, null when none is.
  FakePlayerControl? control;

  /// Every control there has been, oldest first.
  final controls = <FakePlayerControl>[];

  /// The last `fullscreen` / `theater` the page passed.
  bool fullscreen = false;
  bool theater = false;
  ValueChanged<bool>? onFullscreen;
  ValueChanged<bool>? onTheater;
  VoidCallback? onBack;

  /// Given to each new control: its [FakePlayerControl.closeGate].
  Completer<void>? closeGate;

  int get mounted => created - disposed;

  InlinePlayerBuilder get builder =>
      (
        handle, {
        required fullscreen,
        required onFullscreen,
        theater = false,
        onTheater,
        onBack,
        title,
      }) {
        this.fullscreen = fullscreen;
        this.theater = theater;
        this.onFullscreen = onFullscreen;
        this.onTheater = onTheater;
        this.onBack = onBack;
        return _Fake(this, handle, title);
      };
}

class _Fake extends StatefulWidget {
  const _Fake(this.owner, this.handle, this.title);
  final FakeInlinePlayers owner;
  final PlayerHandle handle;
  final MediaTitle? title;

  @override
  State<_Fake> createState() => _FakeState();
}

class _FakeState extends State<_Fake> {
  late final FakePlayerControl _control;

  @override
  void initState() {
    super.initState();
    final owner = widget.owner;
    _control = FakePlayerControl()..closeGate = owner.closeGate;
    owner.created++;
    owner.control = _control;
    owner.controls.add(_control);
    final start = widget.handle.requested;
    if (start != null) _control.loads.add(start);
    if (widget.handle.takePendingPause()) _control.pauses++;
    widget.handle.attach(_control);
  }

  @override
  void dispose() {
    widget.handle.detach(_control);
    final owner = widget.owner;
    owner.disposed++;
    if (identical(owner.control, _control)) owner.control = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const Key('fake-player'),
    color: Colors.black,
    child: Center(
      child: Text(
        widget.handle.requested?.current.name ?? 'preview',
        style: const TextStyle(color: Colors.white),
      ),
    ),
  );
}
