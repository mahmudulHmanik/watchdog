/// The soft keyboard rising and leaving: the window's insets change on every
/// frame of its animation, so nothing heavy may depend on them. The real Home,
/// Search and Downloads tabs sit in the real shell; the counts are of what is
/// rebuilt or laid out while the insets move (before the fix, on a phone: the
/// result rows 66 times, the hidden Home tab 5,994 and the Search tab 4,569
/// widgets, and every list 9 times, in 10 frames).
library;

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/ui/page_scaffold.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/title_card.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart';
import 'package:watchdog/features/downloads/ui/downloads_screen.dart';
import 'package:watchdog/features/home/ui/home_screen.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';
import 'package:watchdog/features/search/ui/search_screen.dart';
import 'package:watchdog/features/search/ui/top_search.dart';
import 'package:watchdog/features/shell/shell_frame.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import '../ui/fakes.dart';

/// An index that is up to date and stays so.
class _Index implements IndexService {
  @override
  IndexState get state => const IndexState(hasUsableData: true);
  @override
  Stream<IndexState> get states => const Stream.empty();
  @override
  bool get isRunning => false;
  @override
  void dispose() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

final _categories = [
  for (var i = 1; i <= 14; i++)
    Category(
      id: i,
      sourceId: 1,
      name: 'Category $i',
      url: 'http://h/c$i/',
      titleCount: 90,
    ),
];

/// Marks which tab a rebuilt element belongs to.
class _Tab extends StatelessWidget {
  const _Tab(this.index, this.child);
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A Settings tab with a text field at the foot of its list, as the wide
/// layouts have (the TMDB key).
class _SettingsStandIn extends StatelessWidget {
  const _SettingsStandIn();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        for (var i = 0; i < 30; i++) ListTile(title: Text('Setting $i')),
        const TextField(key: Key('settings-field')),
      ],
    ),
  );
}

/// What happened while the keyboard moved.
class _Counts {
  /// Rebuilds of each widget type (by name), anywhere.
  final rebuilt = <String, int>{};

  /// Rebuilds of any widget under each tab.
  final perTab = <int, int>{};

  /// Rebuilds of widgets outside every tab: the shell and its navigator.
  var shell = 0;

  /// Layouts of each render object type (by name).
  final laidOut = <String, int>{};

  /// Rebuilds under the tabs and outside them, frame by frame.
  final perFrame = <(int, int)>[];

  int rebuilds(String type) => rebuilt[type] ?? 0;
  int layouts(String type) => laidOut[type] ?? 0;
  int get lists => layouts('RenderSliverList') + layouts('RenderSliverGrid');
  int get inTabs => perTab.values.fold(0, (sum, n) => sum + n);
  int hidden(int visible) => perTab.entries
      .where((e) => e.key != visible)
      .fold(0, (sum, e) => sum + e.value);

  @override
  String toString() =>
      'rebuilt: TitleTile ${rebuilds('TitleTile')}, AppImage '
      '${rebuilds('AppImage')}, per tab $perTab, shell $shell; laid out: '
      'viewports ${layouts('RenderViewport')}, '
      'lists ${layouts('RenderSliverList')}, '
      'grids ${layouts('RenderSliverGrid')}; per frame (tabs, shell) $perFrame';
}

const _phone = Size(400, 800);
const _tablet = Size(800, 1280);

class _Rig {
  _Rig(this.t);
  final WidgetTester t;
  final repo = FakeRepository(
    cats: _categories,
    titles: [
      for (var i = 1; i <= 90; i++)
        mkTitle(i, 'Result $i', year: 2000 + i % 24, quality: 1080),
    ],
  );

  ShellNav get shell =>
      ProviderScope.containerOf(t.element(find.byType(ShellFrame)))
          .read(shellNavProvider);

  Future<void> pump({int tab = tabSearch, Size size = _phone}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    // Android with gesture navigation: system bars that the keyboard covers.
    t.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    t.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ...testOverrides(repo, FakePlatform(), FakeActions()),
          indexServiceProvider.overrideWithValue(_Index()),
          uiPrefsStoreProvider.overrideWithValue(MemoryUiPrefsStore()),
          shellExitFullscreenProvider.overrideWithValue(() async {}),
          initialTabProvider.overrideWithValue(tab),
        ],
        child: MaterialApp(
          theme: buildTheme(claudeDark),
          home: const ShellFrame(
            tabs: [
              _Tab(0, HomeScreen()),
              _Tab(1, SearchScreen()),
              _Tab(2, DownloadsScreen()),
              _Tab(3, _SettingsStandIn()),
            ],
            topSearch: TopSearch(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  /// The keyboard as the engine reports it: the insets grow, and the system
  /// padding they cover shrinks.
  void setKeyboard(double height) {
    t.view.viewInsets = FakeViewPadding(bottom: height);
    t.view.padding = FakeViewPadding(
      top: 24,
      bottom: (24 - height).clamp(0.0, 24.0),
    );
  }

  /// Moves the keyboard from [from] to [to] in [frames] frames and counts.
  Future<_Counts> animate(double from, double to, {int frames = 10}) async {
    final counts = _Counts();
    final printed = debugPrint;
    final layouts = debugPrintLayouts;
    final rebuilt = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      final type = element.widget.runtimeType.toString();
      counts.rebuilt[type] = (counts.rebuilt[type] ?? 0) + 1;
      var inTab = false;
      element.visitAncestorElements((a) {
        final w = a.widget;
        if (w is! _Tab) return true;
        inTab = true;
        counts.perTab[w.index] = (counts.perTab[w.index] ?? 0) + 1;
        return false;
      });
      if (!inTab) counts.shell++;
    };
    debugPrintLayouts = true;
    debugPrint = (message, {wrapWidth}) {
      final m = RegExp(r'Laying out .*?\) (\w+)#').firstMatch(message ?? '');
      if (m != null) {
        counts.laidOut[m[1]!] = (counts.laidOut[m[1]!] ?? 0) + 1;
      }
    };
    try {
      for (var i = 1; i <= frames; i++) {
        final (tabs, shell) = (counts.inTabs, counts.shell);
        setKeyboard(from + (to - from) * i / frames);
        await t.pump(const Duration(milliseconds: 16));
        counts.perFrame.add((counts.inTabs - tabs, counts.shell - shell));
      }
    } finally {
      debugPrint = printed;
      debugPrintLayouts = layouts;
      debugOnRebuildDirtyWidget = rebuilt;
    }
    await t.pumpAndSettle();
    return counts;
  }
}

final _field = find.byKey(const Key('search-field'));

/// What must not happen while the keyboard moves: no row, card, list or hidden
/// tab is built or laid out again, and the navigator does not follow it.
void _expectCalm(String what, _Counts c, {required int visible}) {
  final hint = '$what: $c';
  expect(c.rebuilds('TitleTile'), 0, reason: 'result rows rebuilt. $hint');
  expect(c.rebuilds('TitleCard'), 0, reason: 'cards rebuilt. $hint');
  expect(c.rebuilds('AppImage'), 0, reason: 'posters rebuilt. $hint');
  expect(c.lists, 0, reason: 'lists laid out again. $hint');
  expect(c.layouts('RenderViewport'), 0, reason: 'viewports. $hint');
  expect(c.hidden(visible), 0, reason: 'hidden tabs rebuilt. $hint');
  expect(c.perTab[visible] ?? 0, 0, reason: 'the shown tab rebuilt. $hint');
  // The shell's own Scaffold follows the insets; the navigator and the rail
  // do not (one rebuild is the system padding the keyboard covers).
  expect(c.rebuilds('Navigator'), lessThanOrEqualTo(2), reason: hint);
  expect(c.rebuilds('SideRail'), lessThanOrEqualTo(2), reason: hint);
}

void main() {
  testWidgets('Search tab: the keyboard rises and leaves', (t) async {
    final rig = _Rig(t);
    await rig.pump();
    expect(find.byType(TitleTile), findsWidgets);
    await t.tap(_field);
    await t.pumpAndSettle();
    final rows = find.byType(TitleTile).evaluate().length;
    final results = find.descendant(
      of: find.byKey(const Key('search-screen')),
      matching: find.byType(CustomScrollView),
    );
    final height = t.getSize(results).height;

    final up = await rig.animate(0, 300);
    final heightUp = t.getSize(results).height;
    final down = await rig.animate(300, 0);
    debugPrint('up:   $up');
    debugPrint('down: $down');

    expect(heightUp, height, reason: 'results keep their size');
    expect(find.byType(TitleTile), findsNWidgets(rows));
    _expectCalm('up', up, visible: 1);
    _expectCalm('down', down, visible: 1);
  });

  testWidgets('Home to Search: the keyboard rises and leaves', (t) async {
    final rig = _Rig(t);
    await rig.pump(tab: tabHome);
    await t.tap(find.byKey(const Key('home-search')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('search-screen')), findsOneWidget);

    final up = await rig.animate(0, 300);
    final down = await rig.animate(300, 0);
    debugPrint('up:   $up');
    debugPrint('down: $down');
    _expectCalm('up', up, visible: 1);
    _expectCalm('down', down, visible: 1);
  });

  testWidgets('tablet: the suggestions follow the keyboard, nothing else', (
    t,
  ) async {
    final rig = _Rig(t);
    await rig.pump(size: _tablet);
    await t.tap(_field);
    await t.pump();
    await t.enterText(_field, 'res');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    final list = find.byKey(const Key('suggestions'));
    expect(list, findsOneWidget);
    expect(find.byType(TitleCard), findsWidgets);

    final up = await rig.animate(0, 700);
    debugPrint('up:   $up');
    expect(
      t.getRect(list).bottom,
      lessThanOrEqualTo(_tablet.height - 700),
      reason: 'the list is above the keyboard',
    );
    final down = await rig.animate(700, 0);
    debugPrint('down: $down');
    expect(
      t.getRect(list).bottom,
      greaterThan(_tablet.height - 700),
      reason: 'and has its room back',
    );

    for (final c in [up, down]) {
      _expectCalm('tablet', c, visible: 1);
      expect(c.rebuilds('_List'), 0, reason: 'suggestions rebuilt. $c');
      expect(c.rebuilds('_Line'), 0, reason: 'suggestions rebuilt. $c');
    }
  });

  testWidgets('a page with a text field still rises above the keyboard', (
    t,
  ) async {
    final rig = _Rig(t);
    await rig.pump(tab: tabSettings);
    unawaited(
      rig.shell.content.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => PageScaffold(
            title: 'Key',
            body: ListView(
              children: [
                for (var i = 0; i < 40; i++) ListTile(title: Text('Row $i')),
                const TextField(key: Key('page-field')),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    const field = Key('page-field');
    await t.scrollUntilVisible(
      find.byKey(field),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.byKey(field));
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing, reason: 'covered by page');

    await rig.animate(0, 300);
    expect(
      t.getRect(find.byKey(field)).bottom,
      lessThanOrEqualTo(_phone.height - 300),
      reason: 'the field is above the keyboard',
    );
    await rig.animate(300, 0);
    expect(find.byKey(field), findsOneWidget);
  });

  testWidgets('the Settings tab of a wide window keeps room for its field', (
    t,
  ) async {
    final rig = _Rig(t);
    await rig.pump(tab: tabSettings, size: _tablet);
    const field = Key('settings-field');
    await t.scrollUntilVisible(
      find.byKey(field),
      200,
      scrollable: find.descendant(
        of: find.byType(_SettingsStandIn),
        matching: find.byType(Scrollable),
      ),
    );
    await t.tap(find.byKey(field));
    await t.pumpAndSettle();

    await rig.animate(0, 500);
    expect(
      t.getRect(find.byKey(field)).bottom,
      lessThanOrEqualTo(_tablet.height - 500),
      reason: 'the field is above the keyboard',
    );
    await rig.animate(500, 0);
  });

  testWidgets('the category sheet rises above the keyboard in one piece', (
    t,
  ) async {
    final rig = _Rig(t);
    await rig.pump(tab: tabHome);
    await t.tap(find.byKey(const Key('home-category')));
    await t.pumpAndSettle();
    final field = find.byKey(const Key('category-search'));
    expect(field, findsOneWidget);
    await t.tap(field);
    await t.pumpAndSettle();

    final up = await rig.animate(0, 400);
    debugPrint('up:   $up');
    expect(
      t.getRect(field).bottom,
      lessThanOrEqualTo(_phone.height - 400),
      reason: 'the box is above the keyboard',
    );
    final down = await rig.animate(400, 0);
    debugPrint('down: $down');
    for (final c in [up, down]) {
      // (A few rows are new when the sheet grows and shows more of the list;
      // before the fix all 14 were rebuilt on each of the frames.)
      expect(
        c.rebuilds('_CategoryRow'),
        lessThan(10),
        reason: 'rows rebuilt. $c',
      );
      expect(c.rebuilds('TextField'), 0, reason: 'the box rebuilt. $c');
      expect(c.inTabs, 0, reason: 'tabs under the sheet rebuilt. $c');
    }
  });
}
