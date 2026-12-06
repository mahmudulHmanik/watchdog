import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/features/browse/browse_providers.dart'
    show navIndexProvider;
import 'package:watchdog/features/player/system_ui.dart';

/// Route name of a title page; the shell treats it specially.
const titleRouteName = '/title';

/// True: the shell hides all chrome (video fullscreen).
class ShellFullscreen extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool on) => state = on;
}

final shellFullscreenProvider = NotifierProvider<ShellFullscreen, bool>(
  ShellFullscreen.new,
);

/// Restores system bars, rotation or the window when the shell itself ends
/// fullscreen (back, a tab click, the page leaving). It goes through the
/// player's own system UI so that its books (fullscreen, portrait hold) stay
/// right. Replaced in tests.
final shellExitFullscreenProvider = Provider<Future<void> Function()>(
  (ref) =>
      () => ref.read(playerSystemUiProvider).fullscreen(false),
);

/// The shell's handle on the content navigator (pages go there; sheets,
/// dialogs, menus and the player go on the root one). For the chrome and demo
/// mode: pages keep using `Navigator.of(context)`.
class ShellNav {
  ShellNav(this._ref);
  final Ref _ref;

  /// Key of the content navigator.
  final content = GlobalKey<NavigatorState>(debugLabel: 'shell-content');

  /// Register on the content navigator.
  late final NavigatorObserver observer = _ShellObserver(this);

  /// Set while something in the shell's own chrome (the suggestion list) is
  /// open: system back closes that and leaves the page underneath alone.
  VoidCallback? chromeBack;

  final _route = ValueNotifier<({bool canPop, String? top})>((
    canPop: false,
    top: null,
  ));

  /// Whether a page is pushed, and the name of the top route. Updated just
  /// after each navigation, never during a build.
  ValueListenable<({bool canPop, String? top})> get route => _route;

  String? _top;
  bool _titleLeft = false, _scheduled = false;

  /// Chrome navigation: ends fullscreen, pops to the tabs, switches to [tab].
  void goTab(int tab) {
    _endFullscreen();
    content.currentState?.popUntil((r) => r.isFirst);
    _ref.read(navIndexProvider.notifier).go(tab);
  }

  /// Chrome back (arrow, Alt+Left, mouse back): ends fullscreen if it is on,
  /// else pops the content navigator (a page may veto with `PopScope`).
  void back() {
    if (_endFullscreen()) return;
    final nav = content.currentState;
    if (nav != null) unawaited(nav.maybePop());
  }

  bool _endFullscreen() {
    if (!_ref.read(shellFullscreenProvider)) return false;
    _ref.read(shellFullscreenProvider.notifier).set(false);
    unawaited(_ref.read(shellExitFullscreenProvider)());
    return true;
  }

  void _left(Route<dynamic>? r) {
    if (r?.settings.name == titleRouteName) _titleLeft = true;
  }

  /// Deferred: observers also run while the tree is building or locked.
  void _sync() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_ref.mounted) return;
      _route.value = (
        canPop: content.currentState?.canPop() ?? false,
        top: _top,
      );
      if (_titleLeft) {
        _titleLeft = false;
        _endFullscreen();
      }
    });
  }
}

class _ShellObserver extends NavigatorObserver {
  _ShellObserver(this.shell);
  final ShellNav shell;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    shell._top = topRoute.settings.name;
    shell._sync();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      shell._sync();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    shell
      .._left(route)
      .._sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    shell
      .._left(route)
      .._sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    shell
      .._left(oldRoute)
      .._sync();
  }
}

final shellNavProvider = Provider<ShellNav>((ref) {
  final nav = ShellNav(ref);
  ref.onDispose(nav._route.dispose);
  return nav;
});
