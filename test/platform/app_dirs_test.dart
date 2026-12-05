// The app deletes files in its cache folder without asking, so that folder must
// belong to the app alone. On Linux getTemporaryDirectory() is the shared
// $TMPDIR or /tmp.
//
// path_provider is faked: "system temp", "app cache" and the rest are separate
// folders inside one throwaway directory.

// path_provider's own platform interface; only needed to install the fake.
// ignore_for_file: depend_on_referenced_packages

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:watchdog/features/browse/image_store.dart';
import 'package:watchdog/features/player/domain/start_gate.dart';
import 'package:watchdog/features/update/update_providers.dart';
import 'package:watchdog/platform/app_dirs.dart';
import 'package:watchdog/platform/platform_api.dart';
import 'package:watchdog/platform/platform_impl.dart';
import 'package:watchdog/platform/storage.dart';

class _FakePaths extends PathProviderPlatform {
  _FakePaths(this.root);
  final String root;

  String get systemTemp => '$root/systmp';
  String get appCache => '$root/appcache';

  @override
  Future<String?> getTemporaryPath() async => systemTemp;
  @override
  Future<String?> getApplicationCachePath() async => appCache;
  @override
  Future<String?> getApplicationSupportPath() async => '$root/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$root/documents';
  @override
  Future<String?> getDownloadsPath() async => '$root/downloads';
}

void _write(String path, int bytes) {
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(bytes, 1));
}

/// One file in every sub-folder the app clears or measures.
Map<String, int> _cacheLayout(String base) => {
  '$base/$kImageCacheDirName/poster': 100,
  '$base/file_picker/1/subs.srt': 7,
  '$base/player/tmp.bin': 5,
  '$base/m3u/watchdog_playlist.m3u': 3,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late _FakePaths paths;
  late PathProviderPlatform realPaths;

  setUp(() {
    root = Directory.systemTemp.createTempSync('appdirs');
    paths = _FakePaths(root.path);
    realPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = paths;
    Directory(paths.systemTemp).createSync();
    Directory(paths.appCache).createSync();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    PathProviderPlatform.instance = realPaths;
    root.deleteSync(recursive: true);
  });

  group('Linux', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);

    test('the cache folder is the app cache, never the system temp', () async {
      final dir = (await appCacheDir()).path;
      expect(dir, paths.appCache);
      expect(dir, isNot(paths.systemTemp));
    });

    test('a file under the system temp folder is not app-owned', () async {
      // The rule PlayerSession uses before deleting a picked subtitle.
      final cache = (await appCacheDir()).path;
      expect(isInsideDir('${paths.systemTemp}/mine.srt', cache), isFalse);
      expect(
        isInsideDir('${paths.systemTemp}/file_picker/mine.srt', cache),
        isFalse,
      );
      expect(isInsideDir('$cache/file_picker/1/subs.srt', cache), isTrue);
    });

    test('only the picker copies count as app-owned subtitles', () async {
      // Linux hands back the user's own path, also from inside our cache.
      final owned = pickerCopiesDir((await appCacheDir()).path);
      expect(isInsideDir('$owned/1/subs.srt', owned), isTrue);
      expect(isInsideDir('${paths.appCache}/mine.srt', owned), isFalse);
      expect(isInsideDir('${paths.systemTemp}/mine.srt', owned), isFalse);
    });

    test('closing the player leaves the system temp folder alone', () async {
      _cacheLayout(paths.systemTemp).forEach(_write);
      _cacheLayout(paths.appCache).forEach(_write);
      clearPlayerTemp((await appCacheDir()).path);
      for (final f in _cacheLayout(paths.systemTemp).keys) {
        expect(File(f).existsSync(), isTrue, reason: f);
      }
      expect(
        File('${paths.appCache}/file_picker/1/subs.srt').existsSync(),
        isFalse,
      );
    });

    test('posters and updates live in the app cache', () async {
      expect(
        (await defaultImageCacheDir())!.path,
        '${paths.appCache}/$kImageCacheDirName',
      );
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(
        (await c.read(updateDirProvider)()).path,
        '${paths.appCache}/updates',
      );
    });

    test('storage sizes and clearing only cover the app cache', () async {
      _cacheLayout(paths.systemTemp).forEach(_write);
      _write('${paths.appCache}/$kImageCacheDirName/poster', 11);
      _write('${paths.appCache}/file_picker/1/subs.srt', 2);
      final api = PlatformApiImpl();

      final u = await api.storageUsage();
      expect(u.imageCacheBytes, 11);
      expect(u.playerCacheBytes, 2);

      await api.clearImageCache();
      await api.clearPlayerCache();
      for (final f in _cacheLayout(paths.systemTemp).keys) {
        expect(File(f).existsSync(), isTrue, reason: f);
      }
      final after = await api.storageUsage();
      expect(after.imageCacheBytes, 0);
      expect(after.playerCacheBytes, 0);
    });
  });

  group('Android keeps the temporary directory (app-private cacheDir)', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    test('cache, poster and update folders are unchanged', () async {
      expect((await appCacheDir()).path, paths.systemTemp);
      expect(
        (await defaultImageCacheDir())!.path,
        '${paths.systemTemp}/$kImageCacheDirName',
      );
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(
        (await c.read(updateDirProvider)()).path,
        '${paths.systemTemp}/updates',
      );
    });

    test('storage sizes and clearing use the same folder', () async {
      _cacheLayout(paths.systemTemp).forEach(_write);
      final api = PlatformApiImpl();
      final u = await api.storageUsage();
      expect(u.imageCacheBytes, 100);
      expect(u.playerCacheBytes, 15);
      await api.clearImageCache();
      await api.clearPlayerCache();
      for (final f in _cacheLayout(paths.systemTemp).keys) {
        expect(File(f).existsSync(), isFalse, reason: f);
      }
    });
  });

  // PlayerScreen needs libmpv, so its folder choice is guarded at source level.
  test('nothing else in lib asks for the temporary directory', () {
    final users = {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('getTemporaryDirectory'))
          f.path,
    };
    expect(users, {
      'lib/platform/app_dirs.dart',
      // Android-only class (m3u playlist), where it is the app cache dir.
      'lib/platform/external_player_android.dart',
    });
  });
}
