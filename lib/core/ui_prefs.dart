/// Small layout choices that survive restarts (`ui_prefs.json`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

class UiPrefs {
  const UiPrefs({this.guideCollapsed = false, this.theater = false});

  /// Wide layout: the side guide is collapsed.
  final bool guideCollapsed;

  /// Watch page: theater layout.
  final bool theater;

  UiPrefs copyWith({bool? guideCollapsed, bool? theater}) => UiPrefs(
    guideCollapsed: guideCollapsed ?? this.guideCollapsed,
    theater: theater ?? this.theater,
  );

  Map<String, Object?> toJson() => {
    'guideCollapsed': guideCollapsed,
    'theater': theater,
  };

  /// Unknown or missing values fall back to false.
  factory UiPrefs.fromJson(Map<String, Object?> j) => UiPrefs(
    guideCollapsed: j['guideCollapsed'] == true,
    theater: j['theater'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is UiPrefs &&
      other.guideCollapsed == guideCollapsed &&
      other.theater == theater;
  @override
  int get hashCode => Object.hash(guideCollapsed, theater);
}

abstract interface class UiPrefsStore {
  /// Synchronous, so the first frame is already right. Never throws.
  UiPrefs load();
  Future<void> save(UiPrefs p);
}

class MemoryUiPrefsStore implements UiPrefsStore {
  MemoryUiPrefsStore([this.value = const UiPrefs()]);
  UiPrefs value;
  @override
  UiPrefs load() => value;
  @override
  Future<void> save(UiPrefs p) async => value = p;
}

/// JSON file store; a missing or corrupt file loads the defaults.
class FileUiPrefsStore implements UiPrefsStore {
  FileUiPrefsStore(this.file);
  final File file;
  Future<void> _last = Future.value();

  @override
  UiPrefs load() {
    try {
      return UiPrefs.fromJson(
        (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return const UiPrefs();
    }
  }

  /// Writes run one at a time, so quick toggles cannot interleave.
  @override
  Future<void> save(UiPrefs p) =>
      _last = _last.catchError((_) {}).then((_) async {
        await file.parent.create(recursive: true);
        await file.writeAsString(jsonEncode(p.toJson()));
      });
}

/// Where [UiPrefs] persist; main overrides with a file store.
final uiPrefsStoreProvider = Provider<UiPrefsStore>(
  (ref) => MemoryUiPrefsStore(),
);

class UiPrefsNotifier extends Notifier<UiPrefs> {
  @override
  UiPrefs build() => ref.watch(uiPrefsStoreProvider).load();

  void setGuideCollapsed(bool v) => _set(state.copyWith(guideCollapsed: v));
  void setTheater(bool v) => _set(state.copyWith(theater: v));

  void _set(UiPrefs p) {
    if (p == state) return;
    state = p;
    ref.read(uiPrefsStoreProvider).save(p).catchError((_) {});
  }
}

final uiPrefsProvider = NotifierProvider<UiPrefsNotifier, UiPrefs>(
  UiPrefsNotifier.new,
);
