import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/app_info.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/theme_providers.dart';
import 'package:watchdog/core/theme/theme_store.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/format.dart' show formatBytes;
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/player/player_providers.dart';
import 'package:watchdog/features/settings/settings_target.dart';
import 'package:watchdog/features/settings/storage_providers.dart';
import 'package:watchdog/features/settings/tmdb_ui_providers.dart';
import 'package:watchdog/features/update/update_providers.dart';
import 'package:watchdog/tmdb/tmdb_client.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';
import 'package:watchdog/tmdb/tmdb_sync.dart';

import 'about_page.dart';
import 'appearance_page.dart';
import 'library_page.dart';
import 'playback_page.dart';
import 'settings_widgets.dart';
import 'tmdb_page.dart';
import 'updates_page.dart';

/// Width of the list of groups beside a page.
const _listWidth = 280.0;

/// The list and a page fit side by side: the window has side navigation and
/// the content next to it is wide enough.
bool _twoPanes(BuildContext context, double width) =>
    chromeOf(context) != Chrome.compact && width >= Dim.settingsSplit;

/// An open page. Its key keeps the page's state (scroll, typed text, a running
/// update check) while it moves between the pane and a route.
class _Open {
  _Open(this.page, {this.chosen = true});
  final SettingsPage page;

  /// Picked or touched by the user. The page two panes show by default is not:
  /// a window that narrows then shows just the list.
  bool chosen;

  late final Widget view = KeyedSubtree(
    key: GlobalKey(debugLabel: 'settings-${page.name}'),
    child: switch (page) {
      SettingsPage.appearance => const AppearancePage(),
      SettingsPage.playback => const PlaybackPage(),
      SettingsPage.library => const LibraryPage(),
      SettingsPage.tmdb => const TmdbPage(),
      SettingsPage.updates => const UpdatesPage(),
      SettingsPage.about => const AboutPage(),
    },
  );
}

/// A page on a window with no room for two panes.
class _PageRoute extends MaterialPageRoute<void> {
  _PageRoute(this.shown, {required this.instant, required super.builder});

  /// Null once the pane beside the list has taken the page back.
  final ValueNotifier<_Open?> shown;

  /// Put there by a change of layout: it appears without a transition.
  final bool instant;

  /// At its last layout there was room for two panes.
  bool wide = false;

  @override
  Duration get transitionDuration =>
      instant ? Duration.zero : super.transitionDuration;

  @override
  void dispose() {
    super.dispose();
    shown.dispose();
  }
}

class _RoutedPage extends StatelessWidget {
  const _RoutedPage({required this.shown, required this.onLayout});
  final ValueListenable<_Open?> shown;

  /// Called at each layout with whether two panes would fit.
  final ValueChanged<bool> onLayout;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      // A page uncovered again (the licence list closed) has to look anew.
      final current = ModalRoute.isCurrentOf(context) ?? true;
      onLayout(_twoPanes(context, c.maxWidth) && current);
      return ValueListenableBuilder<_Open?>(
        valueListenable: shown,
        builder: (_, open, _) => open?.view ?? const SizedBox.expand(),
      );
    },
  );
}

/// Settings: a list of groups, each with a live summary, and one page per
/// group. With room for two panes the page sits beside the list; otherwise a
/// tap pushes it. A change of window size moves the open page from the one to
/// the other without rebuilding it.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  _Open? _open;

  /// The route that has [_open]; null while it belongs to this tab.
  _PageRoute? _route;

  /// Two panes fitted at the last layout of this tab.
  bool _wide = false;
  bool _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeTarget());
  }

  /// Open the page a deep link asked for (once), after the current frame so
  /// a route being popped by the caller is out of the way.
  void _consumeTarget() {
    if (!mounted) return;
    final page = ref.read(settingsTargetProvider);
    if (page == null) return;
    ref.read(settingsTargetProvider.notifier).clear();
    _select(page);
  }

  /// A tap in the list, or a deep link.
  void _select(SettingsPage page) {
    final open = _open?.page == page ? _open! : _Open(page);
    open.chosen = true;
    final route = _route;
    if (route != null) {
      _open = open;
      route.shown.value = open;
    } else if (_wide) {
      setState(() => _open = open);
    } else {
      _open = open;
      _push(instant: false);
    }
  }

  void _push({required bool instant}) {
    final shown = ValueNotifier<_Open?>(_open);
    late final _PageRoute route;
    route = _PageRoute(
      shown,
      instant: instant,
      builder: (_) => _RoutedPage(
        shown: shown,
        onLayout: (wide) {
          route.wide = wide;
          if (wide) _scheduleSync();
        },
      ),
    );
    setState(() => _route = route);
    Navigator.of(context).push(route);
    route.popped.then((_) {
      // Left by the user (back, or a tab change); not taken back by us. The
      // route keeps drawing its page while it animates away.
      if (!mounted || _route != route) return;
      setState(() {
        _route = null;
        _open = null;
      });
    });
  }

  void _takeBack(_PageRoute route) {
    setState(() {
      _open = route.shown.value;
      _route = null;
    });
    route.shown.value = null;
    route.navigator?.removeRoute(route);
  }

  /// Navigation cannot happen during layout, where a size change is seen.
  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _syncScheduled = false;
        if (mounted) _sync();
      })
      ..ensureVisualUpdate();
  }

  /// Moves the open page to where this layout shows it: beside the list if
  /// there is room, else on a route of its own. Only while Settings is in
  /// view, so a resize never puts a page over another tab.
  void _sync() {
    if (ref.read(navIndexProvider) != tabSettings) return;
    final route = _route;
    final due = route != null ? route.wide : !_wide && (_open?.chosen ?? false);
    // The route the page is on now.
    final ModalRoute<Object?>? from = route ?? ModalRoute.of(context);
    if (!due || from == null || !from.isCurrent || !_settled(from)) return;
    _keepFocus(() => route != null ? _takeBack(route) : _push(instant: true));
  }

  /// Whether nothing is sliding on or off [route]. A page moved during a
  /// transition upsets the semantics tree, so look again when it ends.
  bool _settled(ModalRoute<Object?> route) {
    final own = route.animation, above = route.secondaryAnimation;
    final busy = own != null && !own.isCompleted
        ? own
        : above != null && !above.isDismissed
        ? above
        : null;
    if (busy == null) return true;
    void ended(AnimationStatus s) {
      if (!s.isCompleted && !s.isDismissed) return;
      busy.removeStatusListener(ended);
      if (mounted) _scheduleSync();
    }

    busy.addStatusListener(ended);
    return false;
  }

  /// Moving a page must not take the keyboard from the field or dialog that
  /// has it.
  void _keepFocus(VoidCallback move) {
    final node = FocusManager.instance.primaryFocus;
    move();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = node?.context;
      // Asked for even if it still has it: the new route's own request may
      // not have been applied yet, and the last one wins.
      if (c != null && c.mounted && (ModalRoute.of(c)?.isCurrent ?? false)) {
        node!.requestFocus();
      }
    });
  }

  void _touched() => _open?.chosen = true;

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsTargetProvider, (_, next) {
      if (next != null) {
        WidgetsBinding.instance
          ..addPostFrameCallback((_) => _consumeTarget())
          ..ensureVisualUpdate();
      }
    });
    final inView = ref.watch(navIndexProvider.select((i) => i == tabSettings));
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = _wide = _twoPanes(context, c.maxWidth);
          final current = ModalRoute.isCurrentOf(context) ?? true;
          if (wide && _route == null) {
            _open ??= _Open(SettingsPage.appearance, chosen: false);
          }
          final open = _open;
          // The page is drawn here beside the list or, on a window that has
          // just become narrow, over it until its route is there.
          final here = _route == null && open != null && (wide || open.chosen);
          if (!wide && here && inView && current) _scheduleSync();
          // The same three slots in every layout, so nothing is remounted.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: wide
                    ? _listWidth
                    : here
                    ? 0
                    : c.maxWidth,
                child: wide || !here
                    ? FocusTraversalGroup(
                        child: _GroupList(
                          shown: wide ? open?.page : null,
                          onOpen: _select,
                        ),
                      )
                    : null,
              ),
              SizedBox(
                width: wide ? 1 : 0,
                child: wide
                    ? VerticalDivider(width: 1, color: context.tokens.border)
                    : null,
              ),
              Expanded(
                child: FocusTraversalGroup(
                  child: Listener(
                    onPointerDown: (_) => _touched(),
                    onPointerSignal: (_) => _touched(),
                    onPointerPanZoomStart: (_) => _touched(),
                    child: Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      includeSemantics: false,
                      onFocusChange: (f) {
                        if (f) _touched();
                      },
                      child: here ? open.view : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The six groups, each with a live summary.
class _GroupList extends ConsumerWidget {
  const _GroupList({required this.shown, required this.onOpen});

  /// The page beside the list; null when the list opens pages.
  final SettingsPage? shown;
  final ValueChanged<SettingsPage> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget tile(
      SettingsPage page,
      IconData icon,
      String title,
      String summary,
    ) => SettingsGroupTile(
      key: Key('settings-${page.name}'),
      icon: icon,
      title: title,
      summary: summary,
      selected: shown == null ? null : shown == page,
      onTap: () => onOpen(page),
    );

    return SettingsPageScaffold(
      title: 'Settings',
      children: [
        tile(
          SettingsPage.appearance,
          Icons.palette_outlined,
          'Appearance',
          _appearanceSummary(ref),
        ),
        tile(
          SettingsPage.playback,
          Icons.play_circle_outline,
          'Playback',
          _playbackSummary(ref),
        ),
        tile(
          SettingsPage.library,
          Icons.video_library_outlined,
          'Library',
          _librarySummary(ref),
        ),
        tile(
          SettingsPage.tmdb,
          Icons.movie_filter_outlined,
          'TMDB',
          _tmdbSummary(ref),
        ),
        tile(
          SettingsPage.updates,
          Icons.system_update_alt,
          'Updates',
          _updatesSummary(ref),
        ),
        tile(
          SettingsPage.about,
          Icons.info_outline,
          'About',
          'mhm · Apache-2.0',
        ),
      ],
    );
  }

  String _appearanceSummary(WidgetRef ref) {
    final choice = ref.watch(themeSettingsProvider.select((s) => s.choice));
    final dark = ref.watch(platformBrightnessProvider) == Brightness.dark;
    return switch (choice) {
      ThemeChoice.system => 'System (${dark ? 'dark' : 'light'})',
      ThemeChoice.light => 'Light',
      ThemeChoice.dark => 'Dark',
    };
  }

  String _playbackSummary(WidgetRef ref) {
    final ask = ref.watch(themeSettingsProvider).askExternalPlayer;
    final audio = ref.watch(preferredAudioProvider);
    return '${ask ? 'Ask every time' : 'Last used player'} · '
        '${audio == null ? 'any audio' : preferredAudioLabel(audio)}';
  }

  String _librarySummary(WidgetRef ref) {
    if (ref.watch(indexStateProvider).value?.running ?? false) {
      return 'Indexing…';
    }
    final counts = ref.watch(countsProvider).value;
    if (counts == null || counts.titles == 0) return 'Not indexed';
    final total = ref.watch(storageUsageProvider).value?.totalBytes;
    // File counts are not shown: a skeleton index only knows them for movies
    // until a series is opened.
    return '${counts.titles} titles'
        '${total == null ? '' : ' · ${formatBytes(total)}'}';
  }

  String _tmdbSummary(WidgetRef ref) {
    final cfg = ref.watch(tmdbConfigProvider).value;
    if (cfg?.auth == null) return 'No key';
    final prog = ref.watch(tmdbProgressProvider).value;
    final state = prog?.state ?? TmdbSyncState.idle;
    if (state == TmdbSyncState.error) {
      return prog?.error == TmdbErrorKind.unauthorized
          ? 'Check your key'
          : 'Sync problem';
    }
    if (state == TmdbSyncState.running) return 'Syncing…';
    final lib = ref.watch(tmdbLibraryProgressProvider).value;
    if (lib == null || lib.eligible == 0) return 'Key saved';
    final done = '${lib.matched} of ${lib.eligible} matched';
    return state == TmdbSyncState.paused ? 'Paused · $done' : done;
  }

  String _updatesSummary(WidgetRef ref) {
    final auto = ref.watch(updatePrefsProvider).value?.autoCheck ?? true;
    return 'v$appVersion · check on launch ${auto ? 'on' : 'off'}';
  }
}
