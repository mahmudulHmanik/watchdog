/// The frames of the title page: where the player slot sits and what scrolls.
/// They only arrange widgets the page hands them (the slot carries one
/// `GlobalKey`, so its player survives a move from one frame to another).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';

/// Horizontal inset of the blocks of the page, the same as a poster grid of
/// the same width uses, so that rails and text line up.
class PagePad extends InheritedWidget {
  const PagePad({super.key, required this.pad, required super.child});
  final double pad;

  static double of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<PagePad>()?.pad ?? 16;

  @override
  bool updateShouldNotify(PagePad old) => old.pad != pad;
}

/// [PagePad] for a column [width] wide.
double padFor(double width) =>
    PosterGridSpec.of(width, TextScaler.noScaling).padding;

/// Theater mode may take this much of the window height (`cappedVideoHeight`
/// stops at 60%, which at 1280x720 is no bigger than the column beside it).
const theaterHeightFraction = 0.72;

/// The 16:9 box of the slot in a column [maxWidth] wide of a window
/// [maxHeight] high: capped so the rest of the page keeps room, and narrower
/// than the column on short windows (the box is centred on black).
({double width, double height}) slotSize(
  double maxWidth,
  double maxHeight, {
  bool theater = false,
}) {
  final h = theater
      ? math.min(maxWidth * 9 / 16, maxHeight * theaterHeightFraction)
      : cappedVideoHeight(maxWidth, maxHeight);
  return (width: math.min(maxWidth, h * 16 / 9), height: h);
}

/// The side column's width in a window [width] wide.
double sideWidth(double width) =>
    (math.min(width, Dim.watchMax) * 0.28).clamp(Dim.sideMin, Dim.sideMax);

/// The slot on black: [child] gets the 16:9 box, the strip around it is black.
/// The status bar inset is part of the strip.
class SlotArea extends StatelessWidget {
  const SlotArea({
    super.key,
    required this.size,
    required this.child,
    this.safeTop = true,
  });
  final ({double width, double height}) size;
  final Widget child;
  final bool safeTop;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: SizedBox(
      width: double.infinity,
      child: SafeArea(
        left: false,
        right: false,
        bottom: false,
        top: safeTop,
        child: Center(
          child: SizedBox(width: size.width, height: size.height, child: child),
        ),
      ),
    ),
  );
}

/// Narrow windows (phones, tablets, tiles): the slot pinned on top, outside the
/// scrollable; [slivers] scroll under it. Pull to refresh wraps only them.
/// [constraints] are the page's own (one `LayoutBuilder` for all frames: the
/// slot's `GlobalKey` moves between them within a single build).
class PinnedLayout extends StatelessWidget {
  const PinnedLayout({
    super.key,
    required this.constraints,
    required this.slot,
    required this.controller,
    required this.slivers,
    required this.onRefresh,
  });
  final BoxConstraints constraints;
  final Widget slot;
  final ScrollController controller;
  final List<Widget> slivers;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = constraints;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlotArea(size: slotSize(c.maxWidth, c.maxHeight), child: slot),
        Expanded(
          child: PagePad(
            pad: padFor(c.maxWidth),
            child: RefreshIndicator(
              onRefresh: onRefresh,
              child: CustomScrollView(
                controller: controller,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  ...slivers,
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 16,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Wide windows: the left column (a plain scroll view: the slot in it, if it
/// is not in [theater] above everything) and the side panel with a scroll of
/// its own.
class WideLayout extends StatelessWidget {
  const WideLayout({
    super.key,
    required this.constraints,
    required this.slot,
    required this.theater,
    required this.leftController,
    required this.left,
    required this.panelController,
    required this.panel,
  });
  final BoxConstraints constraints;
  final Widget slot;
  final bool theater;
  final ScrollController leftController, panelController;

  /// Boxes under the slot in the left column.
  final List<Widget> left;

  /// Slivers of the side panel.
  final List<Widget> panel;

  @override
  Widget build(BuildContext context) {
    final c = constraints;
    final t = context.tokens;
    final total = math.min(c.maxWidth, Dim.watchMax);
    final side = sideWidth(c.maxWidth);
    final leftWidth = total - side;
    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    final slotSz = slotSize(
      theater ? c.maxWidth : leftWidth,
      c.maxHeight,
      theater: theater,
    );
    // Under the theater slot the columns take what is left (the stretch below
    // fills the height they are offered).
    final columns = SizedBox(
      width: total,
      height: theater ? null : c.maxHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: PagePad(
              pad: padFor(leftWidth),
              child: SingleChildScrollView(
                controller: leftController,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!theater) SlotArea(size: slotSz, child: slot),
                    ...left,
                    SizedBox(height: bottom),
                  ],
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: t.border)),
            ),
            child: SizedBox(
              width: side,
              child: PagePad(
                pad: padFor(side),
                child: CustomScrollView(
                  controller: panelController,
                  slivers: [
                    ...panel,
                    SliverToBoxAdapter(child: SizedBox(height: bottom)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (!theater) return Align(alignment: Alignment.topCenter, child: columns);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlotArea(size: slotSz, child: slot),
        Expanded(
          child: Align(alignment: Alignment.topCenter, child: columns),
        ),
      ],
    );
  }
}
