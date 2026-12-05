/// Window size picks the layout, input type picks the interactions.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Navigation chrome: bottom bar, rail, or full side guide.
enum Chrome { compact, rail, guide }

/// Mouse-and-keyboard platform. Read from the theme (never `dart:io`), so
/// tests can switch it.
bool isPointer(BuildContext c) => switch (Theme.of(c).platform) {
  TargetPlatform.linux ||
  TargetPlatform.macOS ||
  TargetPlatform.windows => true,
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => false,
};

/// A phone (touch, short side under 600) is compact in either orientation.
Chrome chromeFor(Size window, {required bool pointer}) {
  if (window.width < Dim.compactMax ||
      (!pointer && window.shortestSide < Dim.phoneShortSide)) {
    return Chrome.compact;
  }
  return window.width >= Dim.guideMin ? Chrome.guide : Chrome.rail;
}

Chrome chromeOf(BuildContext c) =>
    chromeFor(MediaQuery.sizeOf(c), pointer: isPointer(c));

bool isPhone(BuildContext c) =>
    !isPointer(c) && MediaQuery.sizeOf(c).shortestSide < Dim.phoneShortSide;

/// 16:9 video height for [width], never more than 60% of [height].
double cappedVideoHeight(double width, double height) =>
    math.min(width * 9 / 16, height * 0.6);

/// Layout sizes in logical pixels.
abstract final class Dim {
  static const compactMax = 640.0,
      phoneShortSide = 600.0,
      guideMin = 1200.0,
      topBar = 56.0,
      shortTopBar = 48.0,
      guide = 240.0,
      rail = 72.0,
      twoColumn = 1000.0,
      sideMin = 360.0,
      sideMax = 420.0,
      contentMax = 2100.0,
      watchMax = 1750.0,
      listMax = 1100.0,
      prose = 720.0,
      settingsSplit = 840.0;
}

/// Poster grid for a content width. A card is a 2:3 poster over a text block
/// that fits an 8 px gap, two 13 px title lines and one 12 px meta line (line
/// height up to 1.45), scaled with the text.
class PosterGridSpec {
  const PosterGridSpec({
    required this.columns,
    required this.cardWidth,
    required this.gap,
    required this.padding,
    required this.mainExtent,
  });

  final int columns;
  final double cardWidth, gap;

  /// Inset on each side of the grid. Past [Dim.contentMax] it includes the
  /// margin that centres the capped content.
  final double padding;

  /// Card height: poster plus text block.
  final double mainExtent;

  static PosterGridSpec of(double contentWidth, TextScaler scaler) {
    final width = math.min(contentWidth, Dim.contentMax);
    final (minCard, pad, gap) = width < 600
        ? (112.0, 12.0, 8.0)
        : width < 960
        ? (150.0, 20.0, 12.0)
        : (168.0, 24.0, 16.0);
    final columns = math.max(
      2,
      ((width - 2 * pad + gap) / (minCard + gap)).floor(),
    );
    final card = math.max(
      0.0,
      (width - 2 * pad - (columns - 1) * gap) / columns,
    );
    final text = 12 + 1.45 * (2 * scaler.scale(13) + scaler.scale(12));
    return PosterGridSpec(
      columns: columns,
      cardWidth: card,
      gap: gap,
      padding: pad + (contentWidth - width) / 2,
      mainExtent: card * 1.5 + text.ceilToDouble(),
    );
  }

  /// Use inside a horizontal padding of [padding].
  SliverGridDelegate get delegate => SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    mainAxisExtent: mainExtent,
    mainAxisSpacing: gap,
    crossAxisSpacing: gap,
  );
}
