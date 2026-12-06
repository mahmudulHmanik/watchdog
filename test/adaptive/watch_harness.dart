/// The title / watch page under test: a small library, fake players and a fake
/// window, so nothing here loads media_kit or touches the network.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/player_launcher.dart';
import 'package:watchdog/features/player/system_ui.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/shell/shell_frame.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/features/title/ui/title_host.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';
import 'package:watchdog/platform/platform_api.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';
import 'package:watchdog/tmdb/tmdb_settings.dart';

import '../player/player_fakes.dart';
import '../ui/fakes.dart';
import 'harness.dart';
import 'shell_harness.dart';

MediaFile ep(int id, int titleId, int season, int n, {int? end}) => MediaFile(
  id: id,
  titleId: titleId,
  seasonId: season,
  name: 'Some.Show.S0${season}E0$n.mkv',
  url: 'http://h/$titleId/$id',
  ext: 'mkv',
  playable: true,
  episode: n,
  episodeEnd: end,
);

/// Movies 1-4 and 6-9 (2020-2024, one category), a series 5 and series 10, 11.
final film = mkTitle(1, 'The Film', year: 2020);
final show = mkTitle(5, 'Some Show', kind: TitleKind.series, year: 2021);

List<MediaTitle> library() => [
  film,
  for (var i = 2; i <= 9; i++)
    if (i != 5) mkTitle(i, 'Film number $i', year: 2018 + i % 5),
  show,
  mkTitle(10, 'Other Show', kind: TitleKind.series, year: 2020),
  mkTitle(11, 'Third Show', kind: TitleKind.series, year: 2022),
];

/// Two files for the movie, one for each other movie.
List<MediaFile> libraryFiles() => [
  mkFile(11, 1, 'The.Film.2020.1080p.mkv', sizeKb: 3000000),
  mkFile(12, 1, 'The.Film.2020.720p.mkv', sizeKb: 1500000),
  for (var i = 2; i <= 9; i++)
    if (i != 5) mkFile(i * 10 + 1, i, 'Film.number.$i.mkv'),
];

/// Season 1 (E01-E04) and season 2 (E01-E03) of [show].
List<SeasonEpisodes> showSeasons() => [
  SeasonEpisodes(
    season: const Season(id: 1, titleId: 5, number: 1, label: 'Season 1'),
    files: [for (var n = 1; n <= 4; n++) ep(50 + n, 5, 1, n)],
  ),
  SeasonEpisodes(
    season: const Season(id: 2, titleId: 5, number: 2, label: 'Season 2'),
    files: [for (var n = 1; n <= 3; n++) ep(60 + n, 5, 2, n)],
  ),
];

FakeRepository libraryRepo() => FakeRepository(
  titles: library(),
  files: libraryFiles(),
  seasonList: showSeasons(),
);

/// A `FakePlatform` that notes how many pauses the player had had when the
/// external player was started.
class OrderPlatform extends FakePlatform {
  OrderPlatform(this.pausesNow);
  final int Function() pausesNow;
  final pausesAtOpen = <int>[];

  @override
  Future<void> openExternal(List<ExternalMedia> items) {
    pausesAtOpen.add(pausesNow());
    return super.openExternal(items);
  }
}

/// Everything a test wants to poke at.
class WatchRig {
  WatchRig(
    this.t,
    this.navKey,
    this.players,
    this.ui,
    this.platform,
    this.repo,
  );
  final WidgetTester t;
  final GlobalKey<NavigatorState> navKey;
  final FakeInlinePlayers players;
  final FakePlayerSystemUi ui;
  final FakePlatform platform;
  final FakeRepository repo;
  FakeIndex? index;
  MemoryPlayerSettingsStore? settings;
  MemoryUiPrefsStore? prefs;

  ProviderContainer get container =>
      ProviderScope.containerOf(t.element(find.byType(TitleScreen)));

  /// The navigator the page is on (the shell's content one in a shell).
  NavigatorState get navigator => navKey.currentState!;

  /// A context above every page: what a card's actions hold.
  BuildContext get navContext => navKey.currentContext!;

  bool get fullscreen => container.read(shellFullscreenProvider);

  int get pages => find.byType(TitleScreen).evaluate().length;

  /// Which title the visible page is for.
  int get titleId => t.widget<TitleScreen>(find.byType(TitleScreen)).titleId;

  Future<void> settle() => t.pumpAndSettle();

  /// Asks for [p] through the launcher, like a card or a menu does. [context]
  /// is the navigator's own unless given.
  Future<void> launch(Playlist p, {BuildContext? context, MediaTitle? title}) =>
      PlayerLauncher.openPlaylist(context ?? navContext, p, title: title);
}

class _Base extends StatelessWidget {
  const _Base();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('base page')));
}

List<Override> _overrides(
  WatchRig rig,
  List<Override> extra, {
  String? tmdbKey,
}) => [
  ...testOverrides(
    rig.repo,
    rig.platform,
    null,
    false,
    rig.settings ??= MemoryPlayerSettingsStore(),
  ),
  inlinePlayerBuilderProvider.overrideWithValue(rig.players.builder),
  playerSystemUiProvider.overrideWithValue(rig.ui),
  uiPrefsStoreProvider.overrideWithValue(rig.prefs ??= MemoryUiPrefsStore()),
  tmdbSettingsStoreProvider.overrideWithValue(
    MemoryTmdbSettingsStore(credential: tmdbKey),
  ),
  ...extra,
];

/// The page alone in a window of [size]. [below] puts a base page under it
/// (back, pop). [autoplay] opens it playing, [local] as the page of a queue.
Future<WatchRig> pumpWatch(
  WidgetTester t, {
  Size size = const Size(400, 800),
  double textScale = 1,
  AppPalette palette = claudeDark,
  int titleId = 1,
  Playlist? autoplay,
  Playlist? local,
  bool below = false,
  FakeRepository? repo,
  FakePlatform? platform,
  FakeInlinePlayers? players,
  FakePlayerSystemUi? ui,
  MemoryUiPrefsStore? prefs,
  List<Override> overrides = const [],
  String? tmdbKey,
  bool settle = true,
}) async {
  useView(t, size, textScale: textScale);
  final key = GlobalKey<NavigatorState>();
  final rig = WatchRig(
    t,
    key,
    players ?? FakeInlinePlayers(),
    ui ?? FakePlayerSystemUi(),
    platform ?? FakePlatform(),
    repo ?? libraryRepo(),
  )..prefs = prefs;
  final page = local != null
      ? TitleScreen.local(local)
      : TitleScreen(titleId: titleId, autoplay: autoplay);
  await t.pumpWidget(
    ProviderScope(
      // A fresh scope per call: a test may open several pages in turn.
      key: UniqueKey(),
      overrides: _overrides(rig, overrides, tmdbKey: tmdbKey),
      child: MaterialApp(
        navigatorKey: key,
        theme: buildTheme(palette),
        home: below ? const _Base() : page,
      ),
    ),
  );
  if (below) {
    unawaited(key.currentState!.push(titleRoute(page)));
  }
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
  }
  return rig;
}

/// The page inside the real shell (chrome, back, Esc, F5, tabs). The page is
/// pushed on the shell's content navigator.
Future<WatchRig> pumpShellWatch(
  WidgetTester t, {
  Size size = const Size(400, 800),
  double textScale = 1,
  AppPalette palette = claudeDark,
  int titleId = 1,
  Playlist? autoplay,
  FakeRepository? repo,
  FakeInlinePlayers? players,
  FakePlayerSystemUi? ui,
  List<Override> overrides = const [],
  bool theater = false,
}) async {
  mounts.clear();
  useView(t, size, textScale: textScale);
  final index = FakeIndex(idle);
  final rig = WatchRig(
    t,
    GlobalKey<NavigatorState>(),
    players ?? FakeInlinePlayers(),
    ui ?? FakePlayerSystemUi(),
    FakePlatform(),
    repo ?? libraryRepo(),
  )..index = index;
  rig.prefs = MemoryUiPrefsStore(UiPrefs(theater: theater));
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        ..._overrides(rig, overrides),
        indexServiceProvider.overrideWithValue(index),
      ],
      child: MaterialApp(
        theme: buildTheme(palette),
        home: const ShellFrame(
          tabs: [FakeTab(0), FakeTab(1), FakeTab(2), FakeTab(3)],
          topSearch: FakeSearch(key: Key('top-search')),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  final container = ProviderScope.containerOf(
    t.element(find.byType(ShellFrame)),
  );
  final nav = container.read(shellNavProvider);
  // The shell owns the navigator the pages go on.
  final shellRig = _ShellRig(rig, nav);
  unawaited(
    nav.content.currentState!.push(
      titleRoute(TitleScreen(titleId: titleId, autoplay: autoplay)),
    ),
  );
  await t.pumpAndSettle();
  return shellRig;
}

/// [WatchRig] whose navigator is the shell's content navigator.
class _ShellRig extends WatchRig {
  _ShellRig(WatchRig r, this.nav)
    : super(r.t, r.navKey, r.players, r.ui, r.platform, r.repo) {
    index = r.index;
    settings = r.settings;
    prefs = r.prefs;
  }
  final ShellNav nav;

  @override
  ProviderContainer get container =>
      ProviderScope.containerOf(t.element(find.byType(ShellFrame)));

  @override
  NavigatorState get navigator => nav.content.currentState!;

  @override
  BuildContext get navContext => nav.content.currentContext!;
}

/// The player slot's box (the fake player or the preview, whichever is in).
Rect slotRect(WidgetTester t) {
  final player = find.byKey(const Key('fake-player'));
  return t.getRect(
    player.evaluate().isNotEmpty
        ? player
        : find.byKey(const Key('preview-play')),
  );
}

final previewPlay = find.byKey(const Key('preview-play'));
final fakePlayer = find.byKey(const Key('fake-player'));
final playChip = find.byKey(const Key('title-play'));

/// A playlist of one file of title [id].
Playlist playlistOf(int id, {int file = 1}) => PlaylistBuilder.single(
  mkFile(
    id * 10 + file,
    id,
    id == 1 ? 'The.Film.2020.1080p.mkv' : 'Film.$id.mkv',
  ),
);
