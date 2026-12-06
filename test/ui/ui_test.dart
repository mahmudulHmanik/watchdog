import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/app.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/ui/inline_player.dart';
import 'package:watchdog/features/title/ui/file_tile.dart';
import 'package:watchdog/platform/external_player.dart';

import '../player/player_fakes.dart';
import 'fakes.dart';

Category cat(int id, String name) =>
    Category(id: id, sourceId: 1, name: name, url: 'http://h/$id/');

late FakeActions actions;

/// The in-page player is a fake: what the page starts shows in its control.
late FakeInlinePlayers players;

/// The row of a file in the page's list (the preview names the file too).
Finder fileRow(String name) =>
    find.descendant(of: find.byType(FileTile), matching: find.text(name));

/// [text] in the open menu: the page's own chips say Play, Download and Copy
/// link as well.
Finder inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Future<(FakeRepository, FakePlatform)> boot(
  WidgetTester tester,
  FakeRepository repo,
) async {
  useTallView(tester);
  final platform = FakePlatform();
  actions = FakeActions();
  players = FakeInlinePlayers();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...testOverrides(repo, platform, actions),
        inlinePlayerBuilderProvider.overrideWithValue(players.builder),
      ],
      child: const WatchdogApp(),
    ),
  );
  await tester.pumpAndSettle();
  return (repo, platform);
}

/// Home's chip `chip-<id>` is the chosen one.
bool chipSelected(WidgetTester t, String id) =>
    t.widget<ChoiceChip>(find.byKey(Key('chip-$id'))).selected;

Future<void> tapNav(WidgetTester t, String label) async {
  await t.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('empty index never blocks: tabs usable, setup state on Home', (
    tester,
  ) async {
    await boot(tester, FakeRepository());
    expect(find.text('Build the index'), findsNothing);
    expect(find.text('Skip for now'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    await tapNav(tester, 'Settings');
    await tapNav(tester, 'Home');
  });

  testWidgets('home lists titles and filters by category chip', (tester) async {
    await boot(
      tester,
      FakeRepository(
        cats: [cat(1, 'English'), cat(2, 'Hindi')],
        titles: [
          mkTitle(1, 'Alpha', categoryId: 1, year: 2020),
          mkTitle(2, 'Beta', categoryId: 2),
        ],
      ),
    );
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(chipSelected(tester, 'all'), isTrue);
    await tester.tap(find.byKey(const Key('home-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('category-2')));
    await tester.pumpAndSettle();
    expect(chipSelected(tester, 'category-2'), isTrue);
    expect(chipSelected(tester, 'all'), isFalse);
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
  });

  testWidgets('category sheet: 60 categories, search, counts, All', (
    tester,
  ) async {
    await boot(
      tester,
      FakeRepository(
        cats: [
          for (var i = 1; i <= 60; i++)
            cat(i, 'Cat ${i.toString().padLeft(2, '0')}'),
        ],
        titles: [mkTitle(1, 'Alpha', categoryId: 7)],
      ),
    );
    await tester.tap(find.byKey(const Key('home-category')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category-all')), findsOneWidget);
    expect(find.byKey(const Key('category-60')), findsNothing); // lazy
    await tester.enterText(find.byKey(const Key('category-search')), 'cat 6');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category-6')), findsNothing);
    expect(find.byKey(const Key('category-60')), findsOneWidget);
    expect(find.byKey(const Key('category-all')), findsNothing);
    await tester.tap(find.byKey(const Key('category-60')));
    await tester.pumpAndSettle();
    expect(chipSelected(tester, 'category-60'), isTrue);
    expect(chipSelected(tester, 'all'), isFalse);
    await tester.tap(find.byKey(const Key('home-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('category-all')));
    await tester.pumpAndSettle();
    expect(chipSelected(tester, 'all'), isTrue);
    expect(chipSelected(tester, 'category-60'), isFalse);
  });

  testWidgets('search filters by debounced query', (tester) async {
    await boot(
      tester,
      FakeRepository(titles: [mkTitle(1, 'Dune'), mkTitle(2, 'Arrival')]),
    );
    await tapNav(tester, 'Search');
    expect(find.text('Arrival'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('search-field')), 'dun');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Arrival'), findsOneWidget); // still debouncing
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Dune'), findsOneWidget);
    expect(find.text('Arrival'), findsNothing);
  });

  testWidgets('search year facet sheet filters', (tester) async {
    await boot(
      tester,
      FakeRepository(
        titles: [
          mkTitle(1, 'Dune', year: 2021),
          mkTitle(2, 'Arrival', year: 2016),
        ],
      ),
    );
    await tapNav(tester, 'Search');
    await tester.tap(find.byKey(const Key('pill-Year')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('facet-2010s')));
    await tester.tap(find.text('Show results'));
    await tester.pumpAndSettle();
    expect(find.text('Arrival'), findsOneWidget);
    expect(find.text('Dune'), findsNothing);
  });

  group('title detail', () {
    final movie = mkTitle(1, 'Dune', quality: 1080);
    final archive = mkFile(11, 1, 'Dune.1080p.mkv', sizeKb: 2 * 1024 * 1024);
    final rar = mkFile(12, 1, 'Dune.rar', playable: false);

    testWidgets('movie file actions call platform', (tester) async {
      final (repo, platform) = await boot(
        tester,
        FakeRepository(titles: [movie], files: [archive, rar]),
      );
      await tester.tap(find.text('Dune'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1080p · MKV · 2.0 GB'), findsOneWidget);
      expect(find.textContaining('not playable'), findsOneWidget);

      expect(players.created, 0, reason: 'the page waits for Play');
      await tester.tap(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      // A row tap plays in the page's own player.
      expect(players.created, 1);
      expect(players.control!.loads.single.current.id, 11);
      expect(actions.calls, isEmpty);

      // The menu's Play goes through the launcher.
      await tester.longPress(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Play'));
      await tester.pumpAndSettle();
      expect(actions.calls, ['file:11']);

      await tester.longPress(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Open in external player'));
      await tester.pumpAndSettle();
      expect(platform.opened.single.single.url, archive.url);
      expect(players.control!.pauses, 1, reason: 'paused before the hand-off');

      await tester.longPress(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Copy link'));
      await tester.pumpAndSettle();
      expect(platform.copied, [archive.url]);

      await tester.longPress(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Download'));
      await tester.pumpAndSettle();
      expect(platform.downloads_, [archive.url]);

      await tester.longPress(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Mark as watched'));
      await tester.pumpAndSettle();
      expect(repo.watched[11], isTrue);
      // The row says Now playing while it plays; the page's chip has the mark.
      expect(find.text('Mark unwatched'), findsOneWidget);
    });

    testWidgets('archive offers only copy and download; player error shown', (
      tester,
    ) async {
      final (_, platform) = await boot(
        tester,
        FakeRepository(titles: [movie], files: [archive, rar]),
      );
      await tester.tap(find.text('Dune'));
      await tester.pumpAndSettle();
      await tester.tap(fileRow('Dune.rar'));
      await tester.pumpAndSettle();
      expect(inSheet('Open in external player'), findsNothing);
      expect(inSheet('Mark as watched'), findsNothing);
      expect(inSheet('Copy link'), findsOneWidget);
      expect(inSheet('Download'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5)); // dismiss
      await tester.pumpAndSettle();

      platform.openError = const ExternalPlayerException(
        ExternalPlayerError.noPlayer,
      );
      await tester.longPress(fileRow('Dune.1080p.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Open in external player'));
      await tester.pumpAndSettle();
      expect(find.text('No player installed'), findsOneWidget);
    });

    testWidgets('series shows language-labelled season sections', (
      tester,
    ) async {
      final show = mkTitle(5, 'Show', kind: TitleKind.series);
      final e1 = mkFile(51, 5, 'Show.S01E01.mkv', seasonId: 1);
      final e2 = mkFile(52, 5, 'Show.S01E01.hin.mkv', seasonId: 2);
      await boot(
        tester,
        FakeRepository(
          titles: [show],
          seasonList: [
            SeasonEpisodes(
              season: const Season(
                id: 1,
                titleId: 5,
                number: 1,
                label: 'Season 1',
              ),
              files: [e1],
            ),
            SeasonEpisodes(
              season: const Season(
                id: 2,
                titleId: 5,
                number: 1,
                label: 'Season 1',
                language: 'Hindi',
              ),
              files: [e2],
            ),
          ],
        ),
      );
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();
      expect(find.text('Season 1'), findsOneWidget);
      expect(find.text('Season 1 · Hindi'), findsOneWidget);
      expect(find.byKey(const ValueKey('file-51')), findsOneWidget);
    });
  });

  testWidgets('settings pages show about and index actions', (tester) async {
    await boot(tester, FakeRepository(titles: [mkTitle(1, 'A')]));
    await tapNav(tester, 'Settings');
    await tester.tap(find.byKey(const Key('settings-about')));
    await tester.pumpAndSettle();
    expect(find.text('Author: mhm'), findsOneWidget);
    expect(find.text('License: Apache-2.0'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-library')));
    await tester.pumpAndSettle();
    expect(find.text('Re-index (incremental)'), findsOneWidget);
    expect(find.text('Full re-index'), findsOneWidget);
    expect(find.text('Clear index'), findsOneWidget);
  });
}
