import 'dart:convert';
import 'dart:io';

/// Which look the user wants; [system] follows the OS light/dark mode.
enum ThemeChoice { system, light, dark }

/// Ids of the removed palettes that were light themes (from the old
/// 23-palette list); an explicit saved one of these maps to [ThemeChoice.light].
const _legacyLightPalettes = {
  'latte',
  'flexoki-light',
  'lupine',
  'rose-pine',
  'white',
};

class ThemeSettings {
  const ThemeSettings({
    this.choice = ThemeChoice.system,
    this.askExternalPlayer = true,
  });
  final ThemeChoice choice;

  /// UI preference: ask which external player each time (else last used).
  final bool askExternalPlayer;

  ThemeSettings copyWith({ThemeChoice? choice, bool? askExternalPlayer}) =>
      ThemeSettings(
        choice: choice ?? this.choice,
        askExternalPlayer: askExternalPlayer ?? this.askExternalPlayer,
      );

  Map<String, Object?> toJson() => {
    'choice': choice.name,
    'askExternalPlayer': askExternalPlayer,
  };

  /// Never throws. Old files hold `palette` / `shape` / `followSystem`: follow
  /// the system when they said so or named no palette, else the saved palette
  /// maps to light (it was a light one) or dark.
  factory ThemeSettings.fromJson(Map<String, Object?> j) {
    final saved = ThemeChoice.values
        .where((c) => c.name == j['choice'])
        .firstOrNull;
    final ThemeChoice choice;
    if (saved != null) {
      choice = saved;
    } else {
      final follows = j.containsKey('followSystem')
          ? j['followSystem'] != false
          : j['followOmarchy'] == true || !j.containsKey('palette');
      choice = follows
          ? ThemeChoice.system
          : _legacyLightPalettes.contains(j['palette'])
          ? ThemeChoice.light
          : ThemeChoice.dark;
    }
    return ThemeSettings(
      choice: choice,
      askExternalPlayer: j['askExternalPlayer'] != false,
    );
  }
}

abstract interface class ThemeStore {
  Future<ThemeSettings> load();
  Future<void> save(ThemeSettings s);
}

class MemoryThemeStore implements ThemeStore {
  MemoryThemeStore([this.value = const ThemeSettings()]);
  ThemeSettings value;
  @override
  Future<ThemeSettings> load() async => value;
  @override
  Future<void> save(ThemeSettings s) async => value = s;
}

/// JSON file store; missing/corrupt file loads defaults.
class FileThemeStore implements ThemeStore {
  FileThemeStore(this.file);
  final File file;

  @override
  Future<ThemeSettings> load() async {
    try {
      return ThemeSettings.fromJson(
        (jsonDecode(await file.readAsString()) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return const ThemeSettings();
    }
  }

  @override
  Future<void> save(ThemeSettings s) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(s.toJson()));
  }
}
