/// Home, its cards and the paged poster grid. Pumps those widgets only (no
/// app shell), with fakes and an image cache that cannot reach the network.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/crawler/title_files.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/image_store.dart';
import 'package:watchdog/features/browse/ui/title_card.dart';
import 'package:watchdog/features/browse/ui/title_grid.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart';
import 'package:watchdog/features/home/home_filter.dart';
import 'package:watchdog/features/home/ui/chip_bar.dart';
import 'package:watchdog/features/home/ui/continue_row.dart';
import 'package:watchdog/features/home/ui/home_screen.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';
import 'package:watchdog/features/search/search_query.dart';
import 'package:watchdog/features/title/title_providers.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';
import 'package:watchdog/tmdb/tmdb_images.dart';

import '../ui/fakes.dart';
import 'harness.dart';

class _Service implements IndexService {
  _Service([this._state = const IndexState(hasUsableData: true)]);
  final IndexState _state;
  var reindexes = 0;

  @override
  IndexState get state => _state;
  @override
  Stream<IndexState> get states => const Stream.empty();
  @override
  bool get isRunning => _state.running;
  @override
  Future<IndexResult> reindex({
    bool full = false,
    Object? config,
    Object? cancel,
  }) async {
    reindexes++;
    return const IndexResult(
      outcome: IndexOutcome.success,
      elapsed: Duration.zero,
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _indexing = IndexState(
  phase: IndexPhase.crawling,
  isFirstRun: true,
  hasUsableData: true,
  titlesWritten: 12400,
  estimatedTotal: 39600,
);

Category _cat(int id, String name, [int count = 0]) => Category(
  id: id,
  sourceId: 1,
  name: name,
  url: 'http://h/c$id/',
  titleCount: count,
);

final _cats = [
  _cat(1, 'English Movies', 14832),
  _cat(2, 'Hindi Movies', 5120),
  _cat(3, 'Foreign Language Movies', 3020),
  _cat(4, 'Anime & Cartoon', 811),
  _cat(5, 'WWE & AEW', 40),
  _cat(6, 'TV & Web Series', 2382),
];

MediaTitle _title(
  int id,
  String name, {
  TitleKind kind = TitleKind.movie,
  int categoryId = 1,
  int? year,
  int? quality,
  int? added,
  String? posterUrl,
  String? tmdbPosterPath,
  bool filesLoaded = true,
}) => MediaTitle(
  id: id,
  categoryId: categoryId,
  name: name,
  kind: kind,
  folderUrl: 'http://h/$id/',
  year: year,
  quality: quality,
  posterUrl: posterUrl,
  tmdbPosterPath: tmdbPosterPath,
  filesLoaded: filesLoaded,
  addedAt: DateTime(2020).add(Duration(days: added ?? id)),
);

/// Newest first by id: `Title 1000`, `Title 999`, ...
List<MediaTitle> _many(int n) => [
  for (var i = 1; i <= n; i++) _title(i, 'Title $i', year: 2000 + i % 20),
];

final _movie = _title(1, 'Alpha', year: 2020, quality: 1080);
final _show = _title(5, 'Show', kind: TitleKind.series, categoryId: 6);
final _file = mkFile(11, 1, 'Alpha.1080p.mkv', sizeKb: 2048);
final _second = mkFile(12, 1, 'Alpha.720p.mkv', sizeKb: 1024);

MediaFile _episode(int id, int number) => MediaFile(
  id: id,
  titleId: 5,
  seasonId: 1,
  name: 'Show.S01E0$number.mkv',
  url: 'http://h/5/$id',
  ext: 'mkv',
  playable: true,
  episode: number,
);

final _episodes = [
  SeasonEpisodes(
    season: const Season(id: 1, titleId: 5, number: 1, label: 'Season 1'),
    files: [_episode(51, 1), _episode(52, 2), _episode(53, 3)],
  ),
];

ResumeItem _resume(MediaTitle t, MediaFile f) => ResumeItem(
  title: t,
  file: f,
  seasonNumber: f.seasonId == null ? null : 1,
  state: WatchState(fileId: f.id, positionMs: 600000, durationMs: 2400000),
);

/// A library with long names in every place, for the size matrix.
FakeRepository _library() {
  final repo = FakeRepository(
    cats: _cats,
    files: [_file],
    seasonList: _episodes,
    titles: [
      _movie,
      _show,
      _title(
        2,
        'The Assassination of a Very Long Title by the Coward of Cinema',
        categoryId: 3,
        year: 2007,
        quality: 2160,
      ),
      for (var i = 6; i < 90; i++)
        _title(
          i,
          i.isEven ? 'Movie number $i' : 'Series number $i with a long name',
          kind: i.isEven ? TitleKind.movie : TitleKind.series,
          categoryId: 1 + i % 6,
          year: 1990 + i % 30,
          quality: i.isEven ? 720 : null,
        ),
    ],
  );
  repo.resumeItems.addAll([
    _resume(_show, _episodes.first.files[1]),
    _resume(_movie, _file),
    _resume(repo.titles[2], mkFile(21, 2, 'long.mkv')),
  ]);
  return repo;
}

ImageStore _noImages() => ImageStore(
  dir: () async => null,
  client: MockClient((_) async => throw const SocketException('no network')),
);

/// Files arrive when the test says so.
class _Loader implements TitleFilesLoader {
  final gate = Completer<void>();

  @override
  Future<void> ensureLoaded(int titleId) => gate.future;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Rig {
  _Rig({
    FakeRepository? repo,
    IndexState state = const IndexState(hasUsableData: true),
    ImageStore? images,
  }) : repo = repo ?? _library(),
       service = _Service(state),
       images = images ?? _noImages();
  final FakeRepository repo;
  final _Service service;
  final ImageStore images;
  final platform = FakePlatform();
  final actions = FakeActions();
  late ProviderContainer container;

  /// More overrides, for one test.
  final extra = <Override>[];

  List<Override> get overrides => [
    ...testOverrides(repo, platform, actions),
    indexServiceProvider.overrideWithValue(service),
    imageStoreProvider.overrideWithValue(images),
    ...extra,
  ];

  Future<void> pump(
    WidgetTester t, {
    Widget home = const HomeScreen(),
    Size size = const Size(400, 900),
    double textScale = 1,
    AppPalette palette = claudeDark,
  }) async {
    useView(t, size, textScale: textScale);
    // A fresh tree: nothing carries over between sizes.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(host(home, overrides: overrides, palette: palette));
    await t.pumpAndSettle();
    container = ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
  }
}

Finder _chip(String id) => find.byKey(Key('chip-$id'));

bool _chipOn(WidgetTester t, String id) =>
    t.widget<ChoiceChip>(_chip(id)).selected;

Finder get _gridScrollable => find
    .descendant(
      of: find.byType(PagedTitleGrid),
      matching: find.byType(Scrollable),
    )
    .first;

ScrollPosition _gridPosition(WidgetTester t) =>
    t.state<ScrollableState>(_gridScrollable).position;

Finder _card(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(TitleCard));

Finder _overflow(Finder card) =>
    find.descendant(of: card, matching: find.byTooltip('Actions'));

/// [names] in reading order of where their cards are.
List<String> _order(WidgetTester t, List<String> names) {
  final at = {for (final n in names) n: t.getTopLeft(_card(n))};
  return [...names]..sort((a, b) {
    final y = at[a]!.dy.compareTo(at[b]!.dy);
    return y != 0 ? y : at[a]!.dx.compareTo(at[b]!.dx);
  });
}

Future<void> _show_(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await _show_(t, f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _closeTop(WidgetTester t) async {
  t.state<NavigatorState>(find.byType(Navigator).first).pop();
  await t.pumpAndSettle();
}

Future<void> _rightClick(WidgetTester t, Finder f) async {
  await t.tap(f, buttons: kSecondaryMouseButton);
  await t.pumpAndSettle();
}

/// The labels of the open menu, sheet or popup.
List<String> _menu(WidgetTester t) => [
  for (final l in [
    'Open',
    'Play',
    'Resume',
    'Open title',
    'Open in external player',
    'Download',
    'Copy link',
    'Mark watched',
  ])
    if (find.text(l).evaluate().isNotEmpty) l,
];

Future<void> _choose(WidgetTester t, String card, String entry) async {
  await _tap(t, _overflow(_card(card)));
  await t.tap(find.text(entry));
  await t.pumpAndSettle();
}

void main() {
  group('size matrix', () {
    Future<void> exercise(
      WidgetTester t,
      Size size,
      double scale,
      AppPalette palette, {
      required bool mouse,
    }) async {
      final why = '$size x$scale ${palette.id}';
      final rig = _Rig(state: _indexing);
      await rig.pump(t, size: size, textScale: scale, palette: palette);
      expect(t.takeException(), isNull, reason: why);
      final compact = size.width < 640 || (!mouse && size.shortestSide < 600);
      final once = compact ? findsOneWidget : findsNothing;
      expect(find.byKey(const Key('home-search')), once, reason: why);
      expect(find.byKey(const Key('index-banner')), once, reason: why);
      expect(find.byKey(const Key('bdix-pill')), once, reason: why);

      // A resume card's menu, the sort menu and the category list.
      await _tap(t, find.byTooltip('Actions').first);
      expect(_menu(t), contains('Mark watched'), reason: why);
      expect(t.takeException(), isNull, reason: why);
      await _closeTop(t);
      await _tap(t, find.byKey(const Key('home-sort')));
      expect(find.text('Name (A-Z)'), findsOneWidget, reason: why);
      expect(t.takeException(), isNull, reason: why);
      await _closeTop(t);
      await _tap(t, find.byKey(const Key('home-category')));
      expect(find.byKey(const Key('category-all')), findsOneWidget);
      expect(t.takeException(), isNull, reason: why);
      await _closeTop(t);

      // See all.
      await _tap(t, find.text('See all'));
      expect(find.byType(ResumeCard), findsWidgets, reason: why);
      expect(t.takeException(), isNull, reason: why);
      await _closeTop(t);

      // A card's menu, then far down the grid: chips stay, nothing overflows.
      final position = _gridPosition(t);
      position.jumpTo(600);
      await t.pumpAndSettle();
      await _tap(t, _overflow(find.byType(TitleCard).first));
      expect(_menu(t), contains('Copy link'), reason: why);
      await _closeTop(t);
      position.jumpTo(3000);
      await t.pumpAndSettle();
      expect(find.byType(TitleCard), findsWidgets, reason: why);
      expect(_chip('all').hitTestable(), findsOneWidget, reason: why);
      expect(t.takeException(), isNull, reason: why);
    }

    for (final palette in allPalettes) {
      for (final scale in textScales) {
        testWidgets('touch, ${palette.id}, text x$scale', (t) async {
          for (final size in touchSizes) {
            await exercise(t, size, scale, palette, mouse: false);
          }
        });

        testWidgets('pointer, ${palette.id}, text x$scale', (t) async {
          for (final size in pointerSizes) {
            await exercise(t, size, scale, palette, mouse: true);
          }
        }, variant: pointer);

        Future<void> states(WidgetTester t, List<Size> sizes) async {
          for (final size in sizes) {
            for (final state in const [
              IndexState(
                phase: IndexPhase.crawling,
                isFirstRun: true,
                titlesWritten: 400,
              ),
              IndexState(
                phase: IndexPhase.failed,
                offBdix: true,
                outcome: IndexOutcome.offBdix,
              ),
              IndexState(
                phase: IndexPhase.failed,
                outcome: IndexOutcome.failed,
                message: 'Index failed: boom',
              ),
              // Usable, off BDIX: the card sits over the titles.
              IndexState(
                phase: IndexPhase.failed,
                offBdix: true,
                hasUsableData: true,
                outcome: IndexOutcome.offBdix,
              ),
            ]) {
              final repo = state.hasUsableData ? _library() : FakeRepository();
              final rig = _Rig(repo: repo, state: state);
              useView(t, size, textScale: scale);
              await t.pumpWidget(const SizedBox());
              await t.pumpWidget(
                host(
                  const HomeScreen(),
                  overrides: rig.overrides,
                  palette: palette,
                ),
              );
              // The first-run bar never settles.
              for (var i = 0; i < 5; i++) {
                await t.pump(const Duration(milliseconds: 100));
              }
              expect(t.takeException(), isNull, reason: '$size $state');
              expect(
                find.byKey(
                  Key(
                    state.offBdix
                        ? 'index-offline'
                        : state.running
                        ? 'library-setup'
                        : 'index-error',
                  ),
                ),
                findsOneWidget,
                reason: '$size',
              );
            }
          }
        }

        testWidgets(
          'touch setup and offline states, ${palette.id}, x$scale',
          (t) => states(t, touchSizes),
        );
        testWidgets(
          'pointer setup and offline states, ${palette.id}, x$scale',
          (t) => states(t, pointerSizes),
          variant: pointer,
        );
      }
    }
  });

  group('header and refresh', () {
    testWidgets('compact: search icon opens Search and asks for the box', (
      t,
    ) async {
      final rig = _Rig(state: _indexing);
      await rig.pump(t);
      expect(find.text('watchdog'), findsOneWidget);
      expect(find.byKey(const Key('bdix-pill')), findsOneWidget);
      expect(find.text('Indexing 12,400 / ~39,600 titles'), findsOneWidget);
      expect(find.byKey(const Key('home-refresh')), findsNothing);
      final before = rig.container.read(searchFocusProvider);
      await t.tap(find.byKey(const Key('home-search')));
      await t.pumpAndSettle();
      expect(rig.container.read(navIndexProvider), tabSearch);
      expect(rig.container.read(searchFocusProvider), before + 1);
    });

    testWidgets('a phone in landscape keeps the compact header', (t) async {
      await _Rig().pump(t, size: const Size(915, 412));
      expect(find.byKey(const Key('home-search')), findsOneWidget);
    });

    testWidgets('wide: the shell has the header, banner and pill', (t) async {
      for (final size in const [Size(940, 1050), Size(1920, 1080)]) {
        await _Rig(state: _indexing).pump(t, size: size);
        expect(find.text('watchdog'), findsNothing);
        expect(find.byKey(const Key('home-search')), findsNothing);
        expect(find.byKey(const Key('home-refresh')), findsNothing);
        expect(find.byKey(const Key('index-banner')), findsNothing);
        expect(find.byKey(const Key('bdix-pill')), findsNothing);
        expect(find.byType(ChipBar), findsOneWidget);
        expect(find.text('Recently added'), findsOneWidget);
        expect(find.text('Sort'), findsOneWidget);
      }
    }, variant: pointer);

    testWidgets('touch: pull to refresh re-indexes', (t) async {
      final rig = _Rig();
      await rig.pump(t);
      expect(find.byType(RefreshIndicator), findsOneWidget);
      await t.fling(_gridScrollable, const Offset(0, 500), 1000);
      await t.pumpAndSettle();
      expect(rig.service.reindexes, 1);
    });

    testWidgets('mouse, narrow window: a refresh button, no pull', (t) async {
      final rig = _Rig();
      await rig.pump(t, size: const Size(360, 480));
      expect(find.byType(RefreshIndicator), findsNothing);
      await t.tap(find.byKey(const Key('home-refresh')));
      await t.pumpAndSettle();
      expect(rig.service.reindexes, 1);
    }, variant: pointer);

    testWidgets('mouse: no second refresh while a run is going', (t) async {
      await _Rig(state: _indexing).pump(t, size: const Size(360, 640));
      final button = t.widget<IconButton>(
        find.byKey(const Key('home-refresh')),
      );
      expect(button.onPressed, isNull);
    }, variant: pointer);

    testWidgets('touch: the empty text says to pull down', (t) async {
      await _Rig(repo: FakeRepository()).pump(t);
      expect(find.text('No titles. Pull down to index.'), findsOneWidget);
      await t.tap(_chip('series'));
      await t.pumpAndSettle();
      expect(find.text('No titles here. Pull down to index.'), findsOneWidget);
      await _Rig(repo: FakeRepository(), state: _indexing).pump(t);
      expect(
        find.text('Titles appear here as they are indexed.'),
        findsOneWidget,
      );
    });

    testWidgets('mouse: the empty text names F5', (t) async {
      await _Rig(repo: FakeRepository()).pump(t, size: const Size(940, 800));
      expect(find.text('No titles. Press F5 to index.'), findsOneWidget);
    }, variant: pointer);

    testWidgets('mouse, wide: setup state without a header', (t) async {
      final rig = _Rig(repo: FakeRepository(), state: const IndexState());
      await rig.pump(t, size: const Size(1280, 720));
      expect(find.byKey(const Key('library-setup')), findsOneWidget);
      expect(find.byKey(const Key('home-search')), findsNothing);
      expect(
        t.getCenter(find.byKey(const Key('library-setup'))).dx,
        closeTo(640, 1),
      );
    }, variant: pointer);
  });

  group('chips and sorting', () {
    testWidgets('All: rail and feed; a kind or category: one filtered grid', (
      t,
    ) async {
      final repo = FakeRepository(
        cats: _cats,
        seasonList: _episodes,
        titles: [_movie, _show, _title(2, 'Beta', categoryId: 2)],
      );
      repo.resumeItems.add(_resume(_movie, _file));
      final rig = _Rig(repo: repo);
      await rig.pump(t, size: const Size(600, 1800));
      expect(_chipOn(t, 'all'), isTrue);
      expect(find.text('Continue watching'), findsOneWidget);
      expect(find.text('Recently added'), findsOneWidget);
      expect(find.byType(TitleCard), findsNWidgets(3));

      await _tap(t, _chip('series'));
      expect(find.byType(TitleCard), findsOneWidget);
      expect(_card('Show'), findsOneWidget);
      expect(find.text('Continue watching'), findsNothing);
      expect(find.text('Recently added'), findsNothing);
      expect(_chipOn(t, 'series'), isTrue);

      await _tap(t, _chip('movies'));
      expect(find.byType(TitleCard), findsNWidgets(2));
      expect(_card('Show'), findsNothing);

      await _tap(t, _chip('category-2'));
      expect(rig.container.read(homeKindProvider), isNull);
      expect(rig.container.read(selectedCategoryProvider), 2);
      expect(find.byType(TitleCard), findsOneWidget);
      expect(_card('Beta'), findsOneWidget);
      // The chip and the heading name it.
      expect(
        find.descendant(
          of: find.byType(SectionHeader),
          matching: find.text('Hindi Movies'),
        ),
        findsOneWidget,
      );

      await _tap(t, _chip('all'));
      expect(rig.container.read(selectedCategoryProvider), isNull);
      expect(find.byType(TitleCard), findsNWidgets(3));
      expect(find.text('Continue watching'), findsOneWidget);
    });

    testWidgets('the sort menu has the three orders', (t) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: [
            _title(1, 'Cedar', year: 2001, added: 30),
            _title(2, 'Alder', year: 1999, added: 20),
            _title(3, 'Birch', year: 2010, added: 10),
          ],
        ),
      );
      const names = ['Alder', 'Birch', 'Cedar'];
      await rig.pump(t, size: const Size(600, 1800));
      expect(_order(t, names), ['Cedar', 'Alder', 'Birch']);
      expect(find.text('Added'), findsOneWidget);

      await _tap(t, find.byKey(const Key('home-sort')));
      expect(find.text('Current order'), findsOneWidget);
      await t.tap(find.text('Name (A-Z)'));
      await t.pumpAndSettle();
      expect(_order(t, names), names);
      expect(find.text('All titles'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);

      await _tap(t, find.byKey(const Key('home-sort')));
      await t.tap(find.text('Year (newest first)'));
      await t.pumpAndSettle();
      expect(_order(t, names), ['Birch', 'Cedar', 'Alder']);
      // A chip keeps the order.
      await _tap(t, _chip('movies'));
      expect(_order(t, names), ['Birch', 'Cedar', 'Alder']);
    });

    testWidgets('the category list selects a chip and brings it into view', (
      t,
    ) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: [
            for (var i = 1; i <= 30; i++)
              _cat(i, 'Cat ${i.toString().padLeft(2, '0')}', i),
          ],
          titles: [_title(1, 'Alpha', categoryId: 30)],
        ),
      );
      await rig.pump(t);
      pickHomeChip(_refOf(t), kind: TitleKind.series);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('home-category')));
      await t.pumpAndSettle();
      // A kind chip is on: the list marks nothing, not even "All".
      expect(find.byIcon(Icons.check), findsNothing);
      await t.enterText(find.byKey(const Key('category-search')), 'cat 30');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('category-30')));
      await t.pumpAndSettle();
      expect(rig.container.read(homeKindProvider), isNull);
      expect(rig.container.read(selectedCategoryProvider), 30);
      expect(_chipOn(t, 'category-30'), isTrue);
      expect(_chip('category-30').hitTestable(), findsOneWidget);
      expect(_card('Alpha'), findsOneWidget);
      await t.tap(find.byKey(const Key('home-category')));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsNothing); // far down the list
      await t.enterText(find.byKey(const Key('category-search')), 'cat 30');
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('mouse: arrows scroll the chips; Enter takes a category', (
      t,
    ) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: [for (var i = 1; i <= 30; i++) _cat(i, 'Category $i')],
          titles: [_title(1, 'Alpha')],
        ),
      );
      await rig.pump(t, size: const Size(940, 700));
      expect(find.byKey(const Key('chips-back')), findsNothing);
      final first = t.getTopLeft(_chip('all')).dx;
      await t.tap(find.byKey(const Key('chips-forward')));
      await t.pumpAndSettle();
      expect(t.getTopLeft(_chip('all')).dx, lessThan(first));
      expect(find.byKey(const Key('chips-back')), findsOneWidget);
      await t.tap(find.byKey(const Key('chips-back')));
      await t.pumpAndSettle();
      expect(t.getTopLeft(_chip('all')).dx, first);

      await t.tap(find.byKey(const Key('home-category')));
      await t.pumpAndSettle();
      // The search box has the focus already.
      await t.enterText(find.byKey(const Key('category-search')), 'y 7');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(rig.container.read(selectedCategoryProvider), 7);
    }, variant: pointer);
  });

  group('re-index and paging on Home', () {
    testWidgets('a revision keeps the place; a chip starts at the top', (
      t,
    ) async {
      final titles = _many(200);
      final rig = _Rig(
        repo: FakeRepository(cats: _cats, titles: titles),
      );
      await rig.pump(t);
      _gridPosition(t).jumpTo(2000);
      await t.pumpAndSettle();
      final shown = t.widget<TitleCard>(find.byType(TitleCard).at(4)).title.id;
      titles[titles.indexWhere((x) => x.id == shown)] = _title(
        shown,
        'Renamed',
      );
      rig.container.read(revisionProvider.notifier).bump();
      // The grid never gives way to a spinner while reloading.
      await t.pump();
      expect(find.byType(TitleCard), findsWidgets);
      await t.pumpAndSettle();
      expect(_gridPosition(t).pixels, 2000);
      expect(find.text('Renamed'), findsOneWidget);

      await t.tap(_chip('movies'));
      await t.pumpAndSettle();
      expect(_gridPosition(t).pixels, 0);
    });
  });

  group('PagedTitleGrid', () {
    late List<MediaTitle> library;
    late List<int> reads;
    late ValueNotifier<(int, int)> tokens; // refresh, reset
    final counts = <(int, bool)>[];

    Future<List<MediaTitle>> load(int offset, int limit) async {
      reads.add(offset);
      return library.skip(offset).take(limit).toList();
    }

    setUp(() {
      library = [for (var i = 1000; i >= 1; i--) _title(i, 'Title $i')];
      reads = [];
      tokens = ValueNotifier((0, 0));
      counts.clear();
    });

    Widget grid({
      Future<List<MediaTitle>> Function(int, int)? loader,
      bool rows = false,
      String query = '',
    }) => Scaffold(
      body: ValueListenableBuilder(
        valueListenable: tokens,
        builder: (_, v, _) => PagedTitleGrid(
          loader: loader ?? load,
          refreshToken: v.$1,
          resetToken: v.$2,
          rowsOnCompact: rows,
          query: query,
          emptyText: 'none at all',
          onLoaded: (n, done) => counts.add((n, done)),
          headers: const [SliverToBoxAdapter(child: Text('header'))],
        ),
      ),
    );

    Future<void> refresh(WidgetTester t) async {
      tokens.value = (tokens.value.$1 + 1, tokens.value.$2);
      await t.pumpAndSettle();
    }

    testWidgets('pages are read as the end comes into view', (t) async {
      final rig = _Rig();
      await rig.pump(t, home: grid());
      expect(reads, [0]);
      expect(counts, [(60, false)]);
      expect(find.byType(TitleCard).evaluate().length, lessThan(30));
      _gridPosition(t).jumpTo(_gridPosition(t).maxScrollExtent);
      await t.pumpAndSettle();
      expect(reads, [0, 60]);
      expect(counts.last, (120, false));
    });

    testWidgets('the list ends after a short page', (t) async {
      library = library.take(70).toList();
      final rig = _Rig();
      await rig.pump(t, home: grid(), size: const Size(2560, 1440));
      // Lazy: even a large window reads the next page only near the end.
      _gridPosition(t).jumpTo(_gridPosition(t).maxScrollExtent);
      await t.pumpAndSettle();
      expect(reads, [0, 60]);
      expect(counts.last, (70, true));
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }, variant: pointer);

    testWidgets('a refresh keeps the place and re-reads only what shows', (
      t,
    ) async {
      final rig = _Rig();
      await rig.pump(t, home: grid());
      for (var i = 0; i < 6; i++) {
        _gridPosition(t).jumpTo(_gridPosition(t).maxScrollExtent);
        await t.pumpAndSettle();
      }
      final at = _gridPosition(t).pixels;
      final loaded = counts.last.$1;
      expect(loaded, greaterThanOrEqualTo(360));
      reads.clear();
      library = [
        for (final x in library) _title(x.id, 'New ${x.id}', added: x.id),
      ];
      await refresh(t);
      expect(_gridPosition(t).pixels, at);
      expect(find.textContaining('New '), findsWidgets);
      expect(find.textContaining('Title '), findsNothing);
      // The pages in view (and at most the next), not everything loaded.
      expect(reads.length, lessThanOrEqualTo(3), reason: '$reads');
      expect(reads, isNot(contains(0)));
      // The rest is brought up to date when it comes into view.
      reads.clear();
      _gridPosition(t).jumpTo(0);
      await t.pumpAndSettle();
      expect(reads, contains(0));
      expect(find.textContaining('Title '), findsNothing);
    });

    testWidgets('a re-read can shorten, lengthen or empty the list', (t) async {
      final rig = _Rig();
      await rig.pump(t, home: grid());
      final all = library;
      library = all.take(2).toList();
      await refresh(t);
      expect(find.byType(TitleCard), findsNWidgets(2));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      library = [];
      await refresh(t);
      expect(find.text('none at all'), findsOneWidget);
      library = all;
      await refresh(t);
      expect(find.text('none at all'), findsNothing);
      expect(find.byType(TitleCard), findsWidgets);
      expect(counts.last, (60, false));
    });

    testWidgets('a refresh during the first, empty read is not lost', (
      t,
    ) async {
      final first = Completer<List<MediaTitle>>();
      var calls = 0;
      final rig = _Rig();
      useView(t, const Size(400, 900));
      await t.pumpWidget(
        host(
          grid(loader: (o, l) => calls++ == 0 ? first.future : load(o, l)),
          overrides: rig.overrides,
        ),
      );
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      tokens.value = (1, 0);
      await t.pump();
      first.complete(const []);
      await t.pumpAndSettle();
      expect(find.byType(TitleCard), findsWidgets);
    });

    testWidgets('a reset starts over from the top', (t) async {
      final rig = _Rig();
      await rig.pump(t, home: grid());
      _gridPosition(t).jumpTo(1500);
      await t.pumpAndSettle();
      reads.clear();
      library = library.reversed.toList();
      tokens.value = (0, 1);
      await t.pumpAndSettle();
      expect(_gridPosition(t).pixels, 0);
      expect(reads.first, 0);
      expect(_card('Title 1'), findsOneWidget);
    });

    testWidgets('an error is shown and the next refresh tries again', (
      t,
    ) async {
      var fail = true;
      final rig = _Rig();
      await rig.pump(
        t,
        home: grid(
          loader: (o, l) async => fail ? throw StateError('boom') : load(o, l),
        ),
      );
      expect(find.textContaining('Error: Bad state: boom'), findsOneWidget);
      fail = false;
      await refresh(t);
      expect(find.byType(TitleCard), findsWidgets);
    });

    testWidgets('rows on compact windows, with the same menu', (t) async {
      final rig = _Rig();
      await rig.pump(t, home: grid(rows: true, query: 'Title'));
      expect(find.byType(TitleTile), findsWidgets);
      expect(find.byType(TitleCard), findsNothing);
      expect(find.text('header'), findsOneWidget);
      await t.tap(find.byTooltip('Actions').first);
      await t.pumpAndSettle();
      expect(_menu(t), [
        'Open',
        'Play',
        'Open in external player',
        'Download',
        'Copy link',
      ]);
      await _closeTop(t);
      await t.longPress(find.byType(TitleTile).first);
      await t.pumpAndSettle();
      expect(_menu(t), contains('Copy link'));
    });

    testWidgets('cards on wider windows even when rows were asked for', (
      t,
    ) async {
      final rig = _Rig();
      await rig.pump(t, home: grid(rows: true), size: const Size(800, 1280));
      expect(find.byType(TitleCard), findsWidgets);
      expect(find.byType(TitleTile), findsNothing);
    });

    testWidgets('columns follow the content width, cards stay 2:3', (t) async {
      for (final (width, columns) in const [
        (360.0, 2),
        (400.0, 3),
        (1280.0, 6),
      ]) {
        final rig = _Rig();
        await rig.pump(t, home: grid(), size: Size(width, 900));
        final tops = [
          for (final e in find.byType(TitleCard).evaluate())
            t.getTopLeft(find.byWidget(e.widget)).dy,
        ];
        expect(
          tops.where((y) => y == tops.first).length,
          columns,
          reason: '$width',
        );
        final art = t.getSize(
          find
              .descendant(
                of: find.byType(TitleCard).first,
                matching: find.byType(NoPoster),
              )
              .first,
        );
        expect(art.height / art.width, closeTo(1.5, 0.01));
      }
    });
  });

  group('title cards', () {
    FakeRepository movieAndShow() => FakeRepository(
      cats: _cats,
      titles: [_movie, _show],
      files: [_file],
      seasonList: _episodes,
    );

    testWidgets('name, "category · year", badge; one node and a button', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await _Rig(repo: movieAndShow()).pump(t);
      final card = _card('Alpha');
      for (final text in ['English Movies', ' · 2020', '1080p']) {
        expect(
          find.descendant(of: card, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: _card('Show'), matching: find.text('Series')),
        findsOneWidget,
      );
      final node = find.bySemanticsLabel('Alpha, English Movies, 2020, 1080p');
      expect(node, findsOneWidget);
      final data = t.getSemantics(node).getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.hasAction(SemanticsAction.longPress), isTrue);
      final button = t.getSemantics(_overflow(card)).getSemanticsData();
      expect(button.tooltip, 'Actions');
      expect(button.hasAction(SemanticsAction.tap), isTrue);
      expect(button.label, isNot(contains('Alpha')));
      semantics.dispose();
    });

    testWidgets('a tap opens the title page, which waits for Play', (t) async {
      final rig = _Rig(repo: movieAndShow());
      await rig.pump(t);
      await t.tap(find.text('Alpha'));
      await t.pumpAndSettle();
      expect(find.byType(TitleScreen), findsOneWidget);
      expect(rig.actions.calls, isEmpty);
    });

    testWidgets('touch: long-press for the menu; a series has no Download', (
      t,
    ) async {
      await _Rig(repo: movieAndShow()).pump(t);
      await t.longPress(find.text('Alpha'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_menu(t), [
        'Open',
        'Play',
        'Open in external player',
        'Download',
        'Copy link',
      ]);
      await _closeTop(t);
      await t.longPress(find.text('Show'));
      await t.pumpAndSettle();
      expect(_menu(t), [
        'Open',
        'Play',
        'Open in external player',
        'Copy link',
      ]);
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(find.byType(TitleScreen), findsOneWidget);
    });

    testWidgets('mouse: right-click, Menu key and the button, one menu', (
      t,
    ) async {
      await _Rig(repo: movieAndShow()).pump(t, size: const Size(940, 900));
      const entries = [
        'Open',
        'Play',
        'Open in external player',
        'Download',
        'Copy link',
      ];
      await _rightClick(t, find.text('Alpha'));
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(PopupMenuItem<int>), findsNWidgets(5));
      expect(_menu(t), entries);
      await _closeTop(t);
      await t.tap(_overflow(_card('Alpha')));
      await t.pumpAndSettle();
      expect(_menu(t), entries);
      await _closeTop(t);
      // A long press is not a mouse gesture.
      await t.longPress(find.text('Alpha'));
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNothing);
    }, variant: pointer);

    testWidgets('keyboard: Tab and arrows move, Enter opens', (t) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: _many(40),
          files: [mkFile(401, 40, 'x.mkv'), mkFile(391, 39, 'y.mkv')],
        ),
      );
      await rig.pump(t, size: const Size(940, 900));
      expect(await _tabTo(t, 'Title 40'), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(_focusedTitle(), 'Title 39');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      final below = _focusedTitle();
      expect(below, isNot(anyOf(isNull, 'Title 40', 'Title 39')));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(_focusedTitle(), 'Title 39');

      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect(rig.actions.calls, ['file:391']);
      expect(find.byType(TitleScreen), findsNothing);

      await t.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await t.pumpAndSettle();
      expect(_menu(t), contains('Copy link'));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();

      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byType(TitleScreen), findsOneWidget);
      expect(rig.actions.calls, ['file:391']);
    }, variant: pointer);

    testWidgets('a re-read that moves rows keeps the focus on its title', (
      t,
    ) async {
      final titles = _many(30);
      final rig = _Rig(
        repo: FakeRepository(cats: _cats, titles: titles),
      );
      await rig.pump(t, size: const Size(940, 900));
      expect(await _tabTo(t, 'Title 28'), isTrue);
      titles.add(_title(31, 'Newest'));
      rig.container.read(revisionProvider.notifier).bump();
      await t.pumpAndSettle();
      expect(find.text('Newest'), findsOneWidget);
      expect(_focusedTitle(), 'Title 28');
    }, variant: pointer);

    testWidgets('mouse: hovering shows the play mark', (t) async {
      await _Rig(repo: movieAndShow()).pump(t, size: const Size(940, 900));
      expect(find.byType(PlayGlyph), findsNothing);
      final g = await t.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      addTearDown(g.removePointer);
      await g.moveTo(t.getCenter(find.text('Alpha')));
      await t.pumpAndSettle();
      expect(find.byType(PlayGlyph), findsOneWidget);
      // The mouse lifts the artwork; only the keyboard focus draws the ring.
      expect(_ring(t, 'Alpha'), Colors.transparent);
      // Still marked over the overflow button.
      await g.moveTo(t.getCenter(_overflow(_card('Alpha'))));
      await t.pumpAndSettle();
      expect(find.byType(PlayGlyph), findsOneWidget);
      await g.moveTo(const Offset(930, 890));
      await t.pumpAndSettle();
      expect(find.byType(PlayGlyph), findsNothing);
      expect(_ring(t, 'Alpha'), Colors.transparent);
    }, variant: pointer);

    testWidgets('mouse: hovering lifts the artwork', (t) async {
      await _Rig(repo: movieAndShow()).pump(t, size: const Size(940, 900));
      Finder art() =>
          find.descendant(of: _card('Alpha'), matching: find.byType(NoPoster));
      final rest = t.getTopLeft(art()).dy;
      final g = await t.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      addTearDown(g.removePointer);
      await g.moveTo(t.getCenter(art()));
      await t.pumpAndSettle();
      expect(t.getTopLeft(art()).dy, rest - 4);
      expect(_ring(t, 'Alpha'), Colors.transparent);
    }, variant: pointer);
  });

  group('title actions', () {
    testWidgets('Play: a movie plays its file', (t) async {
      final rig = _Rig(
        repo: FakeRepository(cats: _cats, titles: [_movie], files: [_file]),
      );
      await rig.pump(t);
      await _choose(t, 'Alpha', 'Play');
      expect(rig.actions.calls, ['file:11']);
    });

    testWidgets('Play: a series starts at its first unwatched episode', (
      t,
    ) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: [_show],
          seasonList: _episodes,
        )..watched[51] = true,
      );
      await rig.pump(t);
      await _choose(t, 'Show', 'Play');
      expect(rig.actions.calls, ['episode:52']);
    });

    testWidgets('Resume: the continue-watching file', (t) async {
      final repo = FakeRepository(
        cats: _cats,
        titles: [_show],
        seasonList: _episodes,
      );
      repo.resumeItems.add(_resume(_show, _episodes.first.files[2]));
      final rig = _Rig(repo: repo);
      await rig.pump(t, size: const Size(600, 1800));
      await _tap(t, _overflow(_card('Show')));
      expect(_menu(t), contains('Resume'));
      await t.tap(find.text('Resume'));
      await t.pumpAndSettle();
      expect(rig.actions.calls, ['episode:53']);
    });

    testWidgets('external player, copy link and download of a movie', (
      t,
    ) async {
      final rig = _Rig(
        repo: FakeRepository(cats: _cats, titles: [_movie], files: [_file]),
      );
      await rig.pump(t);
      await _choose(t, 'Alpha', 'Open in external player');
      expect(rig.platform.opened.single.single.url, _file.url);
      expect(rig.platform.opened.single.single.title, 'Alpha - ${_file.name}');
      await _choose(t, 'Alpha', 'Copy link');
      expect(rig.platform.copied, [_file.url]);
      expect(find.text('Link copied'), findsOneWidget);
      ScaffoldMessenger.of(t.element(find.byType(ChipBar))).clearSnackBars();
      await t.pumpAndSettle();
      await _choose(t, 'Alpha', 'Download');
      expect(rig.platform.downloads_, [_file.url]);
      expect(find.text('Download queued'), findsOneWidget);
      await t.tap(find.text('View'));
      await t.pumpAndSettle();
      expect(rig.container.read(navIndexProvider), tabDownloads);
    });

    testWidgets('a series copies its folder and opens the episode outside', (
      t,
    ) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: [_show],
          seasonList: _episodes,
        ),
      );
      await rig.pump(t);
      await _choose(t, 'Show', 'Copy link');
      expect(rig.platform.copied, [_show.folderUrl]);
      await _choose(t, 'Show', 'Open in external player');
      expect(rig.platform.opened.single.single.url, 'http://h/5/51');
    });

    testWidgets('several versions: asks which one', (t) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: [_movie],
          files: [_file, _second],
        ),
      );
      await rig.pump(t);
      await _choose(t, 'Alpha', 'Download');
      expect(find.text('Choose a file'), findsOneWidget);
      expect(rig.platform.downloads_, isEmpty);
      await t.tap(find.byKey(const Key('pick-file-12')));
      await t.pumpAndSettle();
      expect(rig.platform.downloads_, [_second.url]);
      // Play does not ask: it takes the first.
      await _choose(t, 'Alpha', 'Play');
      expect(rig.actions.calls, ['file:11']);
    });

    testWidgets('platform errors and unplayable titles are explained', (
      t,
    ) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: [_movie],
          files: [mkFile(13, 1, 'Alpha.rar', playable: false)],
        ),
      );
      rig.platform.downloadError = Exception('permission denied');
      await rig.pump(t);
      await _choose(t, 'Alpha', 'Play');
      expect(find.text('Nothing playable in this title.'), findsOneWidget);
      expect(rig.actions.calls, isEmpty);
      ScaffoldMessenger.of(t.element(find.byType(ChipBar))).clearSnackBars();
      await t.pumpAndSettle();
      await _choose(t, 'Alpha', 'Download');
      expect(find.text('Storage permission denied'), findsOneWidget);
    });

    group('a fetch that lands late', () {
      Future<(_Rig, _Loader)> gated(WidgetTester t) async {
        final loader = _Loader();
        final rig = _Rig(
          repo: FakeRepository(
            cats: _cats,
            titles: [_movie, _title(2, 'Beta')],
            files: [_file, mkFile(21, 2, 'Beta.mkv')],
          ),
        )..extra.add(titleFilesLoaderProvider.overrideWithValue(loader));
        await rig.pump(t);
        return (rig, loader);
      }

      Future<void> ask(WidgetTester t, String card, String entry) async {
        await t.tap(_overflow(_card(card)));
        await t.pumpAndSettle();
        await t.tap(find.text(entry));
        await t.pumpAndSettle();
      }

      Future<void> land(WidgetTester t, _Loader loader) async {
        loader.gate.complete();
        await t.pumpAndSettle();
      }

      testWidgets('plays if the user is still there', (t) async {
        final (rig, loader) = await gated(t);
        await ask(t, 'Alpha', 'Play');
        await land(t, loader);
        expect(rig.actions.calls, ['file:11']);
      });

      testWidgets('is dropped once another page is open', (t) async {
        final (rig, loader) = await gated(t);
        await ask(t, 'Alpha', 'Play');
        unawaited(
          t
              .state<NavigatorState>(find.byType(Navigator).first)
              .push<void>(
                MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('elsewhere')),
                ),
              ),
        );
        await t.pumpAndSettle();
        await land(t, loader);
        expect(rig.actions.calls, isEmpty);
        expect(find.text('elsewhere'), findsOneWidget);
      });

      testWidgets('is dropped on another tab', (t) async {
        final (rig, loader) = await gated(t);
        await ask(t, 'Alpha', 'Copy link');
        rig.container.read(navIndexProvider.notifier).go(tabDownloads);
        await land(t, loader);
        expect(rig.platform.copied, isEmpty);
      });

      testWidgets('gives way to a newer request', (t) async {
        final (rig, loader) = await gated(t);
        await ask(t, 'Alpha', 'Play');
        await ask(t, 'Beta', 'Play');
        await land(t, loader);
        expect(rig.actions.calls, ['file:21']);
      });

      testWidgets('is not cancelled by asking for it again', (t) async {
        final (rig, loader) = await gated(t);
        await ask(t, 'Alpha', 'Play');
        await ask(t, 'Alpha', 'Play');
        await land(t, loader);
        expect(rig.actions.calls, ['file:11']);
      });
    });

    testWidgets('a slow fetch is announced, its failure explained', (t) async {
      final rig = _Rig(
        repo: FakeRepository(
          cats: _cats,
          titles: [_title(1, 'Alpha', filesLoaded: false)],
        ),
      );
      await rig.pump(t);
      await t.tap(_overflow(_card('Alpha')));
      await t.pumpAndSettle();
      await t.tap(find.text('Play'));
      // The off-BDIX client fails after its two retries (0.3 s and 0.6 s).
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Loading files…'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(find.text('Loading files…'), findsNothing);
      expect(
        find.text("Can't reach the server. Playback needs BDIX."),
        findsOneWidget,
      );
      expect(rig.actions.calls, isEmpty);
    });
  });

  group('continue watching', () {
    FakeRepository watching() {
      final repo = FakeRepository(
        cats: _cats,
        titles: [_movie, _show],
        files: [_file],
        seasonList: _episodes,
      );
      repo.resumeItems.addAll([
        _resume(_show, _episodes.first.files[1]),
        _resume(_movie, _file),
      ]);
      return repo;
    }

    Finder resumeCard(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(ResumeCard));

    testWidgets('a tap plays at once; 16:9 with progress and time left', (
      t,
    ) async {
      final rig = _Rig(repo: watching());
      await rig.pump(t);
      final card = resumeCard('Show').first;
      expect(
        find.descendant(
          of: card,
          matching: find.text('S01 · E02 · 30 min left'),
        ),
        findsOneWidget,
      );
      final bar = find.descendant(
        of: card,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(t.widget<LinearProgressIndicator>(bar).value, 0.25);
      final art = t.getSize(
        find.descendant(of: card, matching: find.byType(NoPoster)),
      );
      expect(art.width / art.height, closeTo(2 / 3, 0.01));
      await t.tap(card);
      await t.pumpAndSettle();
      expect(rig.actions.calls, ['episode:52']);
      expect(find.byType(TitleScreen), findsNothing);
    });

    testWidgets('its menu resumes, opens the title and marks watched', (
      t,
    ) async {
      final rig = _Rig(repo: watching());
      await rig.pump(t);
      await t.longPress(resumeCard('Alpha').first);
      await t.pumpAndSettle();
      expect(_menu(t), ['Resume', 'Open title', 'Mark watched']);
      await t.tap(find.text('Resume'));
      await t.pumpAndSettle();
      expect(rig.actions.calls, ['file:11']);

      // The second card's button is past the edge until the rail is scrolled.
      await _tap(t, _overflow(resumeCard('Alpha').first));
      await t.tap(find.text('Mark watched'));
      await t.pumpAndSettle();
      expect(rig.repo.watched[11], isTrue);

      await t.tap(_overflow(resumeCard('Show').first));
      await t.pumpAndSettle();
      await t.tap(find.text('Open title'));
      await t.pumpAndSettle();
      expect(find.byType(TitleScreen), findsOneWidget);
    });

    testWidgets('mouse: right-click menu; Enter and Shift+Enter play', (
      t,
    ) async {
      final rig = _Rig(repo: watching());
      await rig.pump(t, size: const Size(1280, 720));
      await _rightClick(t, resumeCard('Show').first);
      expect(_menu(t), ['Resume', 'Open title', 'Mark watched']);
      await _closeTop(t);
      expect(await _tabTo(t, 'Show'), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect(rig.actions.calls, ['episode:52', 'episode:52']);
    }, variant: pointer);

    testWidgets('See all: an app bar page on compact', (t) async {
      await _Rig(repo: watching()).pump(t);
      await t.tap(find.text('See all'));
      await t.pumpAndSettle();
      expect(find.byType(ContinueAllScreen), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(ResumeCard), findsNWidgets(2));
    });

    testWidgets('See all: a heading and a grid when wide', (t) async {
      await _Rig(repo: watching()).pump(t, size: const Size(1280, 720));
      await t.tap(find.text('See all'));
      await t.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Continue watching'), findsOneWidget);
      final cards = find.byType(ResumeCard);
      expect(cards, findsNWidgets(2));
      expect(t.getTopLeft(cards.first).dy, t.getTopLeft(cards.last).dy);
    }, variant: pointer);

    testWidgets('no entries: no rail', (t) async {
      await _Rig(repo: FakeRepository(titles: [_movie])).pump(t);
      expect(find.text('Continue watching'), findsNothing);
      expect(find.byType(ResumeCard), findsNothing);
    });
  });

  group('artwork sizes', () {
    test('decode width: physical pixels in 120 px steps', () {
      expect(artDecodeWidth(117, 1), 120);
      expect(artDecodeWidth(186, 1), 240);
      expect(artDecodeWidth(120, 3), 360);
      expect(artDecodeWidth(122, 3), 480);
      expect(artDecodeWidth(0, 1), 120);
    });

    test('the large TMDB poster only for large, dense cards', () {
      final t = _title(1, 'x', tmdbPosterPath: '/p.jpg');
      final small = tmdbImageUrl('/p.jpg', TmdbImageSize.poster);
      final large = tmdbImageUrl('/p.jpg', TmdbImageSize.posterCard);
      expect(cardPosterUrl(t, 120, 3), small); // phone, three columns
      expect(cardPosterUrl(t, 186, 1), small); // 186 physical px
      expect(cardPosterUrl(t, 186, 2), large);
      expect(cardPosterUrl(t, 300, 1), large);
      // The server's own poster always wins; none at all is none.
      expect(
        cardPosterUrl(
          _title(1, 'x', posterUrl: 'http://h/p.jpg', tmdbPosterPath: '/p.jpg'),
          300,
          2,
        ),
        'http://h/p.jpg',
      );
      expect(cardPosterUrl(_title(1, 'x'), 300, 2), isNull);
    });

    /// [posterDecodeWidth] on this platform for a screen of density [dpr].
    Future<int> decode(WidgetTester t, double width, double dpr) async {
      late int result;
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(devicePixelRatio: dpr),
            child: Builder(
              builder: (context) {
                result = posterDecodeWidth(context, width);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return result;
    }

    testWidgets('on touch a dense screen counts as twice at most', (t) async {
      expect(await decode(t, 122, 3), 240); // three phone columns
      expect(await decode(t, 164, 3), 360); // two
      expect(await decode(t, 122, 1), 120);
      expect(await decode(t, 10, 3), 120);
    });

    testWidgets('with a mouse the screen counts in full', (t) async {
      expect(await decode(t, 122, 3), 480);
    }, variant: pointer);

    testWidgets('a finger gets a full size menu button', (t) async {
      final rig = _Rig(repo: FakeRepository(titles: [_title(1, 'Alpha')]));
      await rig.pump(t, size: const Size(400, 800));
      final button = t.getSize(_overflow(_card('Alpha')));
      expect(button.width, greaterThanOrEqualTo(44));
      expect(button.height, greaterThanOrEqualTo(44));
    });

    testWidgets('a card decodes its poster at that width', (t) async {
      const url = 'http://h/poster.jpg';
      final dir = Directory.systemTemp.createTempSync('home_art');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = ImageStore(
        dir: () async => dir,
        client: MockClient((_) async => throw const SocketException('no')),
      );
      await t.runAsync(() async {
        await store.init();
        store.fileFor(url)!.writeAsBytesSync(_png);
      });
      final rig = _Rig(
        repo: FakeRepository(titles: [_title(1, 'Alpha', posterUrl: url)]),
        images: store,
      );
      await rig.pump(t, size: const Size(400, 800));
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = const Size(1200, 2400);
      await t.pumpAndSettle();
      final width = t.getSize(find.byType(TitleCard)).width;
      final image = t.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      // Android here: touch, so no more than twice the logical width.
      expect(provider.width, (width * 2 / 120).round() * 120);
      expect(provider.width, lessThan(artDecodeWidth(width, 3)));
    });
  });
}

/// A [WidgetRef] from inside the tree, for the Home chip helper.
WidgetRef _refOf(WidgetTester t) =>
    t.state<ConsumerState>(find.byType(ChipBar)).ref;

/// Presses Tab until the focus is on the card of [name].
Future<bool> _tabTo(WidgetTester t, String name) async {
  for (var i = 0; i < 60; i++) {
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    if (_focusedTitle() == name) return true;
  }
  return false;
}

/// The title whose card (not its overflow button) has the focus.
String? _focusedTitle() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  if (context.findAncestorWidgetOfExactType<IconButton>() != null) return null;
  return context.findAncestorWidgetOfExactType<TitleCard>()?.title.name ??
      context.findAncestorWidgetOfExactType<ResumeCard>()?.item.title.name;
}

/// The colour of the accent ring around a card's artwork.
Color _ring(WidgetTester t, String name) {
  final box = t.widget<AnimatedContainer>(
    find.descendant(of: _card(name), matching: find.byType(AnimatedContainer)),
  );
  final border = (box.foregroundDecoration! as BoxDecoration).border! as Border;
  return border.top.color;
}

// 1x1 PNG.
const _png = <int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xf0,
  0x1f, 0x00, 0x05, 0x00, 0x01, 0xff, 0x89, 0x99, 0x3d, 0x1d, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
];
