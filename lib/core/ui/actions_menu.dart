import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/adaptive.dart';
import '../theme/app_theme.dart';
import 'adaptive_panel.dart';

/// One entry of a title, file or download menu.
class MenuAction {
  const MenuAction(
    this.label,
    this.icon,
    this.onSelected, {
    this.detail,
    this.destructive = false,
  });
  final String label;
  final IconData icon;

  /// Null shows the entry disabled.
  final VoidCallback? onSelected;

  /// Muted second line.
  final String? detail;

  /// Drawn in the error colour (remove, delete).
  final bool destructive;
}

/// Shows [actions]: a bottom sheet on touch; on pointer platforms a popup at
/// the global position [at], or over the widget of [c] when null. The chosen
/// action runs after the menu has closed.
Future<void> showActions(
  BuildContext c,
  List<MenuAction> actions, {
  Offset? at,
}) async {
  if (actions.isEmpty) return;
  final i = await (isPointer(c) ? _popup(c, actions, at) : _sheet(c, actions));
  if (i != null) actions[i].onSelected?.call();
}

Future<int?> _sheet(BuildContext c, List<MenuAction> actions) =>
    showAdaptivePanel<int>(
      c,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final error = context.tokens.palette.error;
        return SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: actions.length,
            itemBuilder: (_, i) {
              final a = actions[i];
              final on = a.onSelected != null;
              final color = on && a.destructive ? error : null;
              return ListTile(
                enabled: on,
                iconColor: color,
                textColor: color,
                leading: Icon(a.icon),
                title: Text(a.label),
                subtitle: a.detail == null ? null : Text(a.detail!),
                onTap: () => Navigator.pop(context, i),
              );
            },
          ),
        );
      },
    );

Future<int?> _popup(BuildContext c, List<MenuAction> actions, Offset? at) {
  final overlay =
      Navigator.of(c, rootNavigator: true).overlay!.context.findRenderObject()!
          as RenderBox;
  final Rect anchor;
  if (at != null) {
    anchor = overlay.globalToLocal(at) & Size.zero;
  } else {
    final box = c.findRenderObject()! as RenderBox;
    anchor = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  }
  return showMenu<int>(
    context: c,
    useRootNavigator: true,
    position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
    items: [
      for (final (i, a) in actions.indexed)
        PopupMenuItem<int>(
          value: i,
          enabled: a.onSelected != null,
          child: _PopupRow(a),
        ),
    ],
  );
}

class _PopupRow extends StatelessWidget {
  const _PopupRow(this.a);
  final MenuAction a;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final p = context.tokens.palette;
    final on = a.onSelected != null;
    final color = on && a.destructive ? p.error : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(a.icon, size: 20, color: on ? color ?? p.muted : th.disabledColor),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: color == null ? null : TextStyle(color: color),
              ),
              if (a.detail != null)
                Text(
                  a.detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: th.textTheme.bodySmall?.copyWith(
                    color: on ? p.muted : th.disabledColor,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens the menu of [child]: long-press on touch, right-click, and the Menu
/// key (or Shift+F10) while something inside has focus.
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({
    super.key,
    required this.actions,
    required this.child,
  });

  /// Built each time the menu opens, so labels reflect the current state.
  final List<MenuAction> Function() actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void open([Offset? at]) =>
        unawaited(showActions(context, actions(), at: at));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.contextMenu,
          includeRepeats: false,
        ): open,
        const SingleActivator(
          LogicalKeyboardKey.f10,
          shift: true,
          includeRepeats: false,
        ): open,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (d) => open(d.globalPosition),
        onLongPress: isPointer(context)
            ? null
            : () {
                unawaited(Feedback.forLongPress(context));
                open();
              },
        child: child,
      ),
    );
  }
}
