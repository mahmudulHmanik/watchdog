import 'dart:async';
import 'dart:io';
import 'dart:ui' show FramePhase, PlatformDispatcher;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:watchdog/app.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/features/title/ui/title_host.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';

/// Developer measurement of the real watch page, no clicks needed:
///
///   WATCHDOG_SELFTEST_PAGE=<video url> [WATCHDOG_SELFTEST_SECONDS=20]
///   [WATCHDOG_SELFTEST_STEPS=page,f,t] watchdog
///
/// Opens the title page for that one file inside the real shell, lets it play
/// for a warm-up and then measures Flutter's frame timings per step and prints
/// them to stderr. Steps: `page` (as it is), `f` (press F: fullscreen), `t`
/// (press T: theater); the keys go to the focused page like a real key press.
/// Combine with `WATCHDOG_MPV_STATS=1` for mpv's own counters. Run it with a
/// copy of the data folder (`XDG_DATA_HOME`) so the real index is not touched.
ReadyHook? pageSelfTestHook() {
  final env = Platform.environment;
  final url = env['WATCHDOG_SELFTEST_PAGE'];
  if (url == null || url.isEmpty) return null;
  final seconds = int.tryParse(env['WATCHDOG_SELFTEST_SECONDS'] ?? '') ?? 20;
  final steps = (env['WATCHDOG_SELFTEST_STEPS'] ?? 'page').split(',');
  return (context, ref) {
    final file = MediaFile(
      id: -1,
      titleId: -1,
      name: 'selftest.mkv',
      url: url,
      ext: 'mkv',
      playable: true,
    );
    unawaited(
      ref
          .read(shellNavProvider)
          .content
          .currentState
          ?.push(titleRoute(TitleScreen.local(Playlist([file])))),
    );
    unawaited(_run(seconds, steps));
  };
}

void _log(String m) => stderr.writeln('[page-selftest] $m');

Future<void> _press(LogicalKeyboardKey key, PhysicalKeyboardKey phys) async {
  HardwareKeyboard.instance.handleKeyEvent(
    KeyDownEvent(physicalKey: phys, logicalKey: key, timeStamp: Duration.zero),
  );
  await Future<void>.delayed(const Duration(milliseconds: 50));
  HardwareKeyboard.instance.handleKeyEvent(
    KeyUpEvent(physicalKey: phys, logicalKey: key, timeStamp: Duration.zero),
  );
}

Future<void> _run(int seconds, List<String> steps) async {
  _log('page opened');
  await Future<void>.delayed(const Duration(seconds: 12));
  for (final step in steps) {
    switch (step) {
      case 'f':
        await _press(LogicalKeyboardKey.keyF, PhysicalKeyboardKey.keyF);
        await Future<void>.delayed(const Duration(seconds: 4));
      case 't':
        await _press(LogicalKeyboardKey.keyT, PhysicalKeyboardKey.keyT);
        await Future<void>.delayed(const Duration(seconds: 4));
      default:
    }
    await _measure(step, seconds);
  }
  exit(0);
}

Future<void> _measure(String label, int seconds) async {
  final built = <int>[], raster = <int>[], total = <int>[], gaps = <int>[];
  int? lastStart;
  void onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final start = t.timestampInMicroseconds(FramePhase.vsyncStart);
      if (lastStart != null) gaps.add(start - lastStart!);
      lastStart = start;
      built.add(t.buildDuration.inMicroseconds);
      raster.add(t.rasterDuration.inMicroseconds);
      total.add(t.totalSpan.inMicroseconds);
    }
  }

  var frames = 0;
  final stamps = <int>[];
  SchedulerBinding.instance.addPersistentFrameCallback((d) {
    frames++;
    stamps.add(d.inMicroseconds);
  });
  SchedulerBinding.instance.addTimingsCallback(onTimings);
  await Future<void>.delayed(Duration(seconds: seconds));
  SchedulerBinding.instance.removeTimingsCallback(onTimings);
  String pct(List<int> v, double q) {
    if (v.isEmpty) return '-';
    final s = [...v]..sort();
    return (s[((s.length - 1) * q).round()] / 1000).toStringAsFixed(1);
  }

  int over(List<int> v, int ms) => v.where((x) => x > ms * 1000).length;
  final view = PlatformDispatcher.instance.views.first;
  final n = total.length;
  final spans = <int>[
    for (var i = 1; i < stamps.length; i++) stamps[i] - stamps[i - 1],
  ];
  _log(
    '[$label] dart frames=$frames (${(frames / seconds).toStringAsFixed(1)}/s) '
    'frame-gap ms p50=${pct(spans, .5)} p90=${pct(spans, .9)} '
    'p99=${pct(spans, .99)}',
  );
  _log(
    '[$label] window ${view.physicalSize.width.round()}x'
    '${view.physicalSize.height.round()}  frames=$n '
    '(${(n / seconds).toStringAsFixed(1)}/s)',
  );
  for (final (name, v) in [
    ('build ', built),
    ('raster', raster),
    ('total ', total),
    ('gap   ', gaps),
  ]) {
    _log(
      '[$label] $name ms p50=${pct(v, .5)} p90=${pct(v, .9)} '
      'p99=${pct(v, .99)} max=${pct(v, 1)} over33=${over(v, 33)}',
    );
  }
}
