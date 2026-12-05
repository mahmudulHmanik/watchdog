import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../layout/adaptive.dart';
import '../theme/app_theme.dart';

/// A lazy horizontal row of equally sized cards, inset like the poster grid of
/// the same width. Touch swipes. Pointer platforms get arrows on hover;
/// Shift+wheel and trackpads scroll too, a plain wheel scrolls the page.
class HorizontalRail extends StatefulWidget {
  const HorizontalRail({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.itemWidth,
    required this.height,
    this.gap = 12,
  });
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double itemWidth, height;
  final double gap;

  @override
  State<HorizontalRail> createState() => _HorizontalRailState();
}

class _HorizontalRailState extends State<HorizontalRail> {
  final _scroll = ScrollController();
  bool _hovered = false, _back = false, _forward = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _measure(ScrollMetrics m, int depth) {
    if (depth != 0) return false;
    final back = m.extentBefore > 0.5, forward = m.extentAfter > 0.5;
    if (back != _back || forward != _forward) {
      setState(() {
        _back = back;
        _forward = forward;
      });
    }
    return false;
  }

  /// Scrolls by the number of whole cards in view.
  void _page(int direction) {
    final p = _scroll.position;
    final step = widget.itemWidth + widget.gap;
    final cards = math.max(1, (p.viewportDimension / step).floor());
    final target = (p.pixels + direction * cards * step).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    unawaited(
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: LayoutBuilder(
      builder: (context, c) {
        final edge = PosterGridSpec.of(
          c.maxWidth,
          TextScaler.noScaling,
        ).padding;
        final list = NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _measure(n.metrics, n.depth),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) => _measure(n.metrics, n.depth),
            child: ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: edge),
              itemCount: widget.itemCount,
              separatorBuilder: (_, _) => SizedBox(width: widget.gap),
              itemBuilder: (context, i) => SizedBox(
                width: widget.itemWidth,
                child: widget.itemBuilder(context, i),
              ),
            ),
          ),
        );
        if (!isPointer(context)) return list;
        return MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              list,
              if (_hovered && _back)
                Positioned(
                  left: 4,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _Arrow(
                      key: const Key('rail-back'),
                      icon: Icons.chevron_left,
                      tooltip: 'Scroll left',
                      onPressed: () => _page(-1),
                    ),
                  ),
                ),
              if (_hovered && _forward)
                Positioned(
                  right: 4,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _Arrow(
                      key: const Key('rail-forward'),
                      icon: Icons.chevron_right,
                      tooltip: 'Scroll right',
                      onPressed: () => _page(1),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: t.plain(r: 999, color: t.palette.bar),
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        onPressed: onPressed,
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: t.radius(999)),
        ),
      ),
    );
  }
}
