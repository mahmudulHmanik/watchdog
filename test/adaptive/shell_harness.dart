/// The shell with stand-in tabs, search box and index: nothing here imports a
/// real screen.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/ui_prefs.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';
import 'package:watchdog/features/search/search_query.dart';
import 'package:watchdog/features/shell/shell_frame.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/platform/platform_api.dart';

import '../ui/fakes.dart';
import 'harness.dart';

/// How often each fake tab was mounted: anything above one is a remount.
final mounts = <int, int>{};

/// Stands in for a search box: takes the focus when one is asked for.
class FakeSearch extends ConsumerStatefulWidget {
  const FakeSearch({super.key});

  @override
  ConsumerState<FakeSearch> createState() => _FakeSearchState();
}

class _FakeSearchState extends ConsumerState<FakeSearch> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(searchFocusProvider, (_, _) => _focus.requestFocus());
    return TextField(
      focusNode: _focus,
      decoration: const InputDecoration(isDense: true, hintText: 'Search'),
    );
  }
}

class FakeTab extends StatefulWidget {
  const FakeTab(this.index, {super.key});
  final int index;

  @override
  State<FakeTab> createState() => _FakeTabState();
}

class _FakeTabState extends State<FakeTab> {
  @override
  void initState() {
    super.initState();
    mounts[widget.index] = (mounts[widget.index] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.index;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TextField(key: Key('field-$i')),
            // Like the real Search tab: its own box only without a top bar.
            if (i == tabSearch && chromeOf(context) == Chrome.compact)
              const FakeSearch(key: Key('tab-search')),
            Expanded(
              child: ListView.builder(
                key: Key('list-$i'),
                itemCount: 100,
                itemExtent: 40,
                itemBuilder: (context, n) => InkWell(
                  onTap: n == 0
                      ? () => Navigator.of(context).push(page('from tab $i'))
                      : null,
                  child: Text('tab $i row $n'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pushed page that, like the title page will, turns back into "leave
/// fullscreen".
class FakePage extends ConsumerWidget {
  const FakePage(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final full = ref.watch(shellFullscreenProvider);
    return PopScope(
      canPop: !full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(shellFullscreenProvider.notifier).set(false);
      },
      child: Scaffold(
        body: Column(
          children: [
            Text('page $name'),
            TextField(key: Key('page-field-$name')),
          ],
        ),
      ),
    );
  }
}

Route<void> page(String name, {String? route}) => MaterialPageRoute<void>(
  settings: RouteSettings(name: route),
  builder: (_) => FakePage(name),
);

class FakeIndex implements IndexService {
  FakeIndex(this._s);
  final _c = StreamController<IndexState>.broadcast();
  IndexState _s;
  var reindexed = 0;

  void emit(IndexState s) {
    _s = s;
    _c.add(s);
  }

  @override
  IndexState get state => _s;
  @override
  Stream<IndexState> get states => _c.stream;
  @override
  bool get isRunning => _s.running;
  @override
  Future<IndexResult> reindex({
    bool full = false,
    Object? config,
    Object? cancel,
  }) async {
    reindexed++;
    return const IndexResult(
      outcome: IndexOutcome.success,
      elapsed: Duration.zero,
    );
  }

  @override
  void cancel() {}
  @override
  void dispose() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const idle = IndexState(hasUsableData: true);

/// A run with a known total, so nothing animates for ever.
const indexing = IndexState(
  phase: IndexPhase.crawling,
  hasUsableData: true,
  titlesWritten: 18400,
  estimatedTotal: 39000,
);

const categories = [
  Category(
    id: 1,
    sourceId: 1,
    name: 'English Movies',
    url: 'http://h/en/',
    titleCount: 14832,
  ),
  Category(
    id: 2,
    sourceId: 1,
    name: 'Anime',
    url: 'http://h/anime/',
    titleCount: 900,
  ),
  Category(
    id: 3,
    sourceId: 1,
    name: 'Foreign Language Movies and a very long tail',
    url: 'http://h/foreign/',
    titleCount: 123456,
  ),
];

class Rig {
  Rig(this.t, this.index, this.prefs, this.platform);
  final WidgetTester t;
  final FakeIndex index;
  final MemoryUiPrefsStore prefs;
  final FakePlatform platform;

  /// Calls of the shell's "leave fullscreen" hook.
  var exits = 0;

  /// Times the framework asked the system to leave the app.
  var appExits = 0;

  ProviderContainer get container => ProviderScope.containerOf(
    t.element(find.byType(ShellFrame, skipOffstage: false)),
  );
  ShellNav get nav => container.read(shellNavProvider);
  NavigatorState get content => nav.content.currentState!;
  int get tab => container.read(navIndexProvider);
  bool get fullscreen => container.read(shellFullscreenProvider);

  Future<void> setFullscreen(bool on) async {
    container.read(shellFullscreenProvider.notifier).set(on);
    await t.pumpAndSettle();
  }

  Future<void> push(Route<void> route) async {
    unawaited(content.push(route));
    await t.pumpAndSettle();
  }

  Future<void> goTab(int tab) async {
    nav.goTab(tab);
    await t.pumpAndSettle();
  }

  Future<void> systemBack() async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  Future<void> resize(Size size, {double textScale = 1}) async {
    useView(t, size, textScale: textScale);
    await t.pumpAndSettle();
  }
}

Future<Rig> pumpShell(
  WidgetTester t, {
  Size size = const Size(400, 800),
  ShapeMode shape = ShapeMode.box,
  AppPalette palette = everforest,
  double textScale = 1,
  IndexState state = idle,
  bool collapsed = false,
  bool theater = false,
  List<DownloadProgress> downloads = const [],
}) async {
  mounts.clear();
  useView(t, size, textScale: textScale);
  final index = FakeIndex(state);
  final prefs = MemoryUiPrefsStore(
    UiPrefs(guideCollapsed: collapsed, theater: theater),
  );
  final platform = FakePlatform()..downloadList = downloads;
  final rig = Rig(t, index, prefs, platform);
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') rig.appExits++;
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
        tabs: [FakeTab(0), FakeTab(1), FakeTab(2), FakeTab(3)],
        topSearch: FakeSearch(key: Key('top-search')),
      ),
      shape: shape,
      palette: palette,
      overrides: [
        ...testOverrides(FakeRepository(cats: categories), platform),
        indexServiceProvider.overrideWithValue(index),
        uiPrefsStoreProvider.overrideWithValue(prefs),
        shellExitFullscreenProvider.overrideWithValue(() async => rig.exits++),
      ],
    ),
  );
  await t.pumpAndSettle();
  if (state.running) {
    // Past the chip's debounce: the stored state arrives after the first frame.
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
  }
  return rig;
}

final topBar = find.byKey(const Key('shell-top'));
final rail = find.byKey(const Key('shell-rail'));
final guide = find.byKey(const Key('shell-guide'));
final bottomBar = find.byType(NavigationBar);
final drawer = find.byType(Drawer);
final menuButton = find.byKey(const Key('shell-menu'));
final backButton = find.byKey(const Key('shell-back'));
final help = find.byKey(const Key('shortcut-help'));

Finder inside(Finder area, String text) =>
    find.descendant(of: area, matching: find.text(text));

/// The field under [key] has the keyboard.
bool focused(WidgetTester t, String key) => t
    .state<EditableTextState>(
      find.descendant(
        of: find.byKey(Key(key)),
        matching: find.byType(EditableText),
      ),
    )
    .widget
    .focusNode
    .hasFocus;

/// [key] with Ctrl, Alt or Shift held.
Future<void> chord(
  WidgetTester t,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key, {
  String? character,
}) async {
  await t.sendKeyDownEvent(modifier);
  await t.sendKeyEvent(key, character: character);
  await t.sendKeyUpEvent(modifier);
  await t.pumpAndSettle();
}

Future<void> ctrl(WidgetTester t, LogicalKeyboardKey key) =>
    chord(t, LogicalKeyboardKey.controlLeft, key);

Future<void> altLeft(WidgetTester t) =>
    chord(t, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.arrowLeft);

Future<void> press(
  WidgetTester t,
  LogicalKeyboardKey key, {
  String? character,
}) async {
  await t.sendKeyEvent(key, character: character);
  await t.pumpAndSettle();
}

Future<void> mouseBack(WidgetTester t) async {
  const at = Offset(300, 300);
  final g = await t.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kBackMouseButton,
  );
  await g.addPointer(location: at);
  await g.down(at);
  await g.up();
  await g.removePointer();
  await t.pumpAndSettle();
}
