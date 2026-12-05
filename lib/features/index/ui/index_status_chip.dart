import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';

import 'index_format.dart';
import 'index_sheet.dart';

/// The short status next to the spinner: "18,400 / ~39,000".
String indexChipCount(IndexState s) {
  final n = s.titlesIndexed;
  final est = s.estimatedTotal;
  return switch (s.phase) {
    IndexPhase.probing => 'Searching…',
    IndexPhase.writing => 'Saving…',
    _ =>
      est == null || est <= 0
          ? fmtCount(n)
          : '${fmtCount(n)} / ~${fmtCount(math.max(est, n))}',
  };
}

/// The wide layouts' form of the indexing banner: a chip in the top bar while a
/// run is going, with a progress line and, with [showCount], the count. Shows
/// and hides with the banner's debounce; tap opens the per-category sheet.
class IndexStatusChip extends ConsumerStatefulWidget {
  const IndexStatusChip({
    super.key,
    this.showCount = false,
    this.debounce = const Duration(milliseconds: 300),
  });
  final bool showCount;
  final Duration debounce;

  @override
  ConsumerState<IndexStatusChip> createState() => _IndexStatusChipState();
}

class _IndexStatusChipState extends ConsumerState<IndexStatusChip> {
  late bool _shown;
  IndexState? _last;
  Timer? _timer;

  bool _running() => ref.read(indexStateProvider).value?.running ?? false;

  @override
  void initState() {
    super.initState();
    _shown = _running(); // no delay when mounted mid-run
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sync(bool want) {
    if (want == _shown) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer(widget.debounce, () {
        _timer = null;
        if (mounted) setState(() => _shown = _running());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(indexStateProvider).value;
    if (s != null && s.running) _last = s;
    _sync(s?.running ?? false);
    final show = _shown ? _last : null;
    if (show == null) return const SizedBox.shrink();
    final t = context.tokens;
    final label = indexLabel(show);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          container: true,
          button: true,
          label: label,
          child: Material(
            color: t.palette.card,
            shape: RoundedRectangleBorder(
              borderRadius: t.radius(999),
              side: BorderSide(color: t.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('index-chip'),
              onTap: () => showIndexSheet(context),
              child: SizedBox(
                height: 32,
                child: Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Center(
                        widthFactor: 1,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sync, size: 16, color: t.accent),
                            if (widget.showCount) ...[
                              const SizedBox(width: 8),
                              ExcludeSemantics(
                                child: Text(
                                  indexChipCount(show),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: t.palette.muted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: indexBarValue(show),
                        minHeight: 2,
                        backgroundColor: t.border,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
