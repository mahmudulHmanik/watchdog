/// "More like this": the pure ranking, what the provider reads, and the rail
/// and grid on the title page.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart';
import 'package:watchdog/features/title/related_providers.dart';
import 'package:watchdog/features/title/ui/related.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';
import 'package:watchdog/tmdb/tmdb_models.dart';

import '../player/player_fakes.dart';
import '../ui/fakes.dart';
import 'harness.dart';
import 'watch_harness.dart';

MediaTitle movie(int id, int? year) => mkTitle(id, 'Movie $id', year: year);

List<int> ids(List<MediaTitle> l) => [for (final t in l) t.id];

TmdbInfo info(int id, List<int> genres) => TmdbInfo(
  titleId: id,
  status: TmdbStatus.matched,
  fetchedAt: DateTime(2024),
  genres: [for (final g in genres) TmdbGenre(g, 'G$g')],
);

void main() {
  _ranking();
  _provider();
  _ui();
}

// -------------------------------------------------------------- the ranking

void _ranking() {
  group('rankRelated', () {
    final self = movie(1, 2020);

    test('drops itself, duplicates and years more than five away', () {
      final out = rankRelated(self, [
        [
          movie(1, 2020),
          movie(2, 2021),
          movie(2, 2021),
          movie(3, 2026),
          movie(4, 2014),
          movie(5, null),
          movie(6, 2025),
        ],
      ], seed: 7);
      expect(ids(out).toSet(), {2, 6});
      expect(ids(out).where((i) => i == 2), hasLength(1));
    });

    test('a title without a year takes any year', () {
      final out = rankRelated(movie(1, null), [
        [movie(2, 1950), movie(3, null), movie(4, 2030)],
      ], seed: 1);
      expect(ids(out).toSet(), {2, 3, 4});
    });

    test('more shared genres first, then the nearer year', () {
      final a = movie(2, 2024); // in both pools, far
      final b = movie(3, 2020); // in one pool, same year
      final c = movie(4, 2021); // in one pool, near
      final out = rankRelated(self, [
        [b, c, a],
        [a],
      ], seed: 3);
      expect(ids(out), [2, 3, 4]);
    });

    test('the same pools give the same order every time', () {
      final pool = [for (var i = 2; i < 40; i++) movie(i, 2020)];
      final a = rankRelated(self, [pool], seed: 11);
      final b = rankRelated(self, [pool.reversed.toList()], seed: 11);
      expect(ids(a), ids(b), reason: 'input order does not matter');
      final again = rankRelated(self, [pool], seed: 11);
      expect(ids(again), ids(a));
    });

    test('the seed shuffles ties, and only ties', () {
      final pool = [for (var i = 2; i < 40; i++) movie(i, 2020)];
      final a = rankRelated(self, [pool], seed: 1, max: 100);
      final b = rankRelated(self, [pool], seed: 2, max: 100);
      expect(ids(a), isNot(ids(b)));
      expect(ids(a).toSet(), ids(b).toSet());
      // A nearer year still wins over any seed.
      final near = movie(100, 2020);
      final far = movie(101, 2024);
      for (var s = 0; s < 20; s++) {
        expect(
          ids(
            rankRelated(self, [
              [far, near],
            ], seed: s),
          ),
          [100, 101],
        );
      }
    });

    test('at most max, and nothing from nothing', () {
      final pool = [for (var i = 2; i < 100; i++) movie(i, 2020)];
      expect(rankRelated(self, [pool], seed: 1), hasLength(relatedMax));
      expect(rankRelated(self, [pool], seed: 1, max: 5), hasLength(5));
      expect(rankRelated(self, const []), isEmpty);
      expect(rankRelated(self, [const []]), isEmpty);
    });

    test('without a seed it comes from the id: stable per title', () {
      final pool = [for (var i = 2; i < 30; i++) movie(i, 2020)];
      expect(ids(rankRelated(self, [pool])), ids(rankRelated(self, [pool])));
      expect(
        ids(rankRelated(movie(9, 2020), [pool])),
        isNot(ids(rankRelated(self, [pool]))),
        reason: 'another title shows another mix',
      );
    });
  });

  group('mix32 and relatedOffset', () {
    test('stable, 32-bit, and spread', () {
      expect(mix32(1, 2), mix32(1, 2));
      expect(mix32(1, 2), isNot(mix32(2, 1)));
      final seen = {for (var i = 0; i < 500; i++) mix32(i, 0)};
      expect(seen.length, 500);
      for (final v in seen) {
        expect(v, inInclusiveRange(0, 0xFFFFFFFF));
      }
    });

    test('the window never leaves the pool', () {
      for (final total in [0, 1, 39, 40, 41, 100, 5000]) {
        for (var seed = 0; seed < 300; seed++) {
          final o = relatedOffset(mix32(seed, 1), total);
          expect(o, greaterThanOrEqualTo(0));
          if (total > relatedPool) {
            expect(o + relatedPool, lessThanOrEqualTo(total));
          } else {
            expect(o, 0);
          }
        }
      }
    });
  });
}

// -------------------------------------------------------------- the provider

void _provider() {
  ProviderContainer containerFor(FakeRepository repo) {
    final c = ProviderContainer(
      overrides: [repositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<List<MediaTitle>> related(ProviderContainer c, int id) =>
      c.read(relatedTitlesProvider(id).future);

  test('same kind, near years, never itself; the category stands in', () async {
    final repo = FakeRepository(
      titles: [
        movie(1, 2020),
        movie(2, 2021),
        movie(3, 2010),
        mkTitle(4, 'Series', kind: TitleKind.series, year: 2020),
        mkTitle(5, 'Elsewhere', categoryId: 2, year: 2020),
        movie(6, 2018),
      ],
    );
    final out = await related(containerFor(repo), 1);
    expect(ids(out).toSet(), {2, 6});
  });

  test('a title that is not there has none', () async {
    final out = await related(containerFor(FakeRepository()), 99);
    expect(out, isEmpty);
  });

  test('TMDB genres make the pools: shared genres rank first', () async {
    final repo = FakeRepository(
      titles: [for (var i = 1; i <= 6; i++) movie(i, 2020)],
    );
    repo.tmdbData[1] = info(1, [18, 28]);
    repo.tmdbData[2] = info(2, [18]);
    repo.tmdbData[3] = info(3, [28, 18]);
    repo.tmdbData[4] = info(4, [35]); // no genre in common
    repo.tmdbData[5] = info(5, [28]);
    final out = await related(containerFor(repo), 1);
    expect(ids(out).first, 3, reason: 'both genres');
    expect(ids(out).toSet(), {2, 3, 5});
  });

  test('unmatched TMDB data is no data: the category stands in', () async {
    final repo = FakeRepository(
      titles: [for (var i = 1; i <= 4; i++) movie(i, 2020)],
    );
    repo.tmdbData[1] = TmdbInfo(
      titleId: 1,
      status: TmdbStatus.unmatched,
      fetchedAt: DateTime(2024),
    );
    final out = await related(containerFor(repo), 1);
    expect(ids(out).toSet(), {2, 3, 4});
  });

  test('the same library gives the same rail, run after run', () async {
    final repo = FakeRepository(
      titles: [for (var i = 1; i <= 120; i++) movie(i, 2020 + i % 3)],
    );
    final a = await related(containerFor(repo), 7);
    final b = await related(containerFor(repo), 7);
    expect(ids(a), ids(b));
    expect(a, hasLength(relatedMax));
    expect(ids(a), isNot(ids(await related(containerFor(repo), 8))));
  });
}

// ------------------------------------------------------------------- the UI

void _ui() {
  const tall = Size(600, 1800);
  final cards = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('related-'),
  );

  for (final palette in allPalettes) {
    testWidgets('a series ends in a rail (${palette.id})', (t) async {
      await pumpWatch(t, size: tall, titleId: 5, palette: palette);
      expect(find.byKey(const Key('related')), findsOneWidget);
      expect(find.text('More like this'), findsOneWidget);
      expect(find.byType(RelatedRail), findsOneWidget);
      expect(find.byType(RelatedGrid), findsNothing);
      expect(cards, findsNWidgets(2), reason: 'the other two series');
      expect(t.takeException(), isNull);
    });

    testWidgets('a movie with a mouse has a grid beside it (${palette.id})', (
      t,
    ) async {
      await pumpWatch(t, size: const Size(1280, 900), palette: palette);
      expect(find.byType(RelatedGrid), findsOneWidget);
      expect(find.byType(RelatedRail), findsNothing);
      expect(find.text('More like this'), findsOneWidget);
      expect(cards, findsWidgets);
      expect(t.takeException(), isNull);
    }, variant: pointer);

    testWidgets(
      'a series with a mouse keeps the rail under the actions (${palette.id})',
      (t) async {
        await pumpWatch(
          t,
          size: const Size(1280, 900),
          titleId: 5,
          palette: palette,
        );
        expect(find.byType(RelatedRail), findsOneWidget);
        expect(find.byType(RelatedGrid), findsNothing);
        expect(t.takeException(), isNull);
      },
      variant: pointer,
    );
  }

  testWidgets('a library of one shows no heading at all', (t) async {
    final repo = FakeRepository(
      titles: [film],
      files: libraryFiles().where((f) => f.titleId == 1).toList(),
    );
    await pumpWatch(t, size: tall, repo: repo);
    expect(find.byKey(const Key('related')), findsNothing);
    expect(find.text('More like this'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a card replaces the page, and the old player is closed first', (
    t,
  ) async {
    final gate = Completer<void>();
    final players = FakeInlinePlayers()..closeGate = gate;
    final rig = await pumpWatch(
      t,
      size: tall,
      titleId: 5,
      players: players,
      autoplay: playlistOf(5),
    );
    players.closeGate = null;
    final old = players.control!;
    await t.tap(find.byKey(const ValueKey('related-10')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(old.closes, 1);
    expect(rig.titleId, 5, reason: 'the old page waits for the close');
    gate.complete();
    await t.pumpAndSettle();
    expect(rig.titleId, 10);
    expect(rig.pages, 1, reason: 'replaced, not stacked');
    expect(players.created, 1, reason: 'the new page is a preview');
    expect(players.disposed, 1);
    expect(previewPlay, findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a card of a page that never played replaces it too', (t) async {
    final rig = await pumpWatch(t, size: tall, titleId: 5, below: true);
    await t.tap(find.byKey(const ValueKey('related-11')));
    await t.pumpAndSettle();
    expect(rig.titleId, 11);
    expect(rig.pages, 1);
    // One back goes to what was under the first page.
    unawaited(rig.navigator.maybePop());
    await t.pumpAndSettle();
    expect(find.text('base page'), findsOneWidget);
  });

  testWidgets('opening the title that is open does nothing', (t) async {
    final rig = await pumpWatch(
      t,
      size: tall,
      below: true,
      autoplay: playlistOf(1),
    );
    openTitle(rig.navContext, film);
    await t.pumpAndSettle();
    expect(rig.pages, 1);
    expect(rig.players.created, 1);
    expect(rig.players.disposed, 0);
    expect(find.byType(TitleScreen), findsOneWidget);
  });
}
