import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/downloads/downloads_providers.dart';
import 'package:watchdog/features/home/home_filter.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';
import 'package:watchdog/features/index/ui/refresh_library.dart';
import 'package:watchdog/features/player/player_launcher.dart';
import 'package:watchdog/features/search/search_query.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/platform/platform_api.dart';

import '../ui/fakes.dart';
import 'harness.dart';

late WidgetRef _ref;
late ShellNav _nav;
var _exits = 0;

/// The content navigator as the shell will attach it.
Future<void> _pump(WidgetTester t) async {
  _exits = 0;
  await t.pumpWidget(
    host(
      overrides: [
        shellExitFullscreenProvider.overrideWithValue(() async => _exits++),
      ],
      Consumer(
        builder: (context, ref, _) {
          _ref = ref;
          _nav = ref.read(shellNavProvider);
          return Navigator(
            key: _nav.content,
            observers: [_nav.observer],
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('tabs')),
            ),
          );
        },
      ),
    ),
  );
  await t.pumpAndSettle();
}

Route<void> _page(String text, {String? name, bool canPop = true}) =>
    MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => PopScope(
        canPop: canPop,
        child: Scaffold(body: Text(text)),
      ),
    );

Future<void> _push(WidgetTester t, Route<void> route) async {
  unawaited(_nav.content.currentState!.push(route));
  await t.pumpAndSettle();
}

bool get _full => _ref.read(shellFullscreenProvider);
void _enterFullscreen() =>
    _ref.read(shellFullscreenProvider.notifier).set(true);

/// A run that ends the way the test says.
class _Index implements IndexService {
  _Index({this.running = false});
  final bool running;
  var runs = 0;
  final result = Completer<IndexResult>();

  @override
  bool get isRunning => running;
  @override
  Future<IndexResult> reindex({
    bool full = false,
    Object? config,
    Object? cancel,
  }) {
    runs++;
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

IndexResult _result(IndexOutcome outcome, [String? message]) =>
    IndexResult(outcome: outcome, elapsed: Duration.zero, message: message);

void main() {
  group('ShellNav', () {
    testWidgets('route follows the content navigator', (t) async {
      await _pump(t);
      expect(_nav.route.value.canPop, isFalse);
      await _push(t, _page('a', name: titleRouteName));
      expect(_nav.route.value, (canPop: true, top: titleRouteName));
      await _push(t, _page('b'));
      expect(_nav.route.value, (canPop: true, top: null));
      _nav.back();
      await t.pumpAndSettle();
      expect(_nav.route.value, (canPop: true, top: titleRouteName));
      _nav.back();
      await t.pumpAndSettle();
      expect(_nav.route.value.canPop, isFalse);
      expect(find.text('tabs'), findsOneWidget);
    });

    testWidgets('a dialog on the root navigator does not count', (t) async {
      await _pump(t);
      unawaited(
        showDialog<void>(
          context: _nav.content.currentContext!,
          builder: (_) => const Dialog(child: Text('panel')),
        ),
      );
      await t.pumpAndSettle();
      expect(_nav.route.value.canPop, isFalse);
    });

    testWidgets('back on the tabs does nothing; PopScope may veto', (t) async {
      await _pump(t);
      _nav.back();
      await t.pumpAndSettle();
      expect(find.text('tabs'), findsOneWidget);
      await _push(t, _page('stays', canPop: false));
      _nav.back();
      await t.pumpAndSettle();
      expect(find.text('stays'), findsOneWidget);
    });

    testWidgets('goTab pops to the tabs and switches', (t) async {
      await _pump(t);
      await _push(t, _page('a', name: titleRouteName));
      await _push(t, _page('b'));
      _nav.goTab(tabDownloads);
      await t.pumpAndSettle();
      expect(find.text('tabs'), findsOneWidget);
      expect(_ref.read(navIndexProvider), tabDownloads);
      expect(_nav.route.value.canPop, isFalse);
      expect(_exits, 0, reason: 'was not fullscreen');
    });

    testWidgets('goTab ends fullscreen once', (t) async {
      await _pump(t);
      await _push(t, _page('a', name: titleRouteName));
      _enterFullscreen();
      _nav.goTab(tabSearch);
      await t.pumpAndSettle();
      expect((_full, _exits), (false, 1));
    });

    testWidgets('back leaves fullscreen first, then the page', (t) async {
      await _pump(t);
      await _push(t, _page('video', name: titleRouteName));
      _enterFullscreen();
      _nav.back();
      await t.pumpAndSettle();
      expect((_full, _exits), (false, 1));
      expect(find.text('video'), findsOneWidget);
      _nav.back();
      await t.pumpAndSettle();
      expect(find.text('video'), findsNothing);
      expect(_exits, 1);
    });

    for (final (how, leave) in <(String, void Function(NavigatorState))>[
      ('popped', (n) => n.pop()),
      ('removed', (n) => n.popUntil((r) => r.isFirst)),
      ('replaced', (n) => unawaited(n.pushReplacement(_page('other')))),
    ]) {
      testWidgets('a title page that is $how ends fullscreen', (t) async {
        await _pump(t);
        await _push(t, _page('video', name: titleRouteName));
        _enterFullscreen();
        leave(_nav.content.currentState!);
        await t.pumpAndSettle();
        expect((_full, _exits), (false, 1));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('leaving another page keeps fullscreen', (t) async {
      await _pump(t);
      await _push(t, _page('video', name: titleRouteName));
      await _push(t, _page('over'));
      _enterFullscreen();
      _nav.content.currentState!.pop();
      await t.pumpAndSettle();
      expect((_full, _exits), (true, 0));
    });

    testWidgets('a title page left outside fullscreen calls nothing', (
      t,
    ) async {
      await _pump(t);
      await _push(t, _page('video', name: titleRouteName));
      _nav.back();
      await t.pumpAndSettle();
      expect(_exits, 0);
    });
  });

  testWidgets('pickHomeChip keeps one chip at a time', (t) async {
    await _pump(t);
    (int?, TitleKind?) chip() =>
        (_ref.read(selectedCategoryProvider), _ref.read(homeKindProvider));
    pickHomeChip(_ref, categoryId: 3);
    expect(chip(), (3, null));
    pickHomeChip(_ref, kind: TitleKind.series);
    expect(chip(), (null, TitleKind.series));
    pickHomeChip(_ref, categoryId: 4);
    expect(chip(), (4, null));
    pickHomeChip(_ref);
    expect(chip(), (null, null));
  });

  test('search text and focus requests', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect((c.read(searchQueryProvider), c.read(searchFocusProvider)), ('', 0));
    c.read(searchQueryProvider.notifier).set('matrix');
    final seen = <int>[];
    c.listen(searchFocusProvider, (_, n) => seen.add(n));
    c.read(searchFocusProvider.notifier).request();
    c.read(searchFocusProvider.notifier).request();
    expect(c.read(searchQueryProvider), 'matrix');
    expect(seen, [1, 2]);
  });

  test('the download badge counts unfinished downloads', () async {
    final c = ProviderContainer(
      overrides: [
        downloadsProvider.overrideWith(
          (ref) => Stream.value([
            for (final s in DownloadState.values)
              DownloadProgress(id: s.name, filename: s.name, state: s),
          ]),
        ),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(activeDownloadCountProvider, (_, _) {});
    expect(sub.read(), 0, reason: 'still loading');
    await c.read(downloadsProvider.future);
    // queued, running, paused, finishing
    expect(sub.read(), 4);
  });

  group('refreshLibrary', () {
    late BuildContext context;
    late WidgetRef ref;
    final shown = ValueNotifier(true);

    Future<void> pump(WidgetTester t, _Index index) async {
      shown.value = true;
      await t.pumpWidget(
        host(
          overrides: [
            ...testOverrides(FakeRepository(), FakePlatform()),
            indexServiceProvider.overrideWithValue(index),
          ],
          Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, on, _) => on
                  ? Consumer(
                      builder: (c, r, _) {
                        context = c;
                        ref = r;
                        return Text('rev ${r.watch(revisionProvider)}');
                      },
                    )
                  : const SizedBox(),
            ),
          ),
        ),
      );
    }

    testWidgets('does nothing while a run is going', (t) async {
      final index = _Index(running: true);
      await pump(t, index);
      await refreshLibrary(context, ref);
      expect(index.runs, 0);
    });

    testWidgets('success: refreshes quietly', (t) async {
      final index = _Index();
      await pump(t, index);
      final done = refreshLibrary(context, ref);
      index.result.complete(_result(IndexOutcome.success));
      await done;
      await t.pumpAndSettle();
      expect(find.text('rev 1'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('failure: says why', (t) async {
      final index = _Index();
      await pump(t, index);
      final done = refreshLibrary(context, ref);
      index.result.complete(_result(IndexOutcome.failed, 'Server said no.'));
      await done;
      await t.pumpAndSettle();
      expect(find.text('Server said no.'), findsOneWidget);
    });

    testWidgets('survives its widget going away', (t) async {
      final index = _Index();
      await pump(t, index);
      final done = refreshLibrary(context, ref);
      shown.value = false;
      await t.pump();
      index.result.complete(_result(IndexOutcome.failed, 'Server said no.'));
      await done;
      await t.pumpAndSettle();
      expect(find.text('Server said no.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('playing opens the watch page on the nearest navigator', (
    t,
  ) async {
    final root = _Pushes(), nested = _Pushes();
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        navigatorObservers: [root],
        home: Navigator(
          observers: [nested],
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    root.count = nested.count = 0;
    // No frame is pumped afterwards, so the page never builds.
    unawaited(
      PlayerLauncher.openPlaylist(context, Playlist([mkFile(1, 1, 'a.mkv')])),
    );
    // The page plays in place, so it belongs to the shell's own navigator.
    expect((root.count, nested.count), (0, 1));
  });
}

class _Pushes extends NavigatorObserver {
  var count = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => count++;
}
