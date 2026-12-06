/// The title / watch page: preview, one player slot across layouts, episodes,
/// replace and close ordering, fullscreen, keys, semantics.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/crawler/title_files.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/features/title/title_providers.dart';
import 'package:watchdog/features/title/ui/file_tile.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';
import 'package:watchdog/features/title/ui/watch_layout.dart';
import 'package:watchdog/tmdb/tmdb_providers.dart';

import '../player/player_fakes.dart';
import '../ui/fakes.dart';
import '../ui/title_files_ui_test.dart' show LazyRepo, lazyTitle, movieClient;
import '../ui/tmdb_helpers.dart' show fakeKey, sampleInfo;
import 'harness.dart';
import 'shell_harness.dart';
import 'watch_harness.dart';

/// Counts how often a title is read (a provider that was invalidated reads
/// again).
class CountingRepo extends FakeRepository {
  CountingRepo() : super(titles: library(), files: libraryFiles());
  var titleReads = 0;

  @override
  Future<MediaTitle?> title(int id) {
    titleReads++;
    return super.title(id);
  }
}

void main() {
  _deepMatrix();
  _sizeMatrix();
  _preview();
  _onePlayer();
  _episodes();
  _replaceAndClose();
  _external();
  _fullscreen();
  _keys();
  _local();
  _semantics();
  _theater();
}

// ------------------------------------------------------------- size matrix

void _sizeMatrix() {
  Future<void> run(
    WidgetTester t,
    Size size,
    double scale,
    AppPalette palette,
  ) async {
    for (final title in [film, show]) {
      final rig = await pumpWatch(
        t,
        size: size,
        textScale: scale,
        palette: palette,
        titleId: title.id,
      );
      final why = '${title.name} $size x$scale ${palette.id}';
      expect(t.takeException(), isNull, reason: why);
      expect(rig.players.created, 0, reason: 'a preview has no player: $why');
      expect(previewPlay, findsOneWidget, reason: why);
      final wide = size.width >= Dim.twoColumn;
      expect(
        find.byType(WideLayout),
        wide ? findsOneWidget : findsNothing,
        reason: why,
      );
      expect(
        find.byType(PinnedLayout),
        wide ? findsNothing : findsOneWidget,
        reason: why,
      );
      final box = slotRect(t);
      expect(box.left, greaterThanOrEqualTo(0), reason: why);
      expect(box.right, lessThanOrEqualTo(size.width + 0.01), reason: why);
      expect(
        box.height,
        lessThanOrEqualTo(size.height * theaterHeightFraction + 0.01),
        reason: why,
      );
      expect(box.width / box.height, closeTo(16 / 9, 0.05), reason: why);
      if (wide) {
        expect(
          box.width,
          lessThanOrEqualTo(size.width - Dim.sideMin),
          reason: why,
        );
      } else {
        // Pinned on top, as wide as the window unless the height caps it.
        expect(box.top, 0, reason: why);
      }

      await t.tap(previewPlay);
      await t.pumpAndSettle();
      expect(rig.players.created, 1, reason: 'Play makes one player: $why');
      expect(slotRect(t), box, reason: 'the slot does not move: $why');
      expect(t.takeException(), isNull, reason: why);
    }
  }

  for (final palette in allPalettes) {
    for (final scale in textScales) {
      for (final size in touchSizes) {
        testWidgets(
          'matrix touch ${size.width.toInt()}x${size.height.toInt()} '
          '${palette.id} x$scale',
          (t) => run(t, size, scale, palette),
        );
      }
      for (final size in pointerSizes) {
        testWidgets(
          'matrix pointer ${size.width.toInt()}x${size.height.toInt()} '
          '${palette.id} x$scale',
          (t) => run(t, size, scale, palette),
          variant: pointer,
        );
      }
    }
  }
}

// ------------------------------------------- the whole page, not its top

/// Every block of the page at big text: TMDB details with a cast, files or
/// episodes, the related titles. Scrolled to the end of every scroll view, so
/// that nothing below the first screen overflows either.
void _deepMatrix() {
  Future<void> run(
    WidgetTester t,
    Size size,
    double scale,
    AppPalette palette,
  ) async {
    for (final title in [film, show]) {
      final repo = libraryRepo();
      repo.tmdbData[title.id] = sampleInfo(title.id);
      final rig = await pumpWatch(
        t,
        size: size,
        textScale: scale,
        palette: palette,
        titleId: title.id,
        repo: repo,
        autoplay: playlistOf(title.id),
        tmdbKey: fakeKey,
        overrides: [
          tmdbHttpClientProvider.overrideWithValue(
            MockClient((r) async => throw StateError('no network: ${r.url}')),
          ),
        ],
      );
      final why = '${title.name} $size x$scale ${palette.id}';
      expect(find.text('Keanu Reeves'), findsWidgets, reason: why);
      for (final scrollable
          in find.byType(CustomScrollView).evaluate().toList()) {
        await t.fling(
          find.byElementPredicate((e) => e == scrollable),
          const Offset(0, -6000),
          8000,
        );
        await t.pumpAndSettle();
      }
      for (final scrollable
          in find.byType(SingleChildScrollView).evaluate().toList()) {
        final f = find.byElementPredicate((e) => e == scrollable);
        if (t.getSize(f).height < 100) continue; // the chip row
        await t.fling(f, const Offset(0, -6000), 8000);
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull, reason: why);
      expect(rig.players.created, 1, reason: why);
      expect(rig.players.disposed, 0, reason: why);
    }
  }

  const sizes = [
    (Size(360, 640), false),
    (Size(915, 412), false),
    (Size(1280, 800), false),
    (Size(360, 480), true),
    (Size(800, 400), true),
    (Size(940, 1050), true),
    (Size(1280, 720), true),
    (Size(1920, 1080), true),
  ];
  for (final palette in allPalettes) {
    for (final scale in textScales) {
      for (final (size, mouse) in sizes) {
        testWidgets(
          'deep ${mouse ? 'pointer' : 'touch'} ${size.width.toInt()}x'
          '${size.height.toInt()} ${palette.id} x$scale',
          (t) => run(t, size, scale, palette),
          variant: mouse ? pointer : const DefaultTestVariant(),
        );
      }
    }
  }
}

// ----------------------------------------------------------------- preview

void _preview() {
  testWidgets('a preview creates no player; Play creates exactly one', (
    t,
  ) async {
    final rig = await pumpWatch(t);
    expect(rig.players.created, 0);
    expect(fakePlayer, findsNothing);
    expect(find.text('The.Film.2020.1080p.mkv'), findsWidgets);
    await t.tap(find.byKey(const Key('preview-play')));
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    expect(rig.players.control!.loads.single.current.id, 11);
    expect(previewPlay, findsNothing);
    // Pressing the page's own Play again plays in the same player.
    await t.ensureVisible(playChip);
    await t.tap(playChip);
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    expect(rig.players.disposed, 0);
    expect(rig.players.control!.loads, hasLength(2));
  });

  testWidgets('a movie plays one file; versions do not queue', (t) async {
    final rig = await pumpWatch(t);
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    final q = rig.players.control!.loads.single;
    expect(q.length, 1);
    expect(q.hasNext, isFalse);
    // The second version has its own row: it plays alone too.
    await t.tap(find.byKey(const ValueKey('file-12')));
    await t.pumpAndSettle();
    final second = rig.players.control!.loads.last;
    expect(second.current.id, 12);
    expect(second.length, 1);
    expect(rig.players.created, 1);
  });

  testWidgets('opened with a queue, the page plays at once', (t) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    expect(rig.players.created, 1);
    expect(previewPlay, findsNothing);
    expect(rig.players.control!.loads.single.current.id, 11);
  });

  testWidgets('a series preview names the episode and Resume follows it', (
    t,
  ) async {
    final repo = libraryRepo()
      ..watched[51] = true
      ..progress[52] = const WatchState(
        fileId: 52,
        positionMs: 500,
        durationMs: 1000,
      );
    final rig = await pumpWatch(
      t,
      size: const Size(600, 1800),
      titleId: 5,
      repo: repo,
    );
    expect(find.textContaining('S01 · E02'), findsWidgets);
    expect(find.widgetWithText(FilledButton, 'Resume'), findsOneWidget);
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    expect(rig.players.control!.loads.single.current.id, 52);
    // The header follows what plays.
    await t.tap(find.byKey(const ValueKey('file-53')));
    await t.pumpAndSettle();
    expect(find.textContaining('S01 · E03'), findsWidgets);
  });

  testWidgets('files not loaded yet: Play waits, then works', (t) async {
    final gate = Completer<void>();
    final r = LazyRepo(lazyTitle(1, 'Film', fileCount: 1));
    final c = movieClient()..gate = gate;
    final rig = await pumpWatch(
      t,
      repo: r,
      settle: false,
      overrides: [
        titleFilesLoaderProvider.overrideWith(
          (ref) => TitleFilesLoader(
            repo: r,
            client: c,
            options: const TitleLoadOptions(backoffBase: Duration.zero),
          ),
        ),
      ],
    );
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(t.widget<FilledButton>(playChip).onPressed, isNull);
    await t.tap(previewPlay, warnIfMissed: false);
    await t.pump();
    expect(rig.players.created, 0, reason: 'nothing to play yet');
    gate.complete();
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(playChip).onPressed, isNotNull);
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
  });
}

// --------------------------------------------------------- one player State

void _onePlayer() {
  testWidgets('one player across scroll, resize, theater and fullscreen', (
    t,
  ) async {
    final rig = await pumpWatch(
      t,
      size: const Size(1280, 800),
      titleId: 5,
      autoplay: playlistOf(5),
    );
    final first = rig.players.control!;
    void same(String when) {
      expect(rig.players.created, 1, reason: when);
      expect(rig.players.disposed, 0, reason: when);
      expect(identical(rig.players.control, first), isTrue, reason: when);
      expect(fakePlayer, findsOneWidget, reason: when);
      expect(t.takeException(), isNull, reason: when);
    }

    same('start');
    // Scroll both columns.
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -300));
    await t.pump();
    same('scrolled');
    // Theater (pointer, wide).
    rig.players.onTheater!(true);
    await t.pumpAndSettle();
    expect(rig.players.theater, isTrue);
    same('theater');
    rig.players.onTheater!(false);
    await t.pumpAndSettle();
    same('theater off');
    // Narrow: the pinned layout takes the same player.
    useView(t, const Size(700, 900));
    await t.pumpAndSettle();
    expect(find.byType(PinnedLayout), findsOneWidget);
    same('narrow');
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -200));
    await t.pump();
    same('narrow scrolled');
    // Wide again.
    useView(t, const Size(1500, 900));
    await t.pumpAndSettle();
    expect(find.byType(WideLayout), findsOneWidget);
    same('wide again');
    // Fullscreen and back.
    rig.players.onFullscreen!(true);
    await t.pumpAndSettle();
    expect(find.byType(WideLayout), findsNothing);
    expect(find.byType(PinnedLayout), findsNothing);
    same('fullscreen');
    rig.players.onFullscreen!(false);
    await t.pumpAndSettle();
    same('fullscreen off');
  }, variant: pointer);

  testWidgets('a phone keeps its player when it rotates', (t) async {
    final rig = await pumpWatch(
      t,
      size: const Size(400, 900),
      autoplay: playlistOf(1),
    );
    final first = rig.players.control!;
    useView(t, const Size(915, 412));
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    expect(rig.players.disposed, 0);
    expect(identical(rig.players.control, first), isTrue);
    expect(t.takeException(), isNull);
    // Touch has no theater, wide or not.
    useView(t, const Size(1280, 800));
    await t.pumpAndSettle();
    expect(rig.players.onTheater, isNull);
    expect(rig.players.created, 1);
  });

  testWidgets('the slot is pinned while the page scrolls (touch)', (t) async {
    final rig = await pumpWatch(
      t,
      size: const Size(400, 800),
      titleId: 5,
      autoplay: playlistOf(5),
    );
    final before = slotRect(t);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -400));
    await t.pump();
    expect(slotRect(t), before);
    expect(rig.players.created, 1);
  });
}

// ---------------------------------------------------------------- episodes

/// Tall enough that every episode row is built.
const tall = Size(600, 1800);

void _episodes() {
  testWidgets('switching episodes keeps one player; the row follows', (
    t,
  ) async {
    final rig = await pumpWatch(t, size: tall, titleId: 5);
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('file-53')));
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    expect(rig.players.control!.loads.map((p) => p.current.id), [51, 53]);
    expect(
      t.widget<FileTile>(find.byKey(const ValueKey('file-53'))).playing,
      isTrue,
    );
    expect(
      t.widget<FileTile>(find.byKey(const ValueKey('file-51'))).playing,
      isFalse,
    );
  });

  testWidgets('a second pick while the player boots: the last one wins', (
    t,
  ) async {
    final rig = await pumpWatch(t, size: tall, titleId: 5);
    // No frame between the two: the player has not mounted for the first yet.
    final a = find.byKey(const ValueKey('file-52'));
    final b = find.byKey(const ValueKey('file-54'));
    final onA = t.widget<FileTile>(a).onPlay!;
    final onB = t.widget<FileTile>(b).onPlay!;
    onA();
    onB();
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    final loads = rig.players.control!.loads.map((p) => p.current.id).toList();
    expect(loads.last, 54, reason: 'what was asked last plays: $loads');
    expect(t.widget<FileTile>(b).playing, isTrue);
    expect(t.widget<FileTile>(a).playing, isFalse);
  });

  testWidgets('a quick double switch with the player up: last wins', (t) async {
    final rig = await pumpWatch(
      t,
      size: tall,
      titleId: 5,
      autoplay: playlistOf(5),
    );
    final b = find.byKey(const ValueKey('file-53'));
    final c = find.byKey(const ValueKey('file-54'));
    t.widget<FileTile>(b).onPlay!();
    t.widget<FileTile>(c).onPlay!();
    await t.pumpAndSettle();
    final ids = rig.players.control!.loads.map((p) => p.current.id).toList();
    expect(ids.sublist(ids.length - 2), [53, 54]);
    expect(t.widget<FileTile>(c).playing, isTrue);
    expect(rig.players.created, 1);
  });

  testWidgets('Play season sends the season queue to the same player', (
    t,
  ) async {
    final rig = await pumpWatch(t, titleId: 5);
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    await t.tap(find.text('Play season'));
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    final q = rig.players.control!.loads.last;
    expect(q.current.id, 51);
    expect(q.items.map((f) => f.id), [51, 52, 53, 54, 61, 62, 63]);
  });

  testWidgets('the autoplay switch writes the setting', (t) async {
    final rig = await pumpWatch(t, titleId: 5);
    expect(rig.settings!.value.autoplayNext, isTrue);
    await t.ensureVisible(find.byKey(const Key('autoplay-switch')));
    await t.tap(find.byKey(const Key('autoplay-switch')));
    await t.pumpAndSettle();
    expect(rig.settings!.value.autoplayNext, isFalse);
    await t.tap(find.byKey(const Key('autoplay-switch')));
    await t.pumpAndSettle();
    expect(rig.settings!.value.autoplayNext, isTrue);
  });

  testWidgets('with a mouse the season of Resume is open', (t) async {
    final repo = libraryRepo()
      ..watched.addAll({
        for (final id in [51, 52, 53, 54]) id: true,
      });
    final rig = await pumpWatch(t, titleId: 5, repo: repo);
    expect(rig.players.created, 0);
    expect(find.byKey(const ValueKey('file-61')), findsOneWidget);
    expect(find.byKey(const ValueKey('file-51')), findsNothing);
  }, variant: pointer);
}

// ------------------------------------------------------ replace and closing

void _replaceAndClose() {
  testWidgets('replace waits for the old close(), then shows the new page', (
    t,
  ) async {
    final gate = Completer<void>();
    final players = FakeInlinePlayers()..closeGate = gate;
    final rig = await pumpWatch(t, players: players, autoplay: playlistOf(1));
    final old = players.control!;
    players.closeGate = null;
    unawaited(rig.launch(playlistOf(2)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(old.closes, 1, reason: 'the old player is being closed');
    expect(rig.titleId, 1, reason: 'still the old page');
    expect(players.created, 1, reason: 'the new player waits');
    gate.complete();
    await t.pumpAndSettle();
    expect(rig.titleId, 2);
    expect(rig.pages, 1);
    expect(players.created, 2);
    expect(players.disposed, 1);
    expect(players.control!.loads.single.current.titleId, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('a page of the same title plays the queue itself', (t) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    await rig.launch(playlistOf(1, file: 2));
    await t.pumpAndSettle();
    expect(rig.pages, 1);
    expect(rig.players.created, 1);
    expect(rig.players.control!.loads.last.current.id, 12);
  });

  testWidgets('back, then play at once: the close is tracked until it ends', (
    t,
  ) async {
    final gate = Completer<void>();
    final players = FakeInlinePlayers()..closeGate = gate;
    final rig = await pumpWatch(
      t,
      players: players,
      below: true,
      autoplay: playlistOf(1),
    );
    final container = rig.container;
    final disposals = container.read(playerDisposalProvider);
    expect(disposals.busy, isFalse);
    unawaited(rig.navigator.maybePop());
    await t.pumpAndSettle();
    expect(find.byType(TitleScreen), findsNothing);
    expect(players.controls.single.closes, 1);
    expect(disposals.busy, isTrue, reason: 'a new session must wait for it');
    players.closeGate = null;
    await rig.launch(playlistOf(2));
    await t.pumpAndSettle();
    expect(rig.titleId, 2);
    expect(disposals.busy, isTrue, reason: 'still tearing down');
    gate.complete();
    await t.pumpAndSettle();
    expect(disposals.busy, isFalse);
  });

  testWidgets('leaving invalidates the title only after the close', (t) async {
    final gate = Completer<void>();
    final players = FakeInlinePlayers()..closeGate = gate;
    final repo = CountingRepo();
    final rig = await pumpWatch(
      t,
      players: players,
      repo: repo,
      below: true,
      autoplay: playlistOf(1),
    );
    final container = rig.container;
    unawaited(rig.navigator.maybePop());
    await t.pumpAndSettle();
    expect(find.byType(TitleScreen), findsNothing);
    final reads = repo.titleReads;
    await container.read(titleDetailProvider(1).future);
    expect(repo.titleReads, reads, reason: 'still cached while closing');
    gate.complete();
    await t.pumpAndSettle();
    await container.read(titleDetailProvider(1).future);
    expect(repo.titleReads, greaterThan(reads), reason: 'read again after');
  });

  testWidgets('a page that never played closes nothing and leaves quietly', (
    t,
  ) async {
    final repo = CountingRepo();
    final rig = await pumpWatch(t, repo: repo, below: true);
    final container = rig.container;
    unawaited(rig.navigator.maybePop());
    await t.pumpAndSettle();
    expect(find.byType(TitleScreen), findsNothing);
    expect(rig.players.created, 0);
    final reads = repo.titleReads;
    await container.read(titleDetailProvider(1).future);
    expect(repo.titleReads, reads, reason: 'nothing was played: no refresh');
    expect(t.takeException(), isNull);
  });

  testWidgets('while it is replaced a second launch is ignored', (t) async {
    final gate = Completer<void>();
    final players = FakeInlinePlayers()..closeGate = gate;
    final rig = await pumpWatch(t, players: players, autoplay: playlistOf(1));
    players.closeGate = null;
    unawaited(rig.launch(playlistOf(2)));
    unawaited(rig.launch(playlistOf(3)));
    await t.pump();
    gate.complete();
    await t.pumpAndSettle();
    expect(rig.titleId, 2, reason: 'the first one stands');
    expect(rig.pages, 1);
  });
}

// ---------------------------------------------------------------- external

void _external() {
  testWidgets('External player pauses the in-app one first', (t) async {
    late final FakeInlinePlayers players;
    late final OrderPlatform platform;
    players = FakeInlinePlayers();
    platform = OrderPlatform(() => players.control?.pauses ?? 0);
    final rig = await pumpWatch(
      t,
      players: players,
      platform: platform,
      autoplay: playlistOf(1),
    );
    await t.ensureVisible(find.byKey(const Key('title-external')));
    await t.tap(find.byKey(const Key('title-external')));
    await t.pumpAndSettle();
    expect(platform.opened, hasLength(1));
    expect(platform.pausesAtOpen, [1], reason: 'paused before the hand-off');
    expect(rig.players.created, 1);
  });

  testWidgets('the file menu pauses first too', (t) async {
    late final FakeInlinePlayers players;
    players = FakeInlinePlayers();
    final platform = OrderPlatform(() => players.control?.pauses ?? 0);
    await pumpWatch(
      t,
      players: players,
      platform: platform,
      autoplay: playlistOf(1),
    );
    await t.longPress(find.byKey(const ValueKey('file-12')));
    await t.pumpAndSettle();
    await t.tap(find.text('Open in external player'));
    await t.pumpAndSettle();
    expect(platform.pausesAtOpen, [1]);
  });

  testWidgets('before the player exists the pause is kept for it', (t) async {
    final rig = await pumpWatch(t);
    // The page never started anything: pausing is a no-op, not an error.
    await t.ensureVisible(find.byKey(const Key('title-external')));
    await t.tap(find.byKey(const Key('title-external')));
    await t.pumpAndSettle();
    expect(rig.platform.opened, hasLength(1));
    expect(rig.players.created, 0);
    expect(t.takeException(), isNull);
  });
}

// -------------------------------------------------------------- fullscreen

void _fullscreen() {
  testWidgets('enter and leave fullscreen: shell, window and page agree', (
    t,
  ) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    expect(rig.fullscreen, isFalse);
    rig.players.onFullscreen!(true);
    await t.pumpAndSettle();
    expect(rig.fullscreen, isTrue);
    expect(rig.ui.calls, contains('fullscreen:true'));
    expect(rig.players.fullscreen, isTrue);
    // Only the player is left.
    expect(playChip, findsNothing);
    expect(fakePlayer, findsOneWidget);
    rig.players.onFullscreen!(false);
    await t.pumpAndSettle();
    expect(rig.fullscreen, isFalse);
    expect(rig.ui.calls.last, 'fullscreen:false');
    expect(rig.players.fullscreen, isFalse);
    expect(playChip, findsOneWidget);
    expect(rig.players.created, 1);
  });

  testWidgets('back leaves fullscreen first, then the page', (t) async {
    final rig = await pumpWatch(t, below: true, autoplay: playlistOf(1));
    rig.players.onFullscreen!(true);
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(rig.pages, 1, reason: 'the page stays');
    expect(rig.fullscreen, isFalse);
    expect(rig.ui.inFullscreen, isFalse);
    expect(rig.players.created, 1);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(rig.pages, 0);
    expect(find.text('base page'), findsOneWidget);
  });

  testWidgets('the shell ending fullscreen takes the page out of it', (
    t,
  ) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    rig.players.onFullscreen!(true);
    await t.pumpAndSettle();
    rig.container.read(shellFullscreenProvider.notifier).set(false);
    await t.pumpAndSettle();
    expect(rig.players.fullscreen, isFalse);
    expect(rig.ui.inFullscreen, isFalse);
    expect(playChip, findsOneWidget);
    expect(rig.players.created, 1);
  });

  testWidgets('the page going away in fullscreen gives the window back', (
    t,
  ) async {
    final rig = await pumpWatch(t, below: true, autoplay: playlistOf(1));
    rig.players.onFullscreen!(true);
    await t.pumpAndSettle();
    final container = rig.container;
    rig.navigator.pop();
    await t.pumpAndSettle();
    expect(rig.pages, 0);
    expect(container.read(shellFullscreenProvider), isFalse);
    expect(rig.ui.inFullscreen, isFalse);
    expect(rig.ui.calls.last, 'fullscreen:false');
  });

  testWidgets('replacing a page in fullscreen leaves it first', (t) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    rig.players.onFullscreen!(true);
    await t.pumpAndSettle();
    await rig.launch(playlistOf(2));
    await t.pumpAndSettle();
    expect(rig.titleId, 2);
    expect(rig.fullscreen, isFalse);
    expect(rig.ui.inFullscreen, isFalse);
  });

  testWidgets('in the shell: Esc, back and a tab each end fullscreen', (
    t,
  ) async {
    final rig = await pumpShellWatch(
      t,
      size: const Size(1280, 800),
      autoplay: playlistOf(1),
    );
    Future<void> enter() async {
      rig.players.onFullscreen!(true);
      await t.pumpAndSettle();
      expect(rig.fullscreen, isTrue);
    }

    await enter();
    await press(t, LogicalKeyboardKey.escape);
    expect(rig.fullscreen, isFalse, reason: 'Esc');
    expect(rig.pages, 1, reason: 'the page stays');
    expect(rig.ui.inFullscreen, isFalse);
    expect(rig.players.fullscreen, isFalse);

    await enter();
    final nav = rig.container.read(shellNavProvider);
    nav.back();
    await t.pumpAndSettle();
    expect(rig.fullscreen, isFalse, reason: 'chrome back');
    expect(rig.pages, 1);

    await enter();
    nav.goTab(1);
    await t.pumpAndSettle();
    expect(rig.fullscreen, isFalse, reason: 'a tab');
    expect(rig.pages, 0);
    expect(rig.ui.inFullscreen, isFalse);
  }, variant: pointer);

  testWidgets('theater is left with Esc before the page', (t) async {
    final rig = await pumpShellWatch(
      t,
      size: const Size(1500, 900),
      autoplay: playlistOf(1),
      theater: true,
    );
    expect(rig.players.theater, isTrue);
    await press(t, LogicalKeyboardKey.escape);
    expect(rig.players.theater, isFalse);
    expect(rig.pages, 1);
    await press(t, LogicalKeyboardKey.escape);
    expect(rig.pages, 0, reason: 'a second Esc goes back');
  }, variant: pointer);
}

// -------------------------------------------------------------------- keys

void _keys() {
  Future<void> focusPage(WidgetTester t) async {
    Focus.of(t.element(find.byType(Scaffold).first)).requestFocus();
    await t.pump();
  }

  testWidgets('keys reach the player; the page has the focus (local)', (
    t,
  ) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    await focusPage(t);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    final c = rig.players.control!;
    expect(c.keys.whereType<KeyDownEvent>(), hasLength(1));
    expect(c.localKeys.first, isTrue);
  }, variant: pointer);

  testWidgets('a focused button keeps Space: the key is not local', (t) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    await focusPage(t);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    final c = rig.players.control!;
    c.keys.clear();
    c.localKeys.clear();
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    expect(c.keys.whereType<KeyDownEvent>(), hasLength(1));
    expect(c.localKeys.first, isFalse);
  }, variant: pointer);

  testWidgets('a text field in the page keeps its keys', (t) async {
    final rig = await pumpWatch(t, autoplay: playlistOf(1));
    await focusPage(t);
    final context = t.element(find.byType(Scaffold).first);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(days: 1),
        content: TextField(key: Key('probe')),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('probe')));
    await t.pump();
    final c = rig.players.control!;
    c.keys.clear();
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(c.keys, isEmpty, reason: 'typing is not a shortcut');
    expect(rig.fullscreen, isFalse);
  }, variant: pointer);

  testWidgets('F5 reloads the files and does not refresh the library', (
    t,
  ) async {
    final r = LazyRepo(lazyTitle(1, 'Film', fileCount: 1));
    final c = movieClient();
    final rig = await pumpShellWatch(
      t,
      size: const Size(1280, 800),
      repo: r,
      overrides: [
        titleFilesLoaderProvider.overrideWith(
          (ref) => TitleFilesLoader(
            repo: r,
            client: c,
            options: const TitleLoadOptions(backoffBase: Duration.zero),
          ),
        ),
      ],
    );
    expect(c.requests, hasLength(1));
    await press(t, LogicalKeyboardKey.f5);
    expect(c.requests, hasLength(2), reason: 'the files were read again');
    expect(rig.index!.reindexed, 0, reason: 'the library was not');
    // Ctrl+R is the same.
    await ctrl(t, LogicalKeyboardKey.keyR);
    expect(c.requests, hasLength(3));
    expect(rig.index!.reindexed, 0);
    // Back on the tabs, F5 is the shell's again.
    rig.container.read(shellNavProvider).goTab(0);
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.f5);
    expect(rig.index!.reindexed, 1);
  }, variant: pointer);

  testWidgets('F5 in the preview reloads too', (t) async {
    final r = LazyRepo(lazyTitle(1, 'Film', fileCount: 1));
    final c = movieClient();
    await pumpWatch(
      t,
      repo: r,
      overrides: [
        titleFilesLoaderProvider.overrideWith(
          (ref) => TitleFilesLoader(
            repo: r,
            client: c,
            options: const TitleLoadOptions(backoffBase: Duration.zero),
          ),
        ),
      ],
    );
    expect(c.requests, hasLength(1));
    await focusPage(t);
    await t.sendKeyEvent(LogicalKeyboardKey.f5);
    await t.pumpAndSettle();
    expect(c.requests, hasLength(2));
  }, variant: pointer);

  testWidgets('without a player, keys are ignored', (t) async {
    final rig = await pumpWatch(t);
    await focusPage(t);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    expect(rig.players.created, 0);
    expect(t.takeException(), isNull);
  }, variant: pointer);
}

// ------------------------------------------------------------------- local

void _local() {
  Playlist queue() => Playlist([
    for (var i = 1; i <= 3; i++)
      MediaFile(
        id: -i,
        titleId: -1,
        name: 'download $i.mkv',
        url: '/data/download $i.mkv',
        ext: 'mkv',
        playable: true,
      ),
  ]);

  testWidgets('a local page is the player and its queue, nothing else', (
    t,
  ) async {
    final rig = await pumpWatch(t, local: queue());
    expect(rig.players.created, 1, reason: 'it plays at once');
    expect(rig.players.control!.loads.single.length, 3);
    expect(find.byKey(const Key('queue')), findsOneWidget);
    expect(find.byKey(const Key('queue-count')), findsOneWidget);
    expect(find.text('Playlist · 1/3'), findsOneWidget);
    expect(playChip, findsNothing);
    expect(find.byKey(const Key('related')), findsNothing);
    expect(find.text('More like this'), findsNothing);
    expect(find.byKey(const Key('tmdb-fix')), findsNothing);
    // A row of the queue jumps in the same player.
    await t.tap(find.text('download 3'));
    await t.pumpAndSettle();
    expect(rig.players.created, 1);
    expect(rig.players.control!.loads.last.index, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('a local page works wide, with a mouse', (t) async {
    final rig = await pumpWatch(t, size: const Size(1280, 800), local: queue());
    expect(find.byType(WideLayout), findsOneWidget);
    expect(find.byKey(const Key('queue')), findsOneWidget);
    expect(rig.players.created, 1);
    expect(t.takeException(), isNull);
  }, variant: pointer);

  testWidgets('a local page takes only its own queue', (t) async {
    final q = queue();
    final rig = await pumpWatch(t, local: q);
    final page = rig.container.read(shellFullscreenProvider);
    expect(page, isFalse);
    final host = titlePageHost(t);
    expect(host.accepts(q), isTrue);
    expect(host.accepts(playlistOf(1)), isFalse, reason: 'a title is another');
  });
}

PlaybackHost titlePageHost(WidgetTester t) =>
    PlaybackScope.maybeOf(t.element(find.byType(Scaffold).first))!;

// --------------------------------------------------------------- semantics

void _semantics() {
  testWidgets('the preview and the player have labels', (t) async {
    final h = t.ensureSemantics();
    final rig = await pumpWatch(t);
    expect(find.bySemanticsLabel('Play The Film'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Video player')), findsNothing);
    await t.tap(previewPlay);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Video player')), findsOneWidget);
    expect(find.bySemanticsLabel('Play The Film'), findsNothing);
    expect(rig.players.created, 1);
    h.dispose();
  });

  testWidgets('a preview that waits says so', (t) async {
    final h = t.ensureSemantics();
    final gate = Completer<void>();
    final r = LazyRepo(lazyTitle(1, 'Film', fileCount: 1));
    final c = movieClient()..gate = gate;
    await pumpWatch(
      t,
      repo: r,
      settle: false,
      overrides: [
        titleFilesLoaderProvider.overrideWith(
          (ref) => TitleFilesLoader(
            repo: r,
            client: c,
            options: const TitleLoadOptions(backoffBase: Duration.zero),
          ),
        ),
      ],
    );
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.bySemanticsLabel('Loading files'), findsOneWidget);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading files'), findsNothing);
    h.dispose();
  });

  testWidgets('chips and section headings are named', (t) async {
    final h = t.ensureSemantics();
    await pumpWatch(t, size: const Size(1280, 800));
    for (final label in [
      'Play',
      'Download',
      'External player',
      'Copy link',
      'Mark watched',
    ]) {
      expect(
        find.bySemanticsLabel(RegExp('^$label')),
        findsWidgets,
        reason: label,
      );
    }
    expect(
      t
          .getSemantics(find.text('Files (2)'))
          .getSemanticsData()
          .flagsCollection
          .isHeader,
      isTrue,
    );
    h.dispose();
  }, variant: pointer);

  testWidgets('the related heading is a header', (t) async {
    final h = t.ensureSemantics();
    await pumpWatch(t, size: const Size(1280, 800), titleId: 5);
    expect(find.text('More like this'), findsOneWidget);
    expect(
      t
          .getSemantics(find.text('More like this'))
          .getSemanticsData()
          .flagsCollection
          .isHeader,
      isTrue,
    );
    h.dispose();
  }, variant: pointer);
}

// ----------------------------------------------------------------- theater

void _theater() {
  testWidgets('theater: the slot takes the width, columns sit under it', (
    t,
  ) async {
    final rig = await pumpWatch(
      t,
      size: const Size(1280, 800),
      autoplay: playlistOf(1),
    );
    final side = slotRect(t);
    expect(rig.players.onTheater, isNotNull);
    rig.players.onTheater!(true);
    await t.pumpAndSettle();
    final theater = slotRect(t);
    expect(theater.top, 0);
    expect(theater.height, greaterThan(side.height));
    expect(theater.height, closeTo(800 * theaterHeightFraction, 0.5));
    expect(rig.players.created, 1);
    expect(t.takeException(), isNull);
    // Persisted for the next page.
    expect(rig.container.read(uiPrefsProvider).theater, isTrue);
  }, variant: pointer);

  testWidgets('no theater below the two-column width, or with a finger', (
    t,
  ) async {
    final narrow = await pumpWatch(
      t,
      size: const Size(940, 1050),
      autoplay: playlistOf(1),
    );
    expect(narrow.players.onTheater, isNull);
  }, variant: pointer);

  testWidgets('the page asks the player for the right fullscreen flags', (
    t,
  ) async {
    final rig = await pumpWatch(
      t,
      size: const Size(400, 800),
      autoplay: playlistOf(1),
    );
    expect(rig.players.fullscreen, isFalse);
    expect(rig.players.theater, isFalse);
    expect(rig.players.onBack, isNotNull, reason: 'phones have no app bar');
  });
}
