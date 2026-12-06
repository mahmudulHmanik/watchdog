import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/home/home_filter.dart';
import 'package:watchdog/features/index/ui/index_notices.dart';
import 'package:watchdog/features/index/ui/refresh_library.dart';
import 'package:watchdog/features/search/search_query.dart';

import 'shell_nav.dart';
import 'shortcut_help.dart';
import 'shortcuts.dart';
import 'side_nav.dart';
import 'top_bar.dart';

/// Window heights below this get shorter bars.
const _shortWindow = 500.0;
const _shortBottomBar = 56.0;

/// The app chrome around the four tabs: a bottom bar on compact windows, else a
/// top bar with a rail or a side guide. Pages are pushed on one nested content
/// navigator; sheets, dialogs, menus and the player go on the root one.
///
/// The tree has the same shape at every size and in fullscreen (hidden chrome
/// takes no space), so resizing never remounts a tab or a pushed page.
class ShellFrame extends ConsumerStatefulWidget {
  const ShellFrame({super.key, required this.tabs, required this.topSearch});

  /// Home, Search, Downloads, Settings.
  final List<Widget> tabs;

  /// Search box for the top bar of wide windows.
  final Widget topSearch;

  @override
  ConsumerState<ShellFrame> createState() => _ShellFrameState();
}

class _ShellFrameState extends ConsumerState<ShellFrame> {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _pages = _PageStack();
  late final ShellNav _nav = ref.read(shellNavProvider);
  late final List<NavigatorObserver> _observers = [_nav.observer, _pages];

  // Of the last build, for the key and button handlers.
  Chrome _chrome = Chrome.compact;
  double _contentWidth = 0;

  @override
  void initState() {
    super.initState();
    _nav.route.addListener(_changed);
    _pages.route.addListener(_changed);
  }

  @override
  void dispose() {
    _nav.route.removeListener(_changed);
    _pages.route.removeListener(_changed);
    _pages.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  bool get _fullscreen => ref.read(shellFullscreenProvider);
  bool get _onTitle => _pages.route.value.top == titleRouteName;

  /// There is no guide to collapse: the menu button opens the drawer.
  bool get _drawerMenu => _chrome == Chrome.rail || _onTitle;

  bool _closeDrawer() {
    final s = _scaffold.currentState;
    if (s == null || !s.isDrawerOpen) return false;
    s.closeDrawer();
    return true;
  }

  void _goTab(int tab) {
    _closeDrawer();
    _nav.goTab(tab);
  }

  void _openCategory(Category c) {
    _goTab(tabHome);
    pickHomeChip(ref, categoryId: c.id);
  }

  void _menu() {
    if (_drawerMenu) {
      if (!_closeDrawer()) _scaffold.currentState?.openDrawer();
    } else {
      final collapsed = ref.read(uiPrefsProvider).guideCollapsed;
      ref.read(uiPrefsProvider.notifier).setGuideCollapsed(!collapsed);
    }
  }

  /// Back by arrow, Alt+Left or mouse. False: nothing to go back from.
  bool _back() {
    if (_closeDrawer()) return true;
    if (!_fullscreen && !(_nav.content.currentState?.canPop() ?? false)) {
      return false;
    }
    _nav.back();
    return true;
  }

  /// Android back while the content can handle it, or the chrome holds it: the
  /// drawer first, then whatever the chrome has open, else the page (which may
  /// veto, e.g. to leave fullscreen).
  void _systemBack() {
    if (_closeDrawer()) return;
    final chrome = _nav.chromeBack;
    if (chrome != null) return chrome();
    unawaited(_nav.content.currentState?.maybePop());
  }

  /// Menus, dialogs and a focused field handle Esc before it gets here. Then:
  /// the drawer, fullscreen, theater, back.
  bool _escape() {
    if (_closeDrawer()) return true;
    if (_fullscreen) return _back();
    if (_onTitle &&
        _contentWidth >= Dim.twoColumn &&
        ref.read(uiPrefsProvider).theater) {
      ref.read(uiPrefsProvider.notifier).setTheater(false);
      return true;
    }
    return _back();
  }

  bool _focusSearch() {
    if (_fullscreen) return false;
    _closeDrawer();
    // Compact windows have no top bar: the box is on the Search tab.
    if (_chrome == Chrome.compact) _nav.goTab(tabSearch);
    // After the next frame: a tab still hidden cannot take the focus.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) ref.read(searchFocusProvider.notifier).request();
      })
      ..ensureVisualUpdate();
    return true;
  }

  bool _onKey(ShellKey key) {
    switch (key) {
      case ShellKey.search:
        return _focusSearch();
      case ShellKey.guide:
        if (_chrome == Chrome.compact || _fullscreen) return false;
        _menu();
      case ShellKey.help:
        unawaited(showShortcutHelp(context));
      case ShellKey.refresh:
        unawaited(refreshLibrary(context, ref));
      case ShellKey.back:
        return _back();
      case ShellKey.escape:
        return _escape();
      case ShellKey.homeTab ||
          ShellKey.searchTab ||
          ShellKey.downloadsTab ||
          ShellKey.settingsTab:
        _goTab(key.tab!);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final short = size.height < _shortWindow;
    final barHeight = short ? Dim.shortTopBar : Dim.topBar;
    final chrome = _chrome = chromeOf(context);
    final compact = chrome == Chrome.compact;
    final pointer = isPointer(context);
    final fullscreen = ref.watch(shellFullscreenProvider);
    final collapsed = ref.watch(
      uiPrefsProvider.select((p) => p.guideCollapsed),
    );
    final page = _pages.route.value;
    final onTitle = page.top == titleRouteName;
    final topBar = !compact && !fullscreen;
    final side = topBar && !onTitle;
    final guide = chrome == Chrome.guide && !collapsed;
    _contentWidth = size.width - MediaQuery.paddingOf(context).horizontal;

    // The window grew, a page was left or video went fullscreen under it.
    final drawerWanted = topBar && (chrome == Chrome.rail || onTitle);
    if (!drawerWanted && (_scaffold.currentState?.isDrawerOpen ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeDrawer();
      });
    }

    return ShellInput(
      onKey: _onKey,
      onMouseBack: _back,
      child: Scaffold(
        key: _scaffold,
        // Present at every size: one removed while open comes back open.
        drawer: ShellDrawer(
          headerHeight: barHeight,
          onClose: _closeDrawer,
          onTab: _goTab,
          onCategory: _openCategory,
        ),
        drawerEnableOpenDragGesture: false,
        // The keyboard covers the bottom of the window: only the page that
        // has a text field moves for it, never the tabs (see [_TabStack]).
        resizeToAvoidBottomInset: false,
        body: IndexEvents(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact windows build no wide chrome: only one search box may
              // be mounted.
              if (compact)
                const SizedBox.shrink()
              else
                _Hideable(
                  hidden: !topBar,
                  child: TopBar(
                    key: const Key('shell-top'),
                    height: barHeight,
                    menuTooltip: chrome == Chrome.rail || onTitle
                        ? 'Open guide (Ctrl+B)'
                        : collapsed
                        ? 'Expand guide (Ctrl+B)'
                        : 'Collapse guide (Ctrl+B)',
                    onMenu: _menu,
                    onBack: _nav.route.value.canPop ? _back : null,
                    onHome: () => _goTab(tabHome),
                    search: widget.topSearch,
                    showCount: chrome == Chrome.guide,
                    // Touch pulls to refresh; a title page refreshes itself.
                    onRefresh: pointer && !onTitle
                        ? () => unawaited(refreshLibrary(context, ref))
                        : null,
                  ),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (compact)
                      const SizedBox.shrink()
                    else
                      _Hideable(
                        hidden: !side,
                        // The top bar already cleared the top inset.
                        child: _ClearedInsets(
                          top: true,
                          left: false,
                          child: guide
                              ? SideGuide(
                                  key: const Key('shell-guide'),
                                  onTab: _goTab,
                                  onCategory: _openCategory,
                                )
                              : SideRail(
                                  key: const Key('shell-rail'),
                                  onTab: _goTab,
                                ),
                        ),
                      ),
                    Expanded(
                      child: _content(context, topBar: topBar, side: side),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: compact && !fullscreen && !page.pushed
            ? _BottomBar(height: short ? _shortBottomBar : null, onTab: _goTab)
            : null,
      ),
    );
  }

  /// The content navigator. The window size stays as it is; only the insets
  /// the chrome has already cleared are removed.
  Widget _content(
    BuildContext context, {
    required bool topBar,
    required bool side,
  }) => _ClearedInsets(
    top: topBar,
    left: side,
    // Built here, not under the insets: they change on every frame of the
    // soft keyboard's animation, and the navigator must not follow.
    // A semantics boundary: the first route's barrier would otherwise hide
    // the top bar and the side navigation from screen readers.
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      child: NavigatorPopHandler<Object?>(
        onPopWithResult: (_) => _systemBack(),
        child: _Tabs(
          tabs: widget.tabs,
          child: Theme(
            data: _withoutPredictiveBack(Theme.of(context)),
            child: Navigator(
              key: _nav.content,
              observers: _observers,
              onGenerateRoute: (settings) => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const _TabStack(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Takes the insets that the chrome already clears off [child]. Only this
/// widget follows the window's insets; [child] is the same instance each time.
class _ClearedInsets extends StatelessWidget {
  const _ClearedInsets({
    required this.top,
    required this.left,
    required this.child,
  });
  final bool top, left;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.removePadding(
    context: context,
    removeTop: top,
    removeLeft: left,
    child: child,
  );
}

/// The theme for pages inside the shell. Android's predictive back transition
/// lets every page that is current in its own navigator claim the swipe, and a
/// page here stays current under a sheet, dialog or player on the root
/// navigator: it would be popped instead of what covers it. With an ordinary
/// transition the swipe arrives as a normal back, which goes to the right one.
ThemeData _withoutPredictiveBack(ThemeData theme) => theme.copyWith(
  pageTransitionsTheme: PageTransitionsTheme(
    builders: {
      ...theme.pageTransitionsTheme.builders,
      TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
    },
  ),
);

/// Chrome that can be hidden: it then takes no space, focus or frames, but
/// keeps its state.
class _Hideable extends StatelessWidget {
  const _Hideable({required this.hidden, required this.child});
  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: hidden,
    child: TickerMode(
      enabled: !hidden,
      child: ExcludeFocus(excluding: hidden, child: child),
    ),
  );
}

class _BottomBar extends ConsumerWidget {
  const _BottomBar({required this.height, required this.onTab});
  final double? height;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.tokens.border)),
    ),
    child: NavigationBar(
      height: height,
      selectedIndex: ref.watch(navIndexProvider),
      onDestinationSelected: onTab,
      destinations: [
        for (final (i, d) in shellDestinations.indexed)
          NavigationDestination(icon: TabIcon(i), label: d.label),
      ],
    ),
  );
}

/// Hands the tabs to the content navigator's first route.
class _Tabs extends InheritedWidget {
  const _Tabs({required this.tabs, required super.child});
  final List<Widget> tabs;

  @override
  bool updateShouldNotify(_Tabs old) => old.tabs != tabs;
}

/// Tabs with a text field that has to stay above the soft keyboard when they
/// are shown beside the rail or guide (on compact windows their pages are
/// pushed over the tabs instead).
const _keyboardTabs = {tabSettings};

class _TabStack extends ConsumerWidget {
  const _TabStack();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(navIndexProvider);
    final wide = chromeOf(context) != Chrome.compact;
    final tabs = context.dependOnInheritedWidgetOfExactType<_Tabs>()!.tabs;
    return IndexedStack(
      index: index,
      children: [
        for (var i = 0; i < tabs.length; i++)
          _KeyboardFree(
            free: !(wide && i == index && _keyboardTabs.contains(i)),
            child: tabs[i],
          ),
      ],
    );
  }
}

/// The tabs do not move for the soft keyboard. The search box is at the top of
/// its tab and the keyboard only covers the foot of the results. A tab sees the
/// window as it is with the keyboard away, so what changes on every frame of
/// the keyboard's animation (the insets, and the system bars they cover)
/// rebuilds and lays out nothing in it, a hidden tab included ([IndexedStack]
/// lays out all of them). Pages pushed over the tabs keep the insets: they
/// cover the bottom bar, and a Scaffold there makes room for the keyboard.
class _KeyboardFree extends StatefulWidget {
  const _KeyboardFree({required this.free, required this.child});

  /// False: the tab has a text field of its own and sees the window as it is.
  final bool free;
  final Widget child;

  @override
  State<_KeyboardFree> createState() => _KeyboardFreeState();
}

class _KeyboardFreeState extends State<_KeyboardFree> {
  /// The bottom padding as it was when the keyboard last was away.
  double? _padding, _viewPadding;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    var data = media;
    if (widget.free) {
      if (media.viewInsets.bottom == 0) {
        _padding = media.padding.bottom;
        _viewPadding = media.viewPadding.bottom;
      }
      data = media.copyWith(
        viewInsets: media.viewInsets.copyWith(bottom: 0),
        padding: media.padding.copyWith(bottom: _padding),
        viewPadding: media.viewPadding.copyWith(bottom: _viewPadding),
      );
    }
    // Always a MediaQuery, so that the tab keeps its state when this changes.
    return MediaQuery(data: data, child: widget.child);
  }
}

/// The page routes on the content navigator. Popups pushed there (a dropdown,
/// a menu) do not count, so they never move the chrome.
class _PageStack extends NavigatorObserver {
  final _pages = <Route<dynamic>>[];
  var _scheduled = false, _disposed = false;

  /// Whether a page covers the tabs, and the topmost page's name.
  final route = ValueNotifier<({bool pushed, String? top})>((
    pushed: false,
    top: null,
  ));

  void dispose() {
    _disposed = true;
    route.dispose();
  }

  /// Deferred: observers also run while the tree is building or locked.
  void _sync() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (_disposed) return;
      route.value = (
        pushed: _pages.length > 1,
        top: _pages.lastOrNull?.settings.name,
      );
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _pages.add(route);
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _pages.remove(route);
    _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _pages.remove(route);
    _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    var at = _pages.indexWhere((r) => r == oldRoute);
    if (at >= 0) {
      _pages.removeAt(at);
    } else {
      at = _pages.length;
    }
    if (newRoute is PageRoute) _pages.insert(at, newRoute);
    _sync();
  }
}
