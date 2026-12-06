/// The real title page with the real `InlinePlayer` over a fake session, inside
/// the real shell: what the tests of the player's lifetime need. (The other
/// watch tests use a fake `InlinePlayer`, which has no boot or teardown.)
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/system_ui.dart';
import 'package:watchdog/features/player/ui/player_seams.dart';
import 'package:watchdog/features/shell/shell_frame.dart';
import 'package:watchdog/features/shell/shell_nav.dart';
import 'package:watchdog/features/title/ui/title_host.dart';
import 'package:watchdog/features/title/ui/title_screen.dart';

import '../player/player_fakes.dart';
import '../player/session_fakes.dart';
import '../ui/fakes.dart';
import 'harness.dart';
import 'shell_harness.dart';
import 'watch_harness.dart';

class RealRig {
  RealRig(this.t, this.sessions, this.ui, this.nav);
  final WidgetTester t;
  final FakeSessions sessions;
  final FakePlayerSystemUi ui;
  final ShellNav nav;

  /// What the sessions and the video surface did, in order.
  List<String> get log => sessions.log;
  NavigatorState get navigator => nav.content.currentState!;
  BuildContext get context => nav.content.currentContext!;
}

/// Opens title 1 on the shell's content navigator. [setup] runs before any
/// session exists (to gate a flush or a dispose).
Future<RealRig> pumpRealPlayer(
  WidgetTester t, {
  Size size = const Size(400, 800),
  void Function(FakeSessions)? setup,
}) async {
  mounts.clear();
  useView(t, size);
  final sessions = FakeSessions();
  setup?.call(sessions);
  final ui = FakePlayerSystemUi();
  final repo = FakeRepository(
    titles: libraryRepo().titles,
    files: libraryFiles(),
    seasonList: showSeasons(),
  );
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  final List<Override> overrides = [
    ...testOverrides(
      repo,
      FakePlatform(),
      null,
      false,
      MemoryPlayerSettingsStore(),
    ),
    playerCacheDirProvider.overrideWithValue(() async => null),
    playerSessionFactoryProvider.overrideWithValue(sessions.factory),
    videoSurfaceBuilderProvider.overrideWithValue(sessions.surface),
    playerSystemUiProvider.overrideWithValue(ui),
    indexServiceProvider.overrideWithValue(FakeIndex(idle)),
  ];
  await t.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildTheme(claudeDark),
        home: const ShellFrame(
          tabs: [FakeTab(0), FakeTab(1), FakeTab(2), FakeTab(3)],
          topSearch: FakeSearch(key: Key('top-search')),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  final container = ProviderScope.containerOf(
    t.element(find.byType(ShellFrame)),
  );
  final nav = container.read(shellNavProvider);
  unawaited(
    nav.content.currentState!.push(titleRoute(TitleScreen(titleId: 1))),
  );
  await t.pumpAndSettle();
  return RealRig(t, sessions, ui, nav);
}
