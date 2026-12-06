import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/theme/theme_providers.dart';
import 'package:watchdog/core/theme/theme_store.dart';

void main() {
  group('theme persistence', () {
    test('file store round trip and corrupt file', () async {
      final dir = Directory.systemTemp.createTempSync('theme');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/theme.json');
      final store = FileThemeStore(f);
      // No file: System, ask which external player.
      final fresh = await store.load();
      expect(fresh.choice, ThemeChoice.system);
      expect(fresh.askExternalPlayer, isTrue);
      await store.save(
        const ThemeSettings(
          choice: ThemeChoice.light,
          askExternalPlayer: false,
        ),
      );
      final s = await FileThemeStore(f).load();
      expect(s.choice, ThemeChoice.light);
      expect(s.askExternalPlayer, isFalse);
      f.writeAsStringSync('{nope');
      final d = await store.load();
      expect(d.choice, ThemeChoice.system);
      expect(d.askExternalPlayer, isTrue);
    });

    test('the written file holds only the new keys', () async {
      final dir = Directory.systemTemp.createTempSync('theme');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/theme.json');
      await FileThemeStore(f)
          .save(const ThemeSettings(choice: ThemeChoice.dark));
      expect(const ThemeSettings(choice: ThemeChoice.dark).toJson().keys, {
        'choice',
        'askExternalPlayer',
      });
      expect(f.readAsStringSync(), contains('"choice":"dark"'));
    });

    test('notifier saves; restart restores', () async {
      final store = MemoryThemeStore();
      final c1 = ProviderContainer(
        overrides: [themeStoreProvider.overrideWithValue(store)],
      );
      c1.read(themeSettingsProvider.notifier)
        ..setChoice(ThemeChoice.dark)
        ..setAskExternal(false);
      await Future<void>.delayed(Duration.zero);
      final c2 = ProviderContainer(
        overrides: [initialThemeProvider.overrideWithValue(await store.load())],
      );
      expect(c2.read(paletteProvider).id, 'dark');
      expect(c2.read(themeSettingsProvider).askExternalPlayer, isFalse);
    });
  });

  group('legacy theme.json (palette / shape / followSystem)', () {
    ThemeChoice choiceOf(Map<String, Object?> m) =>
        ThemeSettings.fromJson(m).choice;

    test('following the system, or no palette named: System', () {
      expect(choiceOf(const {}), ThemeChoice.system);
      expect(
        choiceOf({'palette': 'tokyo', 'followOmarchy': true}),
        ThemeChoice.system,
      );
      expect(
        choiceOf({'palette': 'x', 'followSystem': true}),
        ThemeChoice.system,
      );
      expect(
        choiceOf({'shape': 'box', 'followSystem': true}),
        ThemeChoice.system,
      );
      expect(choiceOf({'shape': 'rounded'}), ThemeChoice.system);
    });

    test('an explicit light palette: Light', () {
      for (final id in const [
        'latte',
        'flexoki-light',
        'lupine',
        'rose-pine',
        'white',
      ]) {
        expect(
          choiceOf({'palette': id, 'followSystem': false, 'shape': 'box'}),
          ThemeChoice.light,
          reason: id,
        );
        // Written before followSystem existed: a stored palette is explicit.
        expect(choiceOf({'palette': id}), ThemeChoice.light, reason: id);
      }
    });

    test('an explicit dark or unknown palette: Dark', () {
      for (final id in const [
        'everforest',
        'tokyo',
        'nord',
        'gruvbox',
        'vantablack',
        'not-a-palette',
      ]) {
        expect(
          choiceOf({'palette': id, 'followSystem': false}),
          ThemeChoice.dark,
          reason: id,
        );
      }
      expect(
        choiceOf({'palette': 'tokyo', 'followOmarchy': false}),
        ThemeChoice.dark,
      );
    });

    test('the new key wins; the ask-player flag survives; nothing throws', () {
      expect(
        choiceOf({
          'choice': 'light',
          'palette': 'tokyo',
          'followSystem': false,
        }),
        ThemeChoice.light,
      );
      expect(
        ThemeSettings.fromJson({
          'palette': 'tokyo',
          'followSystem': false,
          'askExternalPlayer': false,
        }).askExternalPlayer,
        isFalse,
      );
      // Garbage of the wrong type falls back, never throws.
      expect(
        choiceOf({'choice': 7, 'palette': 3, 'followSystem': 'yes'}),
        ThemeChoice.system,
      );
      expect(
        choiceOf({'choice': 'sepia', 'palette': null, 'followSystem': false}),
        ThemeChoice.dark,
      );
    });

    test('a legacy file on disk loads', () async {
      final dir = Directory.systemTemp.createTempSync('theme');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/theme.json')
        ..writeAsStringSync(
          '{"palette":"latte","shape":"rounded","followSystem":false,'
          '"askExternalPlayer":false}',
        );
      final s = await FileThemeStore(f).load();
      expect(s.choice, ThemeChoice.light);
      expect(s.askExternalPlayer, isFalse);
    });
  });

  group('paletteProvider', () {
    ProviderContainer scope(ThemeChoice c) => ProviderContainer(
      overrides: [
        initialThemeProvider.overrideWithValue(ThemeSettings(choice: c)),
      ],
    );

    testWidgets('light and dark are fixed, system follows the platform', (
      t,
    ) async {
      addTearDown(t.platformDispatcher.clearAllTestValues);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      final light = scope(ThemeChoice.light);
      final dark = scope(ThemeChoice.dark);
      final system = scope(ThemeChoice.system);
      addTearDown(light.dispose);
      addTearDown(dark.dispose);
      addTearDown(system.dispose);
      expect(light.read(paletteProvider), same(claudeLight));
      expect(dark.read(paletteProvider), same(claudeDark));
      expect(system.read(paletteProvider), same(claudeDark));
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await t.pump();
      expect(system.read(paletteProvider), same(claudeLight));
      expect(dark.read(paletteProvider), same(claudeDark));
    });
  });
}
