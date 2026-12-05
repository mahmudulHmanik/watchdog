import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// A tappable card that reports mouse hover and keyboard focus (its own or a
/// child's) to [builder], which draws them. Enter and Space activate it. No
/// ink: card art would cover it.
class HoverFrame extends StatefulWidget {
  const HoverFrame({super.key, required this.onTap, required this.builder});
  final VoidCallback onTap;
  final Widget Function(BuildContext context, bool hovered, bool focused)
  builder;

  @override
  State<HoverFrame> createState() => _HoverFrameState();
}

class _HoverFrameState extends State<HoverFrame> {
  bool _hovered = false, _focused = false;

  void _tap() {
    unawaited(Feedback.forTap(context));
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) {
        if (mounted) setState(() => _hovered = v);
      },
      onShowFocusHighlight: (v) {
        if (mounted) setState(() => _focused = v);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) => widget.onTap(),
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: widget.builder(context, _hovered, _focused),
      ),
    ),
  );
}
