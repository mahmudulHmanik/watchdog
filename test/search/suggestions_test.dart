import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/data/database.dart';
import 'package:watchdog/data/drift_repository.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/search/search_providers.dart';
import 'package:watchdog/features/search/search_suggestions.dart';
import 'package:watchdog/tmdb/tmdb_models.dart';

import 'support.dart';

ProviderContainer boot(
  Repository repo, {
  Duration debounce = Duration.zero,
  bool noRetry = true,
}) => ProviderContainer.test(
  overrides: [
    repositoryProvider.overrideWithValue(repo),
    suggestionDebounceProvider.overrideWithValue(debounce),
    tmdbRefreshIntervalProvider.overrideWithValue(Duration.zero),
  ],
  retry: noRetry ? (_, _) => null : null,
);

Future<SearchSuggestions> fetch(ProviderContainer c, String q) async {
  final sub = c.listen(searchSuggestionsProvider(q), (_, _) {});
  try {
    return await c.read(searchSuggestionsProvider(q).future);
  } finally {
    sub.close();
  }
}

/// First data state of [q] that satisfies [ok]; keeps listening until then.
Future<SearchSuggestions> until(
  ProviderContainer c,
  String q,
  bool Function(SearchSuggestions) ok,
) async {
  final done = Completer<SearchSuggestions>();
  final sub = c.listen(searchSuggestionsProvider(q), (_, v) {
    final s = v.value;
    if (!v.isLoading && s != null && ok(s) && !done.isCompleted) {
      done.complete(s);
    }
  }, fireImmediately: true);
  try {
    return await done.future.timeout(const Duration(seconds: 5));
  } finally {
    sub.close();
  }
}

MediaTitle _title(int id, String name) => MediaTitle(
  id: id,
  categoryId: 1,
  name: name,
  kind: TitleKind.movie,
  folderUrl: 'http://h/$id/',
  addedAt: DateTime(2020),
);

/// Records what reaches the repository; unused members throw.
class Spy implements Repository {
  final searches = <(String, BrowseFilter, int)>[];
  final peopleQueries = <(String, int)>[];
  var progressCalls = 0;
  var titles = [_title(1, 'Dune')];
  var people = const [PersonHit(id: 7, name: 'Dune Actor', titleCount: 1)];
  var matched = 1;
  Object? searchError, progressError;

  /// When set, `search` waits for it.
  Completer<List<MediaTitle>>? gate;

  final _changes = StreamController<void>.broadcast();
  final _tmdb = StreamController<void>.broadcast();
  void change() => _changes.add(null);
  void fireTmdb() => _tmdb.add(null);

  List<String> get searched => [for (final s in searches) s.$1];

  @override
  Stream<void> get changes => _changes.stream;
  @override
  Stream<void> get tmdbChanges => _tmdb.stream;
  @override
  Future<List<MediaTitle>> search(
    String query, {
    BrowseFilter filter = const BrowseFilter(),
    int offset = 0,
    int limit = 50,
  }) async {
    searches.add((query, filter, limit));
    if (searchError != null) throw searchError!;
    return gate?.future ?? Future.value(titles);
  }

  @override
  Future<List<PersonHit>> searchPeople(String query, {int limit = 8}) async {
    peopleQueries.add((query, limit));
    return people;
  }

  @override
  Future<TmdbProgress> tmdbProgress({
    Duration retryUnmatchedAfter = const Duration(days: 30),
  }) async {
    progressCalls++;
    if (progressError != null) throw progressError!;
    return TmdbProgress(eligible: 1, matched: matched);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

TmdbDetails _details(int id, List<(int, String)> cast) => TmdbDetails(
  id: id,
  mediaType: TmdbMediaType.movie,
  title: 't$id',
  cast: [
    for (final (i, p) in cast.indexed)
      TmdbCastMember(personId: p.$1, name: p.$2, order: i),
  ],
);

void main() {
  group('on the real index', () {
    late DriftRepository repo;
    late int en, hi;

    setUp(() async {
      repo = DriftRepository.memory();
      final m = await repo.upsertCategories(const [
        CategoryDraft(
          sourceHost: 'h',
          name: 'English Movies',
          url: 'http://h/en/',
          language: 'English',
        ),
        CategoryDraft(
          sourceHost: 'h',
          name: 'Hindi Movies',
          url: 'http://h/hi/',
          language: 'Hindi',
        ),
      ]);
      en = m['http://h/en/']!;
      hi = m['http://h/hi/']!;
      final all = [...fixtures, ...noise(400)];
      await repo.upsertTitles([
        for (var i = 0; i < all.length; i++)
          draft(i % 2 == 0 ? en : hi, all[i], i),
      ]);
    });
    tearDown(() => repo.close());

    Future<int> idOf(String name) async =>
        (await repo.search(name, limit: 1)).single.id;

    test('titles are the head of the Search screen result list', () async {
      final c = boot(repo);
      for (final q in [
        'dune',
        '  Dune ',
        'spiderman',
        'inceptoin',
        'the dark',
        'st',
        'the',
        'dune 2021',
        'dune 1080p',
        '1990-1999',
        'zzzzqqqq',
      ]) {
        final screen = await repo.search(q.trim(), limit: 50);
        final s = await fetch(c, q);
        expect(
          [for (final t in s.titles) t.id],
          [for (final t in screen.take(suggestionTitleLimit)) t.id],
          reason: q,
        );
        expect(s.people, isEmpty, reason: 'no TMDB data');
      }
      expect((await fetch(c, 'the')).titles, hasLength(suggestionTitleLimit));
      expect((await fetch(c, 'zzzzqqqq')).isEmpty, isTrue);
    });

    test('the search filter applies, and changing it refreshes', () async {
      final c = boot(repo);
      expect((await fetch(c, 'dune')).titles.length, greaterThan(1));
      final sub = c.listen(searchSuggestionsProvider('dune'), (_, _) {});
      c
          .read(searchFilterProvider.notifier)
          .set(const BrowseFilter(kind: TitleKind.series));
      final s = await c.read(searchSuggestionsProvider('dune').future);
      expect([for (final t in s.titles) t.name], ['Dune: Prophecy']);
      sub.close();
    });

    test(
      'people appear with the first TMDB match, capped, unfiltered',
      () async {
        final c = boot(repo);
        final matrix = await idOf('The Matrix Reloaded');
        final sub = c.listen(searchSuggestionsProvider('keanu'), (_, _) {});
        expect(
          (await c.read(searchSuggestionsProvider('keanu').future)).people,
          isEmpty,
        );
        await repo.saveTmdbMatch(
          matrix,
          _details(1, [for (var i = 1; i <= 6; i++) (i, 'Keanu $i')]),
        );
        // No new keystroke: the open list picks the data up by itself.
        final s = await until(c, 'keanu', (s) => s.people.isNotEmpty);
        expect(s.people, hasLength(suggestionPeopleLimit));
        expect(
          [for (final p in s.people) p.id],
          [for (final p in (await repo.searchPeople('keanu')).take(4)) p.id],
        );
        // A filter that excludes every title leaves the actors alone.
        c
            .read(searchFilterProvider.notifier)
            .set(const BrowseFilter(years: {1800}));
        final f = await until(c, 'keanu', (s) => s.people.isNotEmpty);
        expect(f.titles, isEmpty);
        expect(f.people, hasLength(suggestionPeopleLimit));
        sub.close();
      },
    );

    test('an index change refreshes the list', () async {
      final c = boot(repo);
      final sub = c.listen(searchSuggestionsProvider('quokka'), (_, _) {});
      expect(
        (await c.read(searchSuggestionsProvider('quokka').future)).titles,
        isEmpty,
      );
      await repo.upsertTitles([
        draft(en, ('Quokka Island', 2020, TitleKind.movie, 1080), 9001),
      ]);
      final s = await until(c, 'quokka', (s) => s.titles.isNotEmpty);
      expect(s.titles.single.name, 'Quokka Island');
      sub.close();
    });
  });

  group('cost and lifecycle', () {
    // testWidgets for its fake clock; it also fails on leftover timers.
    const wait = Duration(milliseconds: 150);
    // Riverpod refreshes and disposes on zero timers; a bare pump() only
    // flushes microtasks.
    const tick = Duration(milliseconds: 1);

    ProviderSubscription<AsyncValue<SearchSuggestions>> open(
      ProviderContainer c,
      String q,
    ) => c.listen(searchSuggestionsProvider(q), (_, _) {});

    testWidgets('blank and one-character queries touch nothing', (t) async {
      final spy = Spy();
      final c = boot(spy, debounce: wait);
      for (final q in ['', '   ', 'a', ' x ', '!!', "'a'", '- .']) {
        final sub = open(c, q);
        final v = sub.read();
        expect(v.hasValue, isTrue, reason: 'answers at once: "$q"');
        expect(v.requireValue.isEmpty, isTrue);
        sub.close();
      }
      await t.pump(tick);
      expect(spy.searches, isEmpty);
      expect(spy.peopleQueries, isEmpty);
      expect(spy.progressCalls, 0);
    });

    testWidgets('only the query still wanted after the debounce is run', (
      t,
    ) async {
      final spy = Spy();
      final c = boot(spy, debounce: wait);
      var sub = open(c, 'du');
      for (final q in ['dun', 'dune ']) {
        await t.pump(const Duration(milliseconds: 60));
        final next = open(c, q);
        sub.close();
        sub = next;
      }
      await t.pump(const Duration(milliseconds: 149));
      expect(spy.searches, isEmpty);
      await t.pump(tick);
      await t.pump(tick);
      expect(spy.searched, ['dune']);
      expect(spy.searches.single.$3, suggestionTitleLimit);
      expect(spy.peopleQueries, [('dune', suggestionPeopleLimit)]);
      expect(sub.read().requireValue.titles.single.name, 'Dune');
      expect(sub.read().requireValue.people.single.id, 7);
      sub.close();
      await t.pump(tick);
    });

    testWidgets('closing the box before the debounce leaves no timer', (
      t,
    ) async {
      final spy = Spy();
      final c = boot(spy, debounce: wait);
      open(c, 'dune').close();
      await t.pump(tick);
      expect(spy.searches, isEmpty);
    });

    testWidgets('a query dropped mid-search skips the people lookup', (
      t,
    ) async {
      final spy = Spy()..gate = Completer();
      final c = boot(spy);
      final sub = open(c, 'dune');
      await t.pump(tick);
      expect(spy.searched, ['dune']);
      sub.close();
      await t.pump(tick);
      spy.gate!.complete(const []);
      await t.pump(tick);
      expect(spy.peopleQueries, isEmpty);
    });

    testWidgets('no TMDB data: the people index is not queried', (t) async {
      final spy = Spy()..matched = 0;
      final c = boot(spy, debounce: wait);
      final sub = open(c, 'dune');
      await t.pump(wait);
      await t.pump(tick);
      expect(sub.read().requireValue.people, isEmpty);
      expect(spy.peopleQueries, isEmpty);
      sub.close();
      await t.pump(tick);
    });

    testWidgets('a refresh keeps the old list until the new one is ready', (
      t,
    ) async {
      final spy = Spy();
      final c = boot(spy, debounce: wait);
      final seen = <List<String>>[];
      final sub = c.listen(searchSuggestionsProvider('dune'), (_, v) {
        final s = v.value;
        if (s != null) seen.add([for (final m in s.titles) m.name]);
      });
      await t.pump(wait);
      await t.pump(tick);
      spy.titles = [_title(2, 'Dune: Part Two')];
      spy.change();
      await t.pump(const Duration(milliseconds: 50));
      expect(sub.read().isLoading, isTrue);
      expect(sub.read().value!.titles.single.name, 'Dune');
      spy.change(); // a second change while still waiting
      await t.pump(wait);
      await t.pump(tick);
      expect(sub.read().requireValue.titles.single.name, 'Dune: Part Two');
      expect(seen, isNot(contains(isEmpty)));
      expect(spy.searched, ['dune', 'dune']);
      sub.close();
      await t.pump(tick);
    });

    testWidgets('TMDB sync writes do not re-run the query', (t) async {
      final spy = Spy();
      final c = boot(spy, debounce: wait);
      final sub = open(c, 'dune');
      await t.pump(wait);
      await t.pump(wait);
      expect(spy.searched, ['dune']);
      final checks = spy.progressCalls;
      spy.fireTmdb();
      await t.pump(wait);
      await t.pump(wait);
      expect(spy.progressCalls, greaterThan(checks));
      expect(spy.searched, ['dune']);
      sub.close();
      await t.pump(tick);
    });

    test('a failing search surfaces as an error', () async {
      final c = boot(Spy()..searchError = StateError('boom'));
      final sub = c.listen(searchSuggestionsProvider('dune'), (_, _) {});
      await expectLater(
        c.read(searchSuggestionsProvider('dune').future),
        throwsA(anything),
      );
      expect(sub.read().hasError, isTrue);
      sub.close();
    });

    test('a failing TMDB status check still yields titles', () async {
      // Default retry policy, as in the app.
      final c = boot(Spy()..progressError = Exception('boom'), noRetry: false);
      final s = await fetch(c, 'dune').timeout(const Duration(seconds: 2));
      expect(s.titles, hasLength(1));
      expect(s.people, isEmpty);
    });
  });

  test(
    '40k titles with TMDB cast: suggestions p95 < 100 ms',
    () async {
      final dir = Directory.systemTemp.createTempSync('wd_suggest');
      final db = openDatabaseAt(File('${dir.path}/s.db'));
      final repo = DriftRepository(db);
      addTearDown(() async {
        await repo.close();
        dir.deleteSync(recursive: true);
      });
      final cats = await repo.upsertCategories([
        for (var i = 0; i < 10; i++)
          CategoryDraft(
            sourceHost: 'h',
            name: 'C$i',
            url: 'http://h/c$i/',
            language: i.isEven ? 'English' : 'Hindi',
          ),
      ]);
      final ids = cats.values.toList();
      final data = [...fixtures, ...noise(40000 - fixtures.length)];
      for (var b = 0; b < data.length; b += 500) {
        await repo.upsertTitles([
          for (var i = b; i < b + 500 && i < data.length; i++)
            draft(ids[i % 10], data[i], i),
        ]);
      }
      // A filled library: 90% matched, 12 cast each, 100k distinct people.
      const people = 100000;
      await db.transaction(() async {
        await db.customStatement(
          'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
          'WHERE i < $people) INSERT INTO tmdb_people (id, name) '
          "SELECT i, CASE i % 8 WHEN 0 THEN 'Anna' WHEN 1 THEN 'John' "
          "WHEN 2 THEN 'Keanu' WHEN 3 THEN 'Maria' WHEN 4 THEN 'Ravi' "
          "WHEN 5 THEN 'Sam' WHEN 6 THEN 'Priya' ELSE 'Omar' END || ' ' || "
          "CASE i % 13 WHEN 0 THEN 'Reeves' WHEN 1 THEN 'Khan' "
          "WHEN 2 THEN 'Smith' WHEN 3 THEN 'Kumar' ELSE 'Person' END || ' ' "
          '|| i FROM n',
        );
        await db.customStatement(
          'INSERT INTO tmdb_meta (title_id, status, tmdb_id, media_type, '
          "fetched_at) SELECT id, 0, id, 'movie', 1700000000 FROM titles "
          'WHERE id % 10 != 0',
        );
        await db.customStatement(
          'WITH RECURSIVE k(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM k '
          'WHERE i < 11) INSERT OR IGNORE INTO title_cast '
          '(title_id, person_id, ord) SELECT t.id, '
          '1 + (t.id * 37 + k.i * 8191) % $people, k.i FROM titles t, k '
          'WHERE t.id % 10 != 0',
        );
      });

      final c = boot(repo);
      const queries = [
        'du',
        'st',
        'an',
        'th',
        'dun',
        'the',
        'ann',
        'dune',
        'the dark',
        'dark river',
        'drk rivr',
        'inceptoin',
        'spiderman',
        'keanu',
        'keanu reeves',
        'storm 1999',
        'iron moon s02',
        'zzzzqqqq',
      ];
      final times = <double>[];
      final report = StringBuffer('suggestions, 40k titles, 100k people\n');
      for (final q in queries) {
        final sub = c.listen(searchSuggestionsProvider(q), (_, _) {});
        await c.read(searchSuggestionsProvider(q).future); // warm
        final runs = <int>[];
        late SearchSuggestions s;
        for (var i = 0; i < 5; i++) {
          final sw = Stopwatch()..start();
          s = await c.refresh(searchSuggestionsProvider(q).future);
          runs.add(sw.elapsedMicroseconds);
        }
        sub.close();
        runs.sort();
        times.add(runs[2] / 1000);
        report.writeln(
          '  ${q.padRight(16)} ${(runs[2] / 1000).toStringAsFixed(1)} ms '
          '(${s.titles.length} titles, ${s.people.length} people)',
        );
      }
      times.sort();
      final p95 = times[(times.length * 0.95).ceil() - 1];
      report.writeln('  p95 ${p95.toStringAsFixed(1)} ms');
      // ignore: avoid_print
      print(report);
      final k = await until(c, 'keanu', (s) => s.people.isNotEmpty);
      expect(k.people, hasLength(suggestionPeopleLimit));
      expect(p95, lessThan(100));
    },
    tags: 'perf',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
