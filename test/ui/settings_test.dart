import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/app.dart';
import 'package:watchdog/core/app_info.dart';
import 'package:watchdog/core/theme/theme_providers.dart';
import 'package:watchdog/core/theme/theme_store.dart';
import 'package:watchdog/core/theme/palettes.dart';

import 'fakes.dart';
import 'settings_helpers.dart';

Future<ProviderContainer> boot(
  WidgetTester t, {
  ThemeSettings settings = const ThemeSettings(),
  FakePlatform? platform,
}) async {
  t.view.physicalSize = const Size(400, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        ...testOverrides(FakeRepository(), platform ?? FakePlatform()),
        initialThemeProvider.overrideWithValue(settings),
      ],
      child: const WatchdogApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Settings'),
    ),
  );
  await t.pumpAndSettle();
  return ProviderScope.containerOf(t.element(find.byType(WatchdogApp)));
}

void main() {
  for (final p in allPalettes) {
    testWidgets('first label fully below app bar (${p.id})', (t) async {
      await boot(t, settings: themeFor(p));
      await openGroup(t, 'appearance');
      final bar = t.getRect(find.byType(AppBar));
      final label = t.getRect(find.text('THEME').first);
      expect(label.top, greaterThanOrEqualTo(bar.bottom));
      expect(
        label.bottom,
        lessThanOrEqualTo(t.getRect(find.byType(ListView).first).bottom),
      );
    });
  }

  testWidgets('system by default: dark -> Dark, live switch to Light', (
    t,
  ) async {
    final c = await boot(t);
    expect(c.read(themeSettingsProvider).choice, ThemeChoice.system);
    expect(find.text('System (dark)'), findsOneWidget);
    await openGroup(t, 'appearance');
    expect(c.read(paletteProvider).id, 'dark');
    expect(find.text('Matches your device (now dark).'), findsOneWidget);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await t.pumpAndSettle();
    expect(c.read(paletteProvider).id, 'light');
    expect(find.text('Matches your device (now light).'), findsOneWidget);
    expect(
      Theme.of(t.element(find.byType(Scaffold).first)).scaffoldBackgroundColor,
      claudeLight.bg,
    );
  });

  testWidgets('an explicit pick pins the theme; System follows again', (
    t,
  ) async {
    final c = await boot(t);
    await openGroup(t, 'appearance');
    await t.tap(find.byKey(const Key('theme-light')));
    await t.pumpAndSettle();
    expect(c.read(themeSettingsProvider).choice, ThemeChoice.light);
    expect(c.read(paletteProvider).id, 'light');
    expect(find.text('Always light.'), findsOneWidget);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.pumpAndSettle();
    expect(c.read(paletteProvider).id, 'light');
    await t.tap(find.byKey(const Key('theme-dark')));
    await t.pumpAndSettle();
    expect(c.read(paletteProvider).id, 'dark');
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await t.pumpAndSettle();
    expect(c.read(paletteProvider).id, 'dark');
    await t.tap(find.byKey(const Key('theme-system')));
    await t.pumpAndSettle();
    expect(c.read(themeSettingsProvider).choice, ThemeChoice.system);
    expect(c.read(paletteProvider).id, 'light');
  });

  testWidgets('repository row opens URL; failure copies link', (t) async {
    final p = FakePlatform();
    await boot(t, platform: p);
    await openGroup(t, 'about');
    expect(find.text(repoLabel), findsOneWidget);
    await t.tap(find.byKey(const Key('repository')));
    await t.pumpAndSettle();
    expect(p.openedUrls.single.toString(), repoUrl);
    p.openUrlError = StateError('no browser');
    await t.tap(find.byKey(const Key('repository')));
    await t.pumpAndSettle();
    expect(p.copied, [repoUrl]);
    expect(find.textContaining('Link copied'), findsOneWidget);
  });

  testWidgets('updates page shows version and last check', (t) async {
    await boot(t);
    await openGroup(t, 'updates');
    expect(find.text('Version'), findsOneWidget);
    expect(find.text(appVersion), findsOneWidget);
    expect(find.text('Last checked'), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
    expect(find.text('Check on launch'), findsOneWidget);
  });
}
