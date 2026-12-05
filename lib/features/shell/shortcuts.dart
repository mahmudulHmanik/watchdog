/// Global keys and the mouse back button of the shell.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/features/browse/browse_providers.dart'
    show tabDownloads, tabHome, tabSearch, tabSettings;

/// What a global shortcut asks for.
enum ShellKey {
  search,
  guide,
  help,
  refresh,
  back,
  escape,
  homeTab(tabHome),
  searchTab(tabSearch),
  downloadsTab(tabDownloads),
  settingsTab(tabSettings);

  const ShellKey([this.tab]);
  final int? tab;
}

/// The shortcut [e] stands for with the modifiers held in [held], or null.
ShellKey? shellKeyFor(KeyEvent e, HardwareKeyboard held) {
  if (e is KeyUpEvent || held.isMetaPressed) return null;
  final k = e.logicalKey;
  final shift = held.isShiftPressed;
  if (held.isControlPressed) {
    if (held.isAltPressed || shift) return null;
    return switch (k) {
      LogicalKeyboardKey.keyK => ShellKey.search,
      LogicalKeyboardKey.keyB => ShellKey.guide,
      LogicalKeyboardKey.keyR => ShellKey.refresh,
      LogicalKeyboardKey.digit1 => ShellKey.homeTab,
      LogicalKeyboardKey.digit2 => ShellKey.searchTab,
      LogicalKeyboardKey.digit3 => ShellKey.downloadsTab,
      LogicalKeyboardKey.digit4 => ShellKey.settingsTab,
      _ => null,
    };
  }
  if (held.isAltPressed) {
    return k == LogicalKeyboardKey.arrowLeft && !shift ? ShellKey.back : null;
  }
  if (k == LogicalKeyboardKey.escape) return ShellKey.escape;
  if (k == LogicalKeyboardKey.f1) return ShellKey.help;
  if (k == LogicalKeyboardKey.f5) return ShellKey.refresh;
  // Characters, so layouts with "/" or "?" elsewhere work too.
  if (e.character == '?' ||
      k == LogicalKeyboardKey.question ||
      (k == LogicalKeyboardKey.slash && shift)) {
    return ShellKey.help;
  }
  if (e.character == '/' ||
      (!shift &&
          (k == LogicalKeyboardKey.slash ||
              k == LogicalKeyboardKey.numpadDivide))) {
    return ShellKey.search;
  }
  return null;
}

/// A text field has the focus, so unmodified keys are its text.
bool get textFieldFocused {
  final field = FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<EditableText>();
  return field != null && !field.readOnly;
}

/// Feeds the shell's global shortcuts and the mouse back button.
///
/// Keys arrive only after the focus tree has passed on them, so a page (F5 on
/// a title page), the player or a text field wins. While a sheet, dialog, menu
/// or the player covers the shell, keys are theirs and the mouse button closes
/// what is on top.
class ShellInput extends StatefulWidget {
  const ShellInput({
    super.key,
    required this.onKey,
    required this.onMouseBack,
    required this.child,
  });

  /// Runs [key]; false lets the event go on. While a text field has the focus
  /// only keys with Ctrl or Alt arrive (the field closes or clears on Esc).
  final bool Function(ShellKey key) onKey;

  /// The mouse back button over the shell itself.
  final VoidCallback onMouseBack;
  final Widget child;

  @override
  State<ShellInput> createState() => _ShellInputState();
}

class _ShellInputState extends State<ShellInput> {
  ModalRoute<Object?>? _route;
  bool _mouse = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance
      ..addEarlyKeyEventHandler(_early)
      ..addLateKeyEventHandler(_late);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _mouse = isPointer(context);
  }

  @override
  void dispose() {
    FocusManager.instance
      ..removeEarlyKeyEventHandler(_early)
      ..removeLateKeyEventHandler(_late);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    super.dispose();
  }

  bool get _covered => !(_route?.isCurrent ?? true);

  /// Alt+Left means back inside a text field too, whose own editing shortcuts
  /// would otherwise take it.
  KeyEventResult _early(KeyEvent e) {
    if (_covered ||
        shellKeyFor(e, HardwareKeyboard.instance) != ShellKey.back ||
        !textFieldFocused) {
      return KeyEventResult.ignored;
    }
    return _run(e, ShellKey.back);
  }

  KeyEventResult _late(KeyEvent e) {
    if (_covered) return KeyEventResult.ignored;
    final held = HardwareKeyboard.instance;
    final key = shellKeyFor(e, held);
    if (key == null) return KeyEventResult.ignored;
    if (!held.isControlPressed && !held.isAltPressed && textFieldFocused) {
      return KeyEventResult.ignored;
    }
    return _run(e, key);
  }

  KeyEventResult _run(KeyEvent e, ShellKey key) {
    // A held key must neither toggle or navigate again nor reach the platform.
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    return widget.onKey(key) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _pointer(PointerEvent e) {
    // Only with a mouse platform: Android turns this button into system back.
    if (!_mouse ||
        e is! PointerDownEvent ||
        e.kind != PointerDeviceKind.mouse ||
        e.buttons & kBackMouseButton == 0) {
      return;
    }
    if (_covered) {
      unawaited(Navigator.of(context, rootNavigator: true).maybePop());
    } else {
      widget.onMouseBack();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
