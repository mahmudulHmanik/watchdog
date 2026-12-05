/// Shared setup for the adaptive layout tests.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';

/// `testWidgets(..., variant: pointer)` runs as Linux (mouse and keyboard).
/// Without it tests are Android (touch).
final pointer = TargetPlatformVariant.only(TargetPlatform.linux);

/// The size matrix, logical pixels.
const touchSizes = [
  Size(360, 640),
  Size(360, 800),
  Size(400, 900),
  Size(915, 412), // phone landscape
  Size(800, 1280),
  Size(1280, 800),
];
const pointerSizes = [
  Size(360, 480),
  Size(640, 900),
  Size(800, 400),
  Size(940, 1050),
  Size(1280, 720),
  Size(1920, 1080),
  Size(2560, 1440),
];
const textScales = [1.3, 2.0];

/// A window of [size] logical pixels, restored after the test.
void useView(WidgetTester t, Size size, {double textScale = 1}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// [home] in the app theme under a ProviderScope. Call inside the test body so
/// the theme picks up the platform variant.
Widget host(
  Widget home, {
  List<Override> overrides = const [],
  ShapeMode shape = ShapeMode.box,
  AppPalette palette = everforest,
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(theme: buildTheme(palette, shape), home: home),
);
