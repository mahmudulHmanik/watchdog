import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/scheduler.dart';

/// Compile-time switch: `--dart-define=WATCHDOG_FRAME_STATS=true`. Off in every
/// normal build, so the code below is dropped from release builds.
const _on = bool.fromEnvironment('WATCHDOG_FRAME_STATS');

/// Dev only. Prints build / raster / total frame times (percentiles, ms) and
/// the number of frames over the display's frame budget every 3 s, only for
/// the seconds in which frames were drawn. Read it with
/// `adb logcat -s flutter | grep frame-stats`. Use a profile or release build:
/// debug timings say nothing about smoothness.
void startFrameStatsIfRequested() {
  if (!_on) return;
  final built = <int>[], raster = <int>[], total = <int>[];
  SchedulerBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      built.add(t.buildDuration.inMicroseconds);
      raster.add(t.rasterDuration.inMicroseconds);
      total.add(t.totalSpan.inMicroseconds);
    }
  });
  Timer.periodic(const Duration(seconds: 3), (_) {
    if (total.isEmpty) return;
    final hz =
        PlatformDispatcher.instance.views.firstOrNull?.display.refreshRate ??
        60.0;
    final budget = (1e6 / hz).round();
    String pct(List<int> v, double q) {
      final s = [...v]..sort();
      return (s[((s.length - 1) * q).round()] / 1000).toStringAsFixed(1);
    }

    String row(String name, List<int> v) =>
        '$name p50=${pct(v, .5)} p90=${pct(v, .9)} p99=${pct(v, .99)} '
        'max=${pct(v, 1)}';
    final over = total.where((x) => x > budget).length;
    final over2 = total.where((x) => x > 2 * budget).length;
    // ignore: avoid_print
    print(
      '[frame-stats] ${hz.toStringAsFixed(0)} Hz n=${total.length} '
      '${row('build', built)} | ${row('raster', raster)} | '
      '${row('total', total)} | over budget=$over, over 2x=$over2',
    );
    built.clear();
    raster.clear();
    total.clear();
  });
}
