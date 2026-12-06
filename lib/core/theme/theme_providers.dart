import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'palettes.dart';
import 'theme_store.dart';

/// Where theme choices are persisted; main overrides with a file store.
final themeStoreProvider = Provider<ThemeStore>((ref) => MemoryThemeStore());

/// Settings loaded before runApp (no flash of the default theme).
final initialThemeProvider = Provider<ThemeSettings>(
  (ref) => const ThemeSettings(),
);

class ThemeSettingsNotifier extends Notifier<ThemeSettings> {
  @override
  ThemeSettings build() => ref.watch(initialThemeProvider);

  void _update(ThemeSettings s) {
    state = s;
    ref.read(themeStoreProvider).save(s).catchError((_) {});
  }

  void setChoice(ThemeChoice c) => _update(state.copyWith(choice: c));
  void setAskExternal(bool v) => _update(state.copyWith(askExternalPlayer: v));
}

final themeSettingsProvider =
    NotifierProvider<ThemeSettingsNotifier, ThemeSettings>(
      ThemeSettingsNotifier.new,
    );

/// System light/dark, live (updates on OS mode change, no restart).
class PlatformBrightnessNotifier extends Notifier<Brightness>
    with WidgetsBindingObserver {
  @override
  Brightness build() {
    final b = WidgetsBinding.instance;
    b.addObserver(this);
    ref.onDispose(() => b.removeObserver(this));
    return b.platformDispatcher.platformBrightness;
  }

  @override
  void didChangePlatformBrightness() =>
      state = WidgetsBinding.instance.platformDispatcher.platformBrightness;
}

final platformBrightnessProvider =
    NotifierProvider<PlatformBrightnessNotifier, Brightness>(
      PlatformBrightnessNotifier.new,
    );

/// Active palette: the chosen one, or the OS mode (live) for System.
final paletteProvider = Provider<AppPalette>((ref) {
  final choice = ref.watch(themeSettingsProvider.select((s) => s.choice));
  return switch (choice) {
    ThemeChoice.light => claudeLight,
    ThemeChoice.dark => claudeDark,
    ThemeChoice.system =>
      ref.watch(platformBrightnessProvider) == Brightness.dark
          ? claudeDark
          : claudeLight,
  };
});
