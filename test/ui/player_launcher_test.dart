import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/crawler/listing_client.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/player_launcher.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/shell/shell_nav.dart' show titleRouteName;
import 'package:watchdog/features/title/ui/title_screen.dart';

import '../adaptive/watch_harness.dart' as w;
import '../player/player_fakes.dart';
import 'fakes.dart';

class _Obs extends NavigatorObserver {
  final pushed = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previous) =>
      pushed.add(route);
}

/// Files appear only once [loaded]; every read is logged in [log].
class _LazyRepo extends FakeRepository {
  _LazyRepo(this.log);
  final List<String> log;
  bool loaded = false;

  @override
  Future<List<SeasonEpisodes>> seasons(int titleId) async {
    log.add('seasons:$loaded');
    if (!loaded) return const [];
    return [
      SeasonEpisodes(
        season: Season(id: 1, titleId: titleId, number: 1, label: 'Season 1'),
        files: [mkFile(51, titleId, 'e1.mkv', seasonId: 1)],
      ),
    ];
  }

  @override
  Future<List<MediaFile>> titleFiles(int titleId) async {
    log.add('files:$loaded');
    return loaded ? [mkFile(11, titleId, 'm.mkv')] : const [];
  }
}

Future<(BuildContext, _Obs)> host(WidgetTester t) async {
  late BuildContext ctx;
  final obs = _Obs();
  await t.pumpWidget(
    MaterialApp(
      navigatorObservers: [obs],
      home: Builder(
        builder: (c) {
          ctx = c;
          return const SizedBox();
        },
      ),
    ),
  );
  obs.pushed.clear();
  return (ctx, obs);
}

void main() {
  testWidgets('openEpisode waits for the files before reading the season', (
    t,
  ) async {
    final (ctx, obs) = await host(t);
    final log = <String>[];
    final repo = _LazyRepo(log);
    final gate = Completer<void>();
    // Not awaited: it completes only when the player route is popped. No
    // frame is pumped afterwards, so the (media_kit) screen never builds.
    unawaited(
      PlayerLauncher.openEpisode(
        ctx,
        repo,
        titleId: 5,
        fileId: 51,
        ensureLoaded: (id) async {
          log.add('ensure:$id');
          await gate.future;
          repo.loaded = true;
        },
      ),
    );
    await t.idle();
    expect(log, ['ensure:5'], reason: 'nothing read before the load');
    expect(obs.pushed, isEmpty);
    gate.complete();
    await t.idle();
    expect(log, ['ensure:5', 'seasons:true']);
    expect(obs.pushed, hasLength(1), reason: 'playback started');
    // A title page, named so that the shell can tell.
    expect(obs.pushed.single.settings.name, titleRouteName);
  });

  testWidgets('openSeason waits too', (t) async {
    final (ctx, obs) = await host(t);
    final log = <String>[];
    final repo = _LazyRepo(log);
    unawaited(
      PlayerLauncher.openSeason(
        ctx,
        repo,
        titleId: 5,
        seasonId: 1,
        ensureLoaded: (_) async {
          log.add('ensure');
          repo.loaded = true;
        },
      ),
    );
    await t.idle();
    expect(log, ['ensure', 'seasons:true']);
    expect(obs.pushed, hasLength(1));
  });

  testWidgets('openTitle (movie) loads, then plays the first file', (t) async {
    final (ctx, obs) = await host(t);
    final log = <String>[];
    final repo = _LazyRepo(log);
    unawaited(
      PlayerLauncher.openTitle(
        ctx,
        repo,
        title: mkTitle(1, 'Film'),
        ensureLoaded: (_) async {
          log.add('ensure');
          repo.loaded = true;
        },
      ),
    );
    await t.idle();
    expect(log, ['ensure', 'files:true']);
    expect(obs.pushed, hasLength(1));
  });

  testWidgets('a failing load propagates; nothing is read or pushed', (
    t,
  ) async {
    final (ctx, obs) = await host(t);
    final log = <String>[];
    final err = FetchException(
      Uri.parse('http://h/'),
      FetchFailure.connect,
      'no route',
    );
    await expectLater(
      PlayerLauncher.openEpisode(
        ctx,
        _LazyRepo(log),
        titleId: 5,
        fileId: 51,
        ensureLoaded: (_) async => throw err,
      ),
      throwsA(same(err)),
    );
    expect(log, isEmpty);
    expect(obs.pushed, isEmpty);
  });

  testWidgets('without ensureLoaded it reads straight away (old behaviour)', (
    t,
  ) async {
    final (ctx, obs) = await host(t);
    final log = <String>[];
    final repo = _LazyRepo(log)..loaded = true;
    unawaited(PlayerLauncher.openEpisode(ctx, repo, titleId: 5, fileId: 51));
    await t.idle();
    expect(log, ['seasons:true']);
    expect(obs.pushed, hasLength(1));
  });

  testWidgets('empty after the load -> false, no route', (t) async {
    final (ctx, obs) = await host(t);
    final repo = _LazyRepo([]);
    final ok = await PlayerLauncher.openEpisode(
      ctx,
      repo,
      titleId: 5,
      fileId: 51,
      ensureLoaded: (_) async {}, // stays empty
    );
    expect(ok, isFalse);
    expect(obs.pushed, isEmpty);
  });

  group('openPlaylist', () {
    Playlist one(int titleId, {int id = 1}) => PlaylistBuilder.single(
      mkFile(titleId * 10 + id, titleId, 'f$titleId$id.mkv'),
    );

    testWidgets('pushes on the nearest navigator, not the root one', (t) async {
      late BuildContext inner;
      final root = _Obs();
      final nested = _Obs();
      final players = FakeInlinePlayers();
      final repo = w.libraryRepo();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...testOverrides(repo, FakePlatform()),
            inlinePlayerBuilderProvider.overrideWithValue(players.builder),
          ],
          child: MaterialApp(
            theme: buildTheme(claudeDark),
            navigatorObservers: [root],
            home: Navigator(
              observers: [nested],
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (c) {
                  inner = c;
                  return const Scaffold(body: Text('tab'));
                },
              ),
            ),
          ),
        ),
      );
      root.pushed.clear();
      nested.pushed.clear();
      unawaited(PlayerLauncher.openPlaylist(inner, one(1)));
      await t.pumpAndSettle();
      expect(root.pushed, isEmpty, reason: 'the root navigator is not used');
      expect(nested.pushed, hasLength(1));
      expect(nested.pushed.single.settings.name, titleRouteName);
      expect(find.byType(TitleScreen), findsOneWidget);
      expect(players.created, 1, reason: 'a pushed page plays at once');
      expect(players.control!.loads.single.current.titleId, 1);
    });

    testWidgets('files that belong to no title get the local page', (t) async {
      final rig = await w.pumpWatch(t);
      final local = Playlist([
        for (var i = 1; i <= 2; i++)
          MediaFile(
            id: -i,
            titleId: -1,
            name: 'd$i.mkv',
            url: '/data/d$i.mkv',
            ext: 'mkv',
            playable: true,
          ),
      ]);
      await rig.launch(local);
      await t.pumpAndSettle();
      // The open page of another title was replaced by the queue's page.
      expect(rig.pages, 1);
      expect(find.byKey(const Key('queue')), findsOneWidget);
      expect(rig.players.control!.loads.single.length, 2);
    });

    testWidgets('the page of the title plays it in place', (t) async {
      final rig = await w.pumpWatch(t);
      // From a widget inside the page, and from the navigator's own context.
      final inside = t.element(find.byType(Scaffold).first);
      await PlayerLauncher.openPlaylist(inside, one(1));
      await t.pumpAndSettle();
      expect(rig.pages, 1);
      expect(rig.players.created, 1);
      await PlayerLauncher.openPlaylist(rig.navContext, one(1, id: 2));
      await t.pumpAndSettle();
      expect(rig.pages, 1);
      expect(rig.players.created, 1);
      expect(rig.players.control!.loads.map((p) => p.current.id), [11, 12]);
    });

    testWidgets('another title replaces the page, after its player closes', (
      t,
    ) async {
      final gate = Completer<void>();
      final players = FakeInlinePlayers()..closeGate = gate;
      final rig = await w.pumpWatch(
        t,
        players: players,
        autoplay: w.playlistOf(1),
      );
      players.closeGate = null;
      unawaited(PlayerLauncher.openPlaylist(rig.navContext, one(2)));
      await t.pump(const Duration(milliseconds: 300));
      expect(players.controls.single.closes, 1);
      expect(rig.titleId, 1, reason: 'not yet');
      gate.complete();
      await t.pumpAndSettle();
      expect(rig.titleId, 2);
      expect(rig.pages, 1);
      expect(players.control!.loads.single.current.titleId, 2);
    });

    testWidgets('the title argument names the page when the queue cannot', (
      t,
    ) async {
      final rig = await w.pumpWatch(t, below: true);
      final detached = PlaylistBuilder.single(mkFile(21, 0, 'x.mkv'));
      await PlayerLauncher.openPlaylist(
        rig.navContext,
        detached,
        title: mkTitle(2, 'Film number 2', year: 2020),
      );
      await t.pumpAndSettle();
      expect(rig.titleId, 2);
    });
  });
}
