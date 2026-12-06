/// Mouse input over the video: movement (shows the controls, and the cursor
/// hides again), click (play/pause), double-click (fullscreen), and the wheel.
/// The touch gestures stay in `player_gestures.dart`; the two are never mounted
/// together.
library;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class PointerSurface extends StatelessWidget {
  const PointerSurface({
    super.key,
    required this.child,
    required this.hideCursor,
    required this.onMove,
    required this.onFocus,
    required this.onClick,
    required this.onDoubleClick,
    this.onWheel,
  });

  /// The controls and cards, drawn above the click area.
  final Widget child;
  final bool hideCursor;

  /// The pointer moved over the player.
  final VoidCallback onMove;

  /// A button went down on the video: it takes the keyboard focus.
  final VoidCallback onFocus;
  final VoidCallback onClick;
  final VoidCallback onDoubleClick;

  /// A vertical wheel step (`scrollDelta.dy`, negative = up). Null: the wheel
  /// belongs to the page and is not touched here, so it keeps scrolling.
  final ValueChanged<double>? onWheel;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: hideCursor ? SystemMouseCursors.none : MouseCursor.defer,
    onHover: (_) => onMove(),
    onEnter: (_) => onMove(),
    child: Listener(
      onPointerSignal: onWheel == null
          ? null
          : (e) {
              if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
              // Registered with the resolver so a scrollable above does not
              // scroll as well (the first registration wins).
              GestureBinding.instance.pointerSignalResolver.register(
                e,
                (_) => onWheel!(e.scrollDelta.dy),
              );
            },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A secondary click does nothing: TapGestureRecognizer is primary
          // button only.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => onFocus(),
            onTap: onClick,
            onDoubleTap: onDoubleClick,
          ),
          child,
        ],
      ),
    ),
  );
}
