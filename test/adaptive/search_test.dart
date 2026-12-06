/// Search in the real shell: its two layouts, the box, its suggestions and what
/// a resize keeps. The other tabs are empty.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/title_card.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';
import 'package:watchdog/features/search/search_providers.dart';
import 'package:watchdog/features/search/search_query.dart';
import 'package:watchdog/features/search/ui/people_strip.dart';
import 'package:watchdog/features/search/ui/search_field.dart';
import 'package:watchdog/features/search/ui/search_screen.dart';
import 'package:watchdog/features/search/ui/top_search.dart';
import 'package:watchdog/features/shell/shell_frame.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';
import 'package:watchdog/tmdb/tmdb_models.dart';

import '../ui/fakes.dart';
import 'harness.dart';
import 'shell_harness.dart';

const _longName =
    'A very long movie title that goes on and on until the rows have to cut it';

/// Records what the results ask for.
class _Repo extends FakeRepository {
  _Repo({int filler = 80, bool tmdb = true})
    : super(
        cats: categories,
        titles: [
          mkTitle(1, 'Dune', year: 2021, quality: 1080),
          mkTitle(2, 'Dune: Part Two', year: 2024, quality: 2160),
          mkTitle(3, 'Arrival', year: 2016),
          mkTitle(4, 'Tomorrow Never Dies', year: 1997),
          mkTitle(5, _longName, year: 2020, kind: TitleKind.series),
          for (var i = 100; i < 100 + filler; i++) mkTitle(i, 'Reel $i'),
        ],
      ) {
    if (!tmdb) return;
    tmdbProgressValue = const TmdbProgress(eligible: 3, matched: 2);
    genreFacets = const [
      FacetValue(TmdbGenre(18, 'Drama'), 5),
      FacetValue(TmdbGenre(878, 'Science Fiction'), 3),
    ];
    tmdbLanguageFacets = const [FacetValue('en', 4), FacetValue('hi', 2)];
    people = const [
      PersonHit(id: 10, name: 'Tom Hanks', titleCount: 7),
      PersonHit(
        id: 11,
        name: 'Tomasina Bartholomew-Worthington the Third',
        titleCount: 1234,
      ),
    ];
  }

  /// (query, offset, limit) of every read; browsing has an empty query.
  final reads = <(String, int, int)>[];

  @override
  Future<List<MediaTitle>> browse(
    BrowseFilter filter, {
    int offset = 0,
    int limit = 50,
  }) {
    reads.add(('', offset, limit));
    return super.browse(filter, offset: offset, limit: limit);
  }

  @override
  Future<List<MediaTitle>> search(
    String query, {
    BrowseFilter filter = const BrowseFilter(),
    int offset = 0,
    int limit = 50,
  }) {
    reads.add((query, offset, limit));
    return super.search(query, filter: filter, offset: offset, limit: limit);
  }
}

class _Rig {
  _Rig(this.t, [_Repo? repo]) : repo = repo ?? _Repo();
  final WidgetTester t;
  final _Repo repo;
  var appExits = 0;

  ProviderContainer get container => ProviderScope.containerOf(
    t.element(find.byType(ShellFrame, skipOffstage: false)),
  );
  NavigatorState get content =>
      container.read(shellNavProvider).content.currentState!;
  int get tab => container.read(navIndexProvider);
  String get query => container.read(searchQueryProvider);
  String get applied => container.read(searchResultsQueryProvider);
  BrowseFilter get filter => container.read(searchFilterProvider);
  TextEditingController get text => t.widget<TextField>(box).controller!;

  Future<void> pump({
    Size size = const Size(1280, 720),
    AppPalette palette = claudeDark,
    double textScale = 1,
    int tab = tabSearch,
    BrowseFilter? preset,
    IndexState state = idle,
  }) async {
    useView(t, size, textScale: textScale);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') appExits++;
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await t.pumpWidget(
      host(
        const ShellFrame(
          tabs: [Scaffold(), SearchScreen(), Scaffold(), Scaffold()],
          topSearch: TopSearch(),
        ),
        palette: palette,
        overrides: [
          ...testOverrides(repo, FakePlatform(), FakeActions()),
          indexServiceProvider.overrideWithValue(FakeIndex(state)),
          uiPrefsStoreProvider.overrideWithValue(MemoryUiPrefsStore()),
          shellExitFullscreenProvider.overrideWithValue(() async {}),
          initialTabProvider.overrideWithValue(tab),
        ],
      ),
    );
    await t.pumpAndSettle();
    if (preset != null) {
      container.read(searchFilterProvider.notifier).set(preset);
      await t.pumpAndSettle();
    }
    if (state.running) {
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
    }
  }

  /// Types into the box and waits out both debounces.
  Future<void> type(String s) async {
    await t.tap(box);
    await t.pump();
    await t.enterText(box, s);
    await settle();
  }

  Future<void> settle() async {
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
  }

  Future<void> resize(Size size) async {
    useView(t, size);
    await t.pumpAndSettle();
  }

  Future<void> push(String name) async {
    unawaited(content.push(page(name)));
    await t.pumpAndSettle();
  }
}

final box = find.byKey(const Key('search-field'));
final list = find.byKey(const Key('suggestions'));
final searchLine = find.byKey(const Key('suggest-search'));
Finder titleLine(int id) => find.byKey(Key('suggest-title-$id'));
Finder personLine(int id) => find.byKey(Key('suggest-person-$id'));
Finder pill(String name) => find.byKey(Key('pill-$name'));
Finder results(String text) => find.textContaining(text, findRichText: true);

bool _selected(WidgetTester t, Finder line) =>
    t.getSemantics(line).flagsCollection.isSelected.toBoolOrNull() ?? false;

const _wide = Size(1280, 720);
const _narrow = Size(500, 700);
const _phone = Size(360, 800);
const _tablet = Size(800, 1280);

const _everything = BrowseFilter(
  categoryId: 3,
  years: {2024, 2023},
  qualities: {2160, 1080},
  languages: {'Hindi', 'English'},
  genreIds: {18, 878},
  minRating: 8,
  originalLanguages: {'hi', 'en', 'xx'},
  runtimes: {RuntimeBucket.short, RuntimeBucket.long},
  personId: 11,
);

const _firstRun = IndexState(
  phase: IndexPhase.crawling,
  hasUsableData: true,
  isFirstRun: true,
  titlesWritten: 18400,
  estimatedTotal: 39000,
);

void main() {
  group('size matrix', () {
    Future<void> walk(
      WidgetTester t,
      Size size,
      AppPalette palette,
      double scale,
    ) async {
      final rig = _Rig(t);
      // Compact windows also carry the banner and the first-run note.
      final mouse = debugDefaultTargetPlatformOverride == TargetPlatform.linux;
      final compact = chromeFor(size, pointer: mouse) == Chrome.compact;
      await rig.pump(
        size: size,
        palette: palette,
        textScale: scale,
        state: compact ? _firstRun : idle,
      );
      expect(box, findsOneWidget, reason: 'one box');
      expect(find.byType(TopSearch), compact ? findsNothing : findsOneWidget);
      await rig.type('tom');
      expect(rig.applied, 'tom');
      expect(find.byType(PeopleStrip), findsOneWidget);
      expect(list, compact ? findsNothing : findsOneWidget);
      if (!compact) {
        // The list stays inside the window.
        final r = t.getRect(list);
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(size.width));
        expect(r.bottom, lessThanOrEqualTo(size.height));
        // Up from the first line: the last one is brought into view.
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await t.pumpAndSettle();
        final last = t.getRect(personLine(11));
        expect(last.bottom, lessThanOrEqualTo(t.getRect(list).bottom + 0.5));
        expect(last.top, greaterThanOrEqualTo(t.getRect(list).top - 0.5));
        FocusManager.instance.primaryFocus?.unfocus();
        await t.pumpAndSettle();
        expect(list, findsNothing);
      }
      // Every filter on, at its longest.
      rig.container.read(searchFilterProvider.notifier).set(_everything);
      await t.pumpAndSettle();
      expect(pill('Actor'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      rig.container
          .read(searchFilterProvider.notifier)
          .set(const BrowseFilter());
      await t.pumpAndSettle();
      // A picker over it.
      final year = pill('Year');
      await t.ensureVisible(year);
      await t.pumpAndSettle();
      await t.tap(year);
      await t.pumpAndSettle();
      expect(find.text('Show results'), findsOneWidget);
      await t.tap(find.text('Show results'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    for (final palette in allPalettes) {
      for (final scale in textScales) {
        for (final size in touchSizes) {
          testWidgets(
            'touch ${size.width.toInt()}x${size.height.toInt()} '
            '${palette.id} x$scale',
            (t) => walk(t, size, palette, scale),
          );
        }
        for (final size in pointerSizes) {
          testWidgets(
            'pointer ${size.width.toInt()}x${size.height.toInt()} '
            '${palette.id} x$scale',
            (t) => walk(t, size, palette, scale),
            variant: pointer,
          );
        }
      }
    }

    // The top bar is at its fullest while indexing.
    for (final palette in allPalettes) {
      testWidgets('the narrowest rail while indexing (${palette.id})', (
        t,
      ) async {
        final rig = _Rig(t);
        await rig.pump(
          size: const Size(640, 480),
          palette: palette,
          textScale: 2,
          state: _firstRun,
        );
        await rig.type('dune');
        expect(list, findsOneWidget);
        expect(t.getSize(box).height, lessThanOrEqualTo(48));
        expect(t.getRect(list).width, greaterThanOrEqualTo(480));
        expect(find.byKey(const Key('still-indexing')), findsOneWidget);
        expect(t.takeException(), isNull);
      }, variant: pointer);
    }
  });

  group('compact', () {
    testWidgets('box, one row of filters, actor strip and result rows', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(size: _phone, state: _firstRun);
      expect(box, findsOneWidget);
      expect(find.byType(TopSearch), findsNothing);
      expect(find.byKey(const Key('index-banner')), findsOneWidget);
      expect(find.byKey(const Key('still-indexing')), findsOneWidget);
      expect(find.byType(TitleTile), findsWidgets);
      expect(find.byType(TitleCard), findsNothing);
      expect(find.byTooltip('Actions'), findsWidgets);
      // One line of chips: they scroll sideways.
      final top = t.getTopLeft(pill('Type')).dy;
      expect(t.getTopLeft(pill('Year')).dy, top);
      expect(pill('Runtime'), findsNothing);
      await rig.type('tom');
      expect(list, findsNothing, reason: 'the rows are the suggestions');
      expect(
        t.getTopLeft(find.byKey(const Key('person-11'))).dy,
        t.getTopLeft(find.byKey(const Key('person-10'))).dy,
      );
      expect(results('Showing results for tom · 1 matches'), findsOneWidget);
    });

    testWidgets('the filter row stays while the results scroll', (t) async {
      final rig = _Rig(t);
      await rig.pump(size: _phone);
      final top = t.getTopLeft(pill('Type')).dy;
      await t.drag(find.byType(TitleTile).at(3), const Offset(0, -600));
      await t.pumpAndSettle();
      expect(results('Showing all'), findsNothing);
      expect(t.getTopLeft(pill('Type')).dy, lessThanOrEqualTo(top));
      expect(pill('Type').hitTestable(), findsOneWidget);
    });

    testWidgets('phone landscape with the keyboard up and large text', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(
        size: const Size(915, 412),
        textScale: 2,
        state: _firstRun,
      );
      await rig.type('tom');
      t.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(focused(t, 'search-field'), isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('the keyboard search key applies at once and unfocuses', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(size: _phone);
      await t.tap(box);
      await t.pump();
      await t.enterText(box, 'arr');
      await t.pump();
      expect(rig.applied, '', reason: 'still waiting');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(rig.applied, 'arr');
      expect(focused(t, 'search-field'), isFalse);
      await t.pumpAndSettle();
      expect(find.byType(TitleTile), findsOneWidget);
    });

    testWidgets('clear button, Back to Home, filters and text survive', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(
        size: _phone,
        preset: const BrowseFilter(years: {2021}),
      );
      await rig.type('dune');
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(rig.tab, tabHome);
      rig.container.read(shellNavProvider).goTab(tabSearch);
      await t.pumpAndSettle();
      expect(rig.text.text, 'dune');
      expect(rig.filter.years, {2021});
      expect(find.byType(TitleTile), findsOneWidget);
      await t.tap(find.byTooltip('Clear'));
      await rig.settle();
      expect(rig.text.text, '');
      expect(rig.applied, '');
      expect(find.byTooltip('Clear'), findsNothing);
    });

    testWidgets('a narrow pointer window: Enter searches, Esc clears then '
        'unfocuses, "/" comes back with the text selected', (t) async {
      final rig = _Rig(t);
      await rig.pump(size: _narrow);
      await t.tap(box);
      await t.pump();
      await t.enterText(box, 'dune');
      await press(t, LogicalKeyboardKey.enter);
      expect(rig.applied, 'dune');
      expect(focused(t, 'search-field'), isFalse);
      await press(t, LogicalKeyboardKey.slash, character: '/');
      expect(focused(t, 'search-field'), isTrue);
      expect(rig.text.selection.textInside(rig.text.text), 'dune');
      await press(t, LogicalKeyboardKey.escape);
      expect(rig.text.text, '');
      expect(focused(t, 'search-field'), isTrue);
      await press(t, LogicalKeyboardKey.escape);
      expect(focused(t, 'search-field'), isFalse);
      expect(rig.tab, tabSearch);
    }, variant: pointer);

    testWidgets('a mouse can drag the filter row', (t) async {
      final rig = _Rig(t);
      await rig.pump(size: const Size(360, 640));
      expect(pill('Runtime'), findsNothing);
      await t.drag(
        pill('Year'),
        const Offset(-900, 0),
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(pill('Runtime'), findsOneWidget);
    }, variant: pointer);
  });

  group('wide', () {
    testWidgets('box in the bar, wrapped filters, actors and a poster grid', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(size: const Size(940, 1050), state: _firstRun);
      expect(
        find.descendant(of: find.byType(TopSearch), matching: box),
        findsOneWidget,
      );
      expect(box, findsOneWidget);
      expect(find.text('Search titles, actors'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget, reason: "the bar's only");
      expect(find.byKey(const Key('index-banner')), findsNothing);
      expect(find.byKey(const Key('still-indexing')), findsOneWidget);
      expect(find.byType(TitleCard), findsWidgets);
      expect(find.byType(TitleTile), findsNothing);
      // All the chips at once, on more than one line.
      final tops = {
        for (final n in [
          'Type',
          'Year',
          'Language',
          'Quality',
          'Category',
          'Genre',
          'Rating',
          'OrigLanguage',
          'Runtime',
        ])
          t.getTopLeft(pill(n)).dy,
      };
      expect(tops.length, greaterThan(1));
      // The chips start where the posters do.
      expect(
        t.getTopLeft(find.byType(TitleCard).first).dx,
        t.getTopLeft(pill('Type').first).dx - 1,
      );
      await rig.type('tom');
      expect(find.byType(PeopleStrip), findsOneWidget);
      expect(rig.repo.reads, contains(('tom', 0, 60)));
    }, variant: pointer);

    testWidgets('without TMDB data the box offers titles only', (t) async {
      final rig = _Rig(t, _Repo(tmdb: false));
      await rig.pump();
      expect(find.text('Search titles'), findsOneWidget);
      expect(pill('Genre'), findsNothing);
      await rig.type('tom');
      expect(titleLine(4), findsOneWidget);
      expect(find.text('Actors'), findsNothing);
      expect(find.byType(PeopleStrip), findsNothing);
    }, variant: pointer);

    testWidgets('a large library is read a page at a time', (t) async {
      final rig = _Rig(t, _Repo(filler: 40000));
      await rig.pump(size: const Size(1920, 1080));
      expect(rig.repo.reads, [('', 0, 60)]);
      expect(results('Showing all · 60+ matches'), findsOneWidget);
    }, variant: pointer);

    testWidgets('typing at the tabs searches after 250 ms and shows Search', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await t.tap(box);
      await t.pump();
      await t.enterText(box, 'dun');
      await t.pump(const Duration(milliseconds: 200));
      expect((rig.tab, rig.applied, rig.query), (tabHome, '', 'dun'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pumpAndSettle();
      expect((rig.tab, rig.applied), (tabSearch, 'dun'));
      expect(results('Showing results for dun · 2 matches'), findsOneWidget);
      expect(find.byType(TitleCard), findsNWidgets(2));
      expect(focused(t, 'search-field'), isTrue);
      expect(list, findsOneWidget);
    }, variant: pointer);

    testWidgets('a tab chosen while the text settles is not taken away', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await t.tap(box);
      await t.pump();
      await t.enterText(box, 'dun');
      await ctrl(t, LogicalKeyboardKey.digit3);
      await rig.settle();
      expect((rig.tab, rig.applied), (tabDownloads, 'dun'));
      expect(list, findsNothing, reason: 'another tab closes the list');
    }, variant: pointer);

    testWidgets('text set from elsewhere shows in the box and the results', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump();
      rig.container.read(searchQueryProvider.notifier).set('arrival');
      await rig.settle();
      expect(rig.text.text, 'arrival');
      expect(find.byType(TitleCard), findsOneWidget);
      expect(list, findsNothing);
    }, variant: pointer);
  });

  group('suggestions', () {
    testWidgets('lines for the text, titles and actors', (t) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('t');
      expect(searchLine, findsOneWidget);
      expect(find.text('Search for "t"'), findsOneWidget);
      expect(titleLine(4), findsNothing, reason: 'too short to look up');
      await rig.type('tom');
      expect(titleLine(4), findsOneWidget);
      expect(personLine(10), findsOneWidget);
      expect(
        find.descendant(of: list, matching: find.text('Actors')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('suggest-filtered')), findsNothing);
      expect(rig.repo.reads, contains(('tom', 0, 8)));
      await rig.type('qqqq');
      expect(find.text('No suggestions.'), findsOneWidget);
      await rig.type('');
      expect(list, findsNothing);
    }, variant: pointer);

    testWidgets('says when filters narrow the titles', (t) async {
      final rig = _Rig(t);
      await rig.pump(
        preset: const BrowseFilter(kind: TitleKind.movie, years: {2021}),
      );
      await rig.type('dune');
      expect(find.text('2 search filters apply to the titles'), findsOneWidget);
      expect(titleLine(1), findsOneWidget);
      expect(titleLine(2), findsNothing);
    }, variant: pointer);

    testWidgets('Up and Down choose, Enter opens a title', (t) async {
      final handle = t.ensureSemantics();
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('dune');
      expect(_selected(t, searchLine), isTrue);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(_selected(t, searchLine), isFalse);
      expect(_selected(t, titleLine(1)), isTrue);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(_selected(t, titleLine(2)), isTrue);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(_selected(t, searchLine), isTrue, reason: 'wraps');
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(_selected(t, titleLine(2)), isTrue);
      expect(rig.text.text, 'dune', reason: 'choosing leaves the text');
      await press(t, LogicalKeyboardKey.enter);
      expect(t.widget<TitleScreen>(find.byType(TitleScreen)).titleId, 2);
      expect(rig.content.canPop(), isTrue);
      expect(find.byKey(const Key('shell-top')), findsOneWidget);
      expect(list, findsNothing);
      expect(focused(t, 'search-field'), isFalse);
      handle.dispose();
    }, variant: pointer);

    testWidgets('Enter on the first line searches at once', (t) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await t.tap(box);
      await t.pump();
      await t.enterText(box, 'arr');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect((rig.tab, rig.applied), (tabSearch, 'arr'));
      expect(list, findsNothing);
      expect(focused(t, 'search-field'), isFalse);
      await t.pumpAndSettle();
      expect(find.byType(TitleCard), findsOneWidget);
    }, variant: pointer);

    testWidgets('Esc closes, then clears, then unfocuses; Down reopens', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('dune');
      await press(t, LogicalKeyboardKey.escape);
      expect(list, findsNothing);
      expect(rig.text.text, 'dune');
      expect(focused(t, 'search-field'), isTrue);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(list, findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      await press(t, LogicalKeyboardKey.escape);
      await rig.settle();
      expect((rig.text.text, rig.applied), ('', ''));
      expect(focused(t, 'search-field'), isTrue);
      await press(t, LogicalKeyboardKey.escape);
      expect(focused(t, 'search-field'), isFalse);
      expect(rig.tab, tabSearch);
    }, variant: pointer);

    testWidgets('a list closed with Esc comes back on a click or Ctrl+K', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('dune');
      await press(t, LogicalKeyboardKey.escape);
      await t.tap(box, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(list, findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      await ctrl(t, LogicalKeyboardKey.keyK);
      expect(list, findsOneWidget);
    }, variant: pointer);

    testWidgets('"/" and Ctrl+K reach the box and select its text', (t) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      expect(find.text('/'), findsOneWidget, reason: 'the hint of the key');
      await press(t, LogicalKeyboardKey.slash, character: '/');
      expect(focused(t, 'search-field'), isTrue);
      expect(find.text('/'), findsNothing);
      await rig.type('dune');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await ctrl(t, LogicalKeyboardKey.keyK);
      expect(focused(t, 'search-field'), isTrue);
      expect(rig.text.selection.textInside(rig.text.text), 'dune');
      expect(list, findsOneWidget);
    }, variant: pointer);

    testWidgets('a click elsewhere closes it; the clear button keeps the box', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('dune');
      await t.tap(find.byTooltip('Clear'), kind: PointerDeviceKind.mouse);
      await rig.settle();
      expect((rig.text.text, rig.applied), ('', ''));
      expect(focused(t, 'search-field'), isTrue);
      await rig.type('dune');
      await t.tapAt(const Offset(1240, 680), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(list, findsNothing);
      expect(focused(t, 'search-field'), isFalse);
      expect(rig.text.text, 'dune');
    }, variant: pointer);

    testWidgets('pointing never changes what Enter does', (t) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('dune');
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(titleLine(2)));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(TitleScreen), findsNothing);
      expect(rig.applied, 'dune');
    }, variant: pointer);

    testWidgets('an actor: filter set, text cleared, their titles shown', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await rig.type('tom');
      await t.tap(personLine(10), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(rig.filter.personId, 10);
      expect((rig.tab, rig.text.text, rig.applied), (tabSearch, '', ''));
      expect(list, findsNothing);
      expect(focused(t, 'search-field'), isFalse);
      expect(pill('Actor'), findsOneWidget);
      expect(find.byType(PeopleStrip), findsNothing);
    }, variant: pointer);
  });

  group('over a pushed page', () {
    testWidgets('typing only suggests; Enter leaves and searches', (t) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await rig.push('a');
      final reads = rig.repo.reads.length;
      await rig.type('dune');
      await rig.settle();
      expect(find.text('page a'), findsOneWidget);
      expect((rig.tab, rig.query, rig.applied), (tabHome, '', ''));
      expect(titleLine(1), findsOneWidget);
      expect(
        rig.repo.reads.skip(reads).where((r) => r.$3 != 8),
        isEmpty,
        reason: 'only the suggestions were read',
      );
      await press(t, LogicalKeyboardKey.enter);
      expect(find.text('page a'), findsNothing);
      expect(
        (rig.tab, rig.query, rig.applied, rig.text.text),
        (tabSearch, 'dune', 'dune', 'dune'),
      );
      expect(find.byType(TitleCard), findsNWidgets(2));
    }, variant: pointer);

    testWidgets('a draft is dropped when the page is left', (t) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.type('dune');
      await rig.push('a');
      expect(list, findsNothing, reason: 'navigating closes the list');
      await rig.type('arr');
      // Esc: the list, the draft, the box; the page stays throughout.
      await press(t, LogicalKeyboardKey.escape);
      await press(t, LogicalKeyboardKey.escape);
      await rig.settle();
      expect((rig.text.text, rig.applied), ('', 'dune'));
      await rig.type('arr');
      await altLeft(t);
      expect(find.text('page a'), findsNothing);
      expect((rig.text.text, rig.applied), ('dune', 'dune'));
      expect(list, findsNothing);
      expect(find.byType(TitleCard), findsNWidgets(2));
    }, variant: pointer);

    testWidgets('a suggested title opens over it', (t) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.push('a');
      await rig.type('arr');
      await t.tap(titleLine(3), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(t.widget<TitleScreen>(find.byType(TitleScreen)).titleId, 3);
      rig.content.pop();
      await t.pumpAndSettle();
      expect(find.text('page a'), findsOneWidget);
      expect(rig.applied, '');
    }, variant: pointer);

    testWidgets('a suggested actor leaves it for their titles', (t) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await rig.push('a');
      await rig.type('tom');
      await t.tap(personLine(10), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(find.text('page a'), findsNothing);
      expect((rig.tab, rig.filter.personId), (tabSearch, 10));
      expect(rig.text.text, '');
    }, variant: pointer);

    testWidgets('a page opened before the text settles stays', (t) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await t.tap(box);
      await t.pump();
      await t.enterText(box, 'dun');
      await rig.push('a');
      await rig.settle();
      expect(find.text('page a'), findsOneWidget);
      expect((rig.tab, rig.applied), (tabHome, 'dun'));
    }, variant: pointer);
  });

  group('touch tablet', () {
    testWidgets('the bar box suggests; a tap picks, a tap outside closes', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(size: _tablet);
      expect(find.byType(TopSearch), findsOneWidget);
      expect(find.text('/'), findsNothing);
      await rig.type('dune');
      expect(list, findsOneWidget);
      await t.tapAt(const Offset(780, 1250));
      await t.pumpAndSettle();
      expect(list, findsNothing);
      expect(focused(t, 'search-field'), isFalse);
      await t.tap(box);
      await t.pumpAndSettle();
      await t.tap(titleLine(2));
      await t.pumpAndSettle();
      expect(t.widget<TitleScreen>(find.byType(TitleScreen)).titleId, 2);
    });

    testWidgets('system back closes the list before leaving', (t) async {
      final rig = _Rig(t);
      await rig.pump(size: _tablet);
      await rig.type('dune');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(list, findsNothing);
      expect(rig.appExits, 0);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(rig.appExits, 1);
    });

    testWidgets('system back over a pushed page closes only the list', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(size: _tablet);
      await rig.push('a');
      await rig.type('dune');
      expect(list, findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(list, findsNothing);
      expect(find.text('page a'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('page a'), findsNothing);
      expect(rig.appExits, 0);
    });

    testWidgets('the list ends above the soft keyboard', (t) async {
      final rig = _Rig(t);
      await rig.pump(size: const Size(1280, 800));
      await rig.type('tom');
      t.view.viewInsets = const FakeViewPadding(bottom: 560);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(t.getRect(list).bottom, lessThanOrEqualTo(240));
      expect(t.takeException(), isNull);
    });
  });

  group('resizing', () {
    testWidgets('keeps text, cursor, focus, filters and the one box', (
      t,
    ) async {
      final rig = _Rig(t);
      await rig.pump(preset: const BrowseFilter(years: {2021}));
      await rig.type('dune');
      rig.text.selection = const TextSelection.collapsed(offset: 2);
      for (final size in const [_narrow, Size(940, 1050), _narrow, _wide]) {
        await rig.resize(size);
        expect(box, findsOneWidget, reason: '$size');
        expect(focused(t, 'search-field'), isTrue, reason: '$size');
        expect(rig.text.text, 'dune', reason: '$size');
        expect(rig.text.selection.baseOffset, 2, reason: '$size');
        expect(rig.applied, 'dune');
        expect(rig.filter.years, {2021});
        expect(list, size == _narrow ? findsNothing : findsOneWidget);
      }
    }, variant: pointer);

    testWidgets('an unfocused box stays unfocused', (t) async {
      final rig = _Rig(t);
      await rig.pump();
      await rig.resize(_narrow);
      expect(focused(t, 'search-field'), isFalse);
      await rig.resize(_wide);
      expect(focused(t, 'search-field'), isFalse);
    }, variant: pointer);

    testWidgets('a hidden compact box does not take the focus', (t) async {
      final rig = _Rig(t);
      await rig.pump(tab: tabHome);
      await press(t, LogicalKeyboardKey.slash, character: '/');
      await rig.resize(_narrow);
      expect(rig.tab, tabHome);
      final field = FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<TextField>();
      expect(field, isNull);
    }, variant: pointer);

    testWidgets('keeps the place in the results', (t) async {
      final rig = _Rig(t);
      await rig.pump();
      // The guide scrolls too: only the results are meant.
      ScrollPosition position() => t
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.descendant(
                    of: find.byType(SearchScreen),
                    matching: find.byType(CustomScrollView),
                  ),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      position().jumpTo(700);
      await t.pumpAndSettle();
      final reads = rig.repo.reads.length;
      await rig.resize(_narrow);
      expect(position().pixels, 700);
      await rig.resize(_wide);
      expect(position().pixels, 700);
      expect(rig.repo.reads.length, reads, reason: 'nothing read again');
    }, variant: pointer);

    for (final (from, to) in const [(_wide, _narrow), (_narrow, _wide)]) {
      testWidgets('an open picker stays and still applies '
          '(from ${from.width.toInt()})', (t) async {
        final rig = _Rig(t);
        await rig.pump(size: from);
        await t.tap(pill('Year'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('facet-2010s')));
        await rig.resize(to);
        expect(find.text('Show results'), findsOneWidget);
        await t.tap(find.text('Show results'));
        await t.pumpAndSettle();
        expect(rig.filter.hasYearFilter, isTrue);
        expect(find.text('2010s'), findsOneWidget);
        expect(t.takeException(), isNull);
      }, variant: pointer);
    }
  });

  group('semantics', () {
    testWidgets('chips say what they are and their x what it clears', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final rig = _Rig(t);
      await rig.pump(preset: const BrowseFilter(years: {2021}));
      expect(
        t.getSemantics(pill('Year')),
        isSemantics(label: '2021', isButton: true, isSelected: true),
      );
      expect(find.bySemanticsLabel('Clear year filter'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Clear .* filter')), findsOneWidget);
      await rig.type('tom');
      expect(
        find.bySemanticsLabel(RegExp(r'^Tom Hanks\n7 titles$')),
        findsWidgets,
      );
      handle.dispose();
    }, variant: pointer);
  });
}
