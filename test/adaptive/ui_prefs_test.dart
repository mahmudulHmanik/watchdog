import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/core/ui_prefs.dart';

class _FailingStore extends MemoryUiPrefsStore {
  @override
  Future<void> save(UiPrefs p) async => throw StateError('disk full');
}

class _CountingStore extends MemoryUiPrefsStore {
  var saves = 0;
  @override
  Future<void> save(UiPrefs p) async {
    saves++;
    await super.save(p);
  }
}

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ui_prefs');
    file = File('${dir.path}/sub/ui_prefs.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('file store', () {
    test('a missing file gives the defaults', () {
      final p = FileUiPrefsStore(file).load();
      expect((p.guideCollapsed, p.theater), (false, false));
    });

    test('round trip, creating the folder', () async {
      await FileUiPrefsStore(file)
          .save(const UiPrefs(guideCollapsed: true, theater: true));
      expect(
        FileUiPrefsStore(file).load(),
        const UiPrefs(guideCollapsed: true, theater: true),
      );
    });

    for (final (name, content) in [
      ('truncated JSON', '{"theater":tr'),
      ('not a map', '[1,2]'),
      ('empty', ''),
      ('wrong types', '{"theater":"yes","guideCollapsed":1}'),
    ]) {
      test('corrupt file ($name) gives the defaults and is repaired', () async {
        file.createSync(recursive: true);
        file.writeAsStringSync(content);
        final store = FileUiPrefsStore(file);
        expect(store.load(), const UiPrefs());
        await store.save(const UiPrefs(theater: true));
        expect(store.load(), const UiPrefs(theater: true));
      });
    }

    test('binary junk gives the defaults', () {
      file.createSync(recursive: true);
      file.writeAsBytesSync([0xff, 0xfe, 0, 1, 2]);
      expect(FileUiPrefsStore(file).load(), const UiPrefs());
    });

    test('quick saves keep the last value', () async {
      final store = FileUiPrefsStore(file);
      final writes = [
        for (var i = 0; i < 20; i++) store.save(UiPrefs(theater: i.isEven)),
        store.save(const UiPrefs(guideCollapsed: true)),
      ];
      await Future.wait(writes);
      expect(store.load(), const UiPrefs(guideCollapsed: true));
    });

    test('a failed write does not block later ones', () async {
      final blocker = File('${dir.path}/blocked')..writeAsStringSync('x');
      // The parent "folder" is a file, so creating it fails.
      final store = FileUiPrefsStore(File('${blocker.path}/ui_prefs.json'));
      await expectLater(store.save(const UiPrefs()), throwsA(anything));
      blocker.deleteSync();
      await store.save(const UiPrefs(theater: true));
      expect(store.load(), const UiPrefs(theater: true));
    });
  });

  group('provider', () {
    ProviderContainer container(UiPrefsStore store) {
      final c = ProviderContainer(
        overrides: [uiPrefsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('loads the stored value at once', () {
      final c = container(
        MemoryUiPrefsStore(const UiPrefs(guideCollapsed: true)),
      );
      expect(c.read(uiPrefsProvider).guideCollapsed, isTrue);
    });

    test('setters update, persist and keep the other value', () {
      final store = MemoryUiPrefsStore();
      final c = container(store);
      c.read(uiPrefsProvider.notifier).setGuideCollapsed(true);
      c.read(uiPrefsProvider.notifier).setTheater(true);
      expect(
        c.read(uiPrefsProvider),
        const UiPrefs(guideCollapsed: true, theater: true),
      );
      c.read(uiPrefsProvider.notifier).setGuideCollapsed(false);
      expect(store.value, const UiPrefs(theater: true));
    });

    test('no write when nothing changes', () {
      final store = _CountingStore();
      final c = container(store);
      c.read(uiPrefsProvider.notifier).setTheater(false);
      expect(store.saves, 0);
    });

    test('a failing store still changes the running app', () async {
      final c = container(_FailingStore());
      c.read(uiPrefsProvider.notifier).setTheater(true);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(uiPrefsProvider).theater, isTrue);
    });
  });
}
