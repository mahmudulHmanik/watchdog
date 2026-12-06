/// The controls drawn over the video: the touch overlay (as the full-screen
/// player always had it) and the pointer bar (YouTube style), plus the seek bar
/// both share.
library;

import 'package:material_ui/material_ui.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/domain/player_speeds.dart';
import 'package:watchdog/features/player/player_session.dart';

const _white = TextStyle(color: Colors.white);

/// `1:05:09` / `05:09` with the minutes always two digits (the seek bar's
/// clock; the gesture HUD uses `formatClock`).
String formatSeekTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  return '${h > 0 ? '$h:' : ''}${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

/// Seek slider with a buffered-range bar behind it. [showTimes] draws the
/// current and total time at its ends (the pointer bar shows them elsewhere).
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.session,
    this.onInteract,
    this.showTimes = true,
  });
  final PlaybackSession session;
  final VoidCallback? onInteract;
  final bool showTimes;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final p = widget.session.player;
    return StreamBuilder<Duration>(
      stream: p.stream.duration,
      initialData: p.state.duration,
      builder: (_, d) => StreamBuilder<Duration>(
        stream: p.stream.position,
        initialData: p.state.position,
        builder: (_, pos) => StreamBuilder<Duration>(
          stream: p.stream.buffer,
          initialData: p.state.buffer,
          builder: (_, buf) {
            final dur = d.data ?? Duration.zero;
            final total = dur.inMilliseconds.toDouble();
            final cur =
                (_drag ?? (pos.data ?? Duration.zero).inMilliseconds.toDouble())
                    .clamp(0.0, total > 0 ? total : 1.0);
            final b = total > 0
                ? ((buf.data ?? Duration.zero).inMilliseconds / total).clamp(
                    0.0,
                    1.0,
                  )
                : 0.0;
            const white = TextStyle(color: Colors.white, fontSize: 12);
            return Row(
              children: [
                if (widget.showTimes)
                  Text(
                    formatSeekTime(Duration(milliseconds: cur.toInt())),
                    style: white,
                  ),
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: LinearProgressIndicator(
                          value: b,
                          minHeight: 3,
                          color: Colors.white38,
                          backgroundColor: Colors.white12,
                        ),
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context)
                            .copyWith(inactiveTrackColor: Colors.transparent),
                        child: Slider(
                          value: cur,
                          max: total > 0 ? total : 1.0,
                          onChanged: total > 0
                              ? (v) {
                                  setState(() => _drag = v);
                                  widget.onInteract?.call();
                                }
                              : null,
                          onChangeEnd: (v) async {
                            await widget.session.seek(
                              Duration(milliseconds: v.toInt()),
                            );
                            if (mounted) setState(() => _drag = null);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.showTimes) Text(formatSeekTime(dur), style: white),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// `12:04 / 45:10`.
class PlayerTimeLabel extends StatelessWidget {
  const PlayerTimeLabel({super.key, required this.session});
  final PlaybackSession session;

  @override
  Widget build(BuildContext context) {
    final p = session.player;
    return StreamBuilder<Duration>(
      stream: p.stream.duration,
      initialData: p.state.duration,
      builder: (_, d) => StreamBuilder<Duration>(
        stream: p.stream.position,
        initialData: p.state.position,
        builder: (_, pos) => Text(
          '${formatSeekTime(pos.data ?? Duration.zero)} / '
          '${formatSeekTime(d.data ?? Duration.zero)}',
          style: const TextStyle(color: Colors.white, fontSize: 13),
          maxLines: 1,
        ),
      ),
    );
  }
}

/// Dark bands at the top and bottom so white controls read on any frame. Never
/// absorbs a tap: gestures keep working under the controls.
class ControlsShade extends StatelessWidget {
  const ControlsShade({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC000000), Color(0x00000000), Color(0xCC000000)],
          stops: [0, 0.5, 1],
        ),
      ),
    ),
  );
}

/// Title and file line (with the queue position) for the top row.
class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.title, required this.state});
  final MediaTitle? title;
  final SessionState state;

  @override
  Widget build(BuildContext context) {
    final pl = state.playlist;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Text(
            title!.name,
            style: _white,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        Text(
          '${pl.length > 1 ? '${pl.index + 1}/${pl.length}  ' : ''}${state.file.name}',
          style: _white.copyWith(fontSize: 12, color: Colors.white70),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

/// The speed menu button (both layouts). Opens on the root navigator, above
/// the shell, like the track sheets.
class SpeedMenu extends StatelessWidget {
  const SpeedMenu({super.key, required this.session, required this.onPoke});
  final PlaybackSession session;
  final VoidCallback onPoke;

  @override
  Widget build(BuildContext context) => PopupMenuButton<double>(
    tooltip: 'Speed',
    useRootNavigator: true,
    icon: const Icon(Icons.speed, color: Colors.white),
    initialValue: session.player.state.rate,
    onSelected: (v) {
      session.player.setRate(v);
      onPoke();
    },
    itemBuilder: (_) => [
      for (final v in kPlayerSpeeds)
        PopupMenuItem(value: v, child: Text('${v}x')),
    ],
  );
}

/// Touch controls: top row (back, title, audio and subtitles, speed,
/// fullscreen), seek bar and transport at the bottom.
class TouchControls extends StatelessWidget {
  const TouchControls({
    super.key,
    required this.session,
    required this.state,
    required this.fullscreen,
    required this.onFullscreen,
    required this.onTracks,
    required this.onPoke,
    this.title,
    this.onBack,
  });

  final PlaybackSession session;
  final SessionState state;
  final bool fullscreen;

  /// Toggle fullscreen.
  final VoidCallback onFullscreen;
  final VoidCallback onTracks;

  /// Keeps the controls on screen (any interaction).
  final VoidCallback onPoke;
  final MediaTitle? title;

  /// A back arrow in the top row; null: none.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final p = session.player;
    final pl = state.playlist;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ControlsShade(),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, c) => Column(
              children: [
                Row(
                  children: [
                    if (onBack != null)
                      BackButton(color: Colors.white, onPressed: onBack),
                    Expanded(
                      child: _NowPlaying(title: title, state: state),
                    ),
                    IconButton(
                      tooltip: 'Audio & subtitles',
                      color: Colors.white,
                      icon: const Icon(Icons.subtitles_outlined),
                      onPressed: onTracks,
                    ),
                    SpeedMenu(session: session, onPoke: onPoke),
                    IconButton(
                      tooltip: fullscreen
                          ? 'Exit fullscreen'
                          : 'Fullscreen (F)',
                      color: Colors.white,
                      icon: Icon(
                        fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                      ),
                      onPressed: onFullscreen,
                    ),
                  ],
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: SeekBar(session: session, onInteract: onPoke),
                ),
                // A very short slot keeps the top row and the seek bar only;
                // a tap or a double tap still plays and pauses.
                if (c.maxHeight >= 160)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Previous',
                        color: Colors.white,
                        icon: const Icon(Icons.skip_previous),
                        onPressed: () {
                          session.prev();
                          onPoke();
                        },
                      ),
                      IconButton(
                        tooltip: 'Back 10 s',
                        color: Colors.white,
                        icon: const Icon(Icons.replay_10),
                        onPressed: () {
                          session.seekBy(const Duration(seconds: -10));
                          onPoke();
                        },
                      ),
                      StreamBuilder<bool>(
                        stream: p.stream.playing,
                        initialData: p.state.playing,
                        builder: (_, playing) => IconButton(
                          tooltip: (playing.data ?? false) ? 'Pause' : 'Play',
                          iconSize: 44,
                          color: Colors.white,
                          icon: Icon(
                            (playing.data ?? false)
                                ? Icons.pause_circle
                                : Icons.play_circle,
                          ),
                          onPressed: () {
                            session.togglePlay();
                            onPoke();
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Forward 10 s',
                        color: Colors.white,
                        icon: const Icon(Icons.forward_10),
                        onPressed: () {
                          session.seekBy(const Duration(seconds: 10));
                          onPoke();
                        },
                      ),
                      IconButton(
                        tooltip: 'Next',
                        color: Colors.white,
                        icon: const Icon(Icons.skip_next),
                        onPressed: pl.hasNext
                            ? () {
                                session.next();
                                onPoke();
                              }
                            : null,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One control of the pointer bar: its width and how much it matters (a
/// narrow window drops the least important first).
class _BarItem {
  const _BarItem(this.priority, this.width, this.child, {this.right = false});
  final int priority;
  final double width;
  final Widget child;

  /// Sits after the gap, at the right edge.
  final bool right;
}

/// Pointer controls, YouTube style: the seek bar on top of one row of buttons
/// (play, previous, next, mute and volume, time, then speed, subtitles,
/// theater when offered, fullscreen). Its title row shows in fullscreen, where
/// the page's own header is gone.
class PointerControls extends StatelessWidget {
  const PointerControls({
    super.key,
    required this.session,
    required this.state,
    required this.fullscreen,
    required this.onFullscreen,
    required this.onTracks,
    required this.onPoke,
    required this.onMute,
    required this.onVolumeEnd,
    required this.onOverBar,
    this.title,
    this.onBack,
    this.theater = false,
    this.onTheater,
  });

  final PlaybackSession session;
  final SessionState state;
  final bool fullscreen;
  final VoidCallback onFullscreen;
  final VoidCallback onTracks;
  final VoidCallback onPoke;

  /// Toggle mute (the owner remembers the volume to come back to).
  final VoidCallback onMute;

  /// The volume slider was released at this level (0-100): persist it.
  final ValueChanged<double> onVolumeEnd;

  /// The pointer is over (true) or left (false) the bar: the controls stay.
  final ValueChanged<bool> onOverBar;
  final MediaTitle? title;
  final VoidCallback? onBack;
  final bool theater;

  /// Toggle theater; null when the page has no such mode (no button).
  final VoidCallback? onTheater;

  static const _icon = 40.0;
  static const _volumeWidth = 96.0;
  static const _timeWidth = 120.0;

  @override
  Widget build(BuildContext context) {
    final showTop = fullscreen || onBack != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        const ControlsShade(),
        SafeArea(
          child: Column(
            children: [
              if (showTop)
                Row(
                  children: [
                    if (onBack != null)
                      BackButton(color: Colors.white, onPressed: onBack),
                    if (onBack == null) const SizedBox(width: 12),
                    Expanded(
                      child: _NowPlaying(title: title, state: state),
                    ),
                  ],
                ),
              const Spacer(),
              MouseRegion(
                onEnter: (_) => onOverBar(true),
                onExit: (_) => onOverBar(false),
                child: GestureDetector(
                  // A click between the buttons is not a click on the video.
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: SeekBar(
                          session: session,
                          onInteract: onPoke,
                          showTimes: false,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                        child: LayoutBuilder(builder: _buttons),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buttons(BuildContext context, BoxConstraints c) {
    final p = session.player;
    final pl = state.playlist;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final items = <_BarItem>[
      _BarItem(
        0,
        _icon,
        StreamBuilder<bool>(
          stream: p.stream.playing,
          initialData: p.state.playing,
          builder: (_, playing) => _Btn(
            tooltip: (playing.data ?? false) ? 'Pause (K)' : 'Play (K)',
            icon: (playing.data ?? false) ? Icons.pause : Icons.play_arrow,
            onPressed: () {
              session.togglePlay();
              onPoke();
            },
          ),
        ),
      ),
      _BarItem(
        3,
        _icon,
        _Btn(
          tooltip: 'Previous',
          icon: Icons.skip_previous,
          onPressed: () {
            session.prev();
            onPoke();
          },
        ),
      ),
      _BarItem(
        3,
        _icon,
        _Btn(
          tooltip: 'Next',
          icon: Icons.skip_next,
          onPressed: pl.hasNext
              ? () {
                  session.next();
                  onPoke();
                }
              : null,
        ),
      ),
      _BarItem(
        2,
        _icon,
        StreamBuilder<double>(
          stream: p.stream.volume,
          initialData: p.state.volume,
          builder: (_, v) {
            final vol = v.data ?? 100;
            return _Btn(
              tooltip: vol <= 0 ? 'Unmute (M)' : 'Mute (M)',
              icon: vol <= 0
                  ? Icons.volume_off
                  : vol < 50
                  ? Icons.volume_down
                  : Icons.volume_up,
              onPressed: () {
                onMute();
                onPoke();
              },
            );
          },
        ),
      ),
      _BarItem(
        5,
        _volumeWidth,
        SizedBox(
          width: _volumeWidth,
          child: StreamBuilder<double>(
            stream: p.stream.volume,
            initialData: p.state.volume,
            builder: (_, v) => SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(
                semanticFormatterCallback: (x) => '${x.round()}%',
                value: (v.data ?? 100).clamp(0.0, 100.0),
                max: 100,
                onChanged: (x) {
                  p.setVolume(x);
                  onPoke();
                },
                onChangeEnd: onVolumeEnd,
              ),
            ),
          ),
        ),
      ),
      _BarItem(
        1,
        _timeWidth * scale.clamp(1.0, 1.6),
        // Takes the gap between the two groups; shrinks before it overflows.
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: PlayerTimeLabel(session: session),
              ),
            ),
          ),
        ),
      ),
      _BarItem(
        4,
        _icon,
        SpeedMenu(session: session, onPoke: onPoke),
        right: true,
      ),
      _BarItem(
        0,
        _icon,
        _Btn(
          tooltip: 'Audio & subtitles (C)',
          icon: Icons.subtitles_outlined,
          onPressed: onTracks,
        ),
        right: true,
      ),
      if (onTheater != null)
        _BarItem(
          4,
          _icon,
          _Btn(
            tooltip: theater ? 'Default view (T)' : 'Theater mode (T)',
            icon: theater ? Icons.crop_7_5 : Icons.crop_16_9,
            onPressed: () {
              onTheater!();
              onPoke();
            },
          ),
          right: true,
        ),
      _BarItem(
        0,
        _icon,
        _Btn(
          tooltip: fullscreen ? 'Exit fullscreen (F)' : 'Fullscreen (F)',
          icon: fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
          onPressed: onFullscreen,
        ),
        right: true,
      ),
    ];
    // Most important first until the row is full.
    final order = [for (var i = 0; i < items.length; i++) i]
      ..sort((a, b) {
        final d = items[a].priority.compareTo(items[b].priority);
        return d != 0 ? d : a.compareTo(b);
      });
    final keep = <int>{};
    var used = 0.0;
    for (final i in order) {
      final w = items[i].width;
      if (keep.isEmpty || used + w <= c.maxWidth) {
        keep.add(i);
        used += w;
      }
    }
    // The time label fills the gap; without it a spacer keeps the right group
    // at the edge.
    final kept = [
      for (var i = 0; i < items.length; i++)
        if (keep.contains(i)) items[i],
    ];
    var spaced = kept.any((e) => e.child is Expanded);
    final row = <Widget>[];
    for (final e in kept) {
      if (e.right && !spaced) {
        row.add(const Spacer());
        spaced = true;
      }
      row.add(e.child);
    }
    return Row(children: row);
  }
}

class _Btn extends StatelessWidget {
  const _Btn({required this.tooltip, required this.icon, this.onPressed});
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    color: Colors.white,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon),
    onPressed: onPressed,
  );
}
