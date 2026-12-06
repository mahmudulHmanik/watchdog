import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/app.dart';
import 'package:watchdog/features/update/apk_installer.dart';
import 'package:watchdog/features/update/release.dart';
import 'package:watchdog/features/update/update_prefs.dart';
import 'package:watchdog/features/update/update_providers.dart';
import 'package:watchdog/features/update/ui/update_flow.dart';
import 'package:watchdog/features/update/update_service.dart';
import 'package:watchdog/platform/platform_api.dart';

import '../adaptive/harness.dart';
import '../ui/fakes.dart';

class _Service extends UpdateService {
  _Service({this.release, this.error, required this.apk});
  final ReleaseInfo? release;
  final UpdateException? error;
  final File apk;
  int downloads = 0;

  /// When set, [download] waits for it (to see the progress dialog).
  Completer<void>? gate;

  /// When set, [download] throws it.
  Object? failure;

  @override
  Future<ReleaseInfo?> check({
    required String currentVersion,
    bool prerelease = true,
  }) async {
    if (error != null) throw error!;
    return release;
  }

  @override
  Future<File> download(
    ReleaseInfo r,
    Directory dir, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    downloads++;
    onProgress?.call(50, 100);
    await gate?.future;
    if (failure != null) throw failure!;
    onProgress?.call(100, 100);
    return apk;
  }
}

class _Installer implements ApkInstaller {
  _Installer({this.supported = true, this.can = true});
  @override
  final bool supported;
  bool can;
  final installed = <String>[];
  var openedSettings = 0;
  @override
  Future<bool> canInstall() async => can;
  @override
  Future<void> openInstallSettings() async => openedSettings++;
  @override
  Future<void> install(String path) async => installed.add(path);
}

class _MemPrefs implements UpdatePrefsStore {
  UpdatePrefs v = const UpdatePrefs();
  @override
  Future<UpdatePrefs> load() async => v;
  @override
  Future<void> save(UpdatePrefs p) async => v = p;
}

const _newer = ReleaseInfo(
  tag: 'v0.2.0',
  version: '0.2.0',
  notes: 'Faster player and gestures',
  pageUrl: 'https://github.com/x/y/releases/tag/v0.2.0',
  apkUrl: 'https://dl/x.apk',
  apkSize: 20 * 1024 * 1024,
);

void main() {
  late Directory tmp;
  late FakePlatform platform;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('uf');
    platform = FakePlatform();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> openSettings(
    WidgetTester tester, {
    required _Service service,
    required _Installer installer,
  }) async {
    useTallView(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...testOverrides(FakeRepository(), platform, FakeActions()),
          updateServiceProvider.overrideWithValue(service),
          apkInstallerProvider.overrideWithValue(installer),
          updatePrefsStoreProvider.overrideWithValue(_MemPrefs()),
          updateDirProvider.overrideWithValue(() async => tmp),
        ],
        child: const WatchdogApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Settings'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-updates')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('check-updates')));
    await tester.pumpAndSettle();
  }

  File apk() => File('${tmp.path}/new.apk')..writeAsBytesSync([1, 2, 3]);

  testWidgets('up to date -> toast, no dialog', (tester) async {
    await openSettings(
      tester,
      service: _Service(apk: apk()),
      installer: _Installer(),
    );
    expect(find.textContaining("You're up to date"), findsOneWidget);
    expect(find.textContaining('Update available'), findsNothing);
  });

  testWidgets('update check removes APKs of already installed versions', (
    tester,
  ) async {
    final old = File('${tmp.path}/watchdog-0.1.0-arm64.apk')
      ..writeAsBytesSync([1]);
    final newer = File('${tmp.path}/watchdog-9.0.0-arm64.apk')
      ..writeAsBytesSync([1]);
    await openSettings(
      tester,
      service: _Service(apk: apk()),
      installer: _Installer(),
    );
    expect(old.existsSync(), isFalse);
    expect(newer.existsSync(), isTrue);
  });

  testWidgets('check error is shown', (tester) async {
    await openSettings(
      tester,
      service: _Service(
        error: const UpdateException('No internet'),
        apk: apk(),
      ),
      installer: _Installer(),
    );
    expect(find.text('No internet'), findsOneWidget);
  });

  testWidgets('newer release: notes shown; Later does nothing', (tester) async {
    final svc = _Service(release: _newer, apk: apk());
    final inst = _Installer();
    await openSettings(tester, service: svc, installer: inst);
    expect(find.text('Update available: v0.2.0'), findsOneWidget);
    expect(find.textContaining('Faster player and gestures'), findsOneWidget);
    expect(find.textContaining('20 MB'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(svc.downloads, 0);
    expect(inst.installed, isEmpty);
  });

  testWidgets('Update downloads then starts the installer', (tester) async {
    final file = apk();
    final svc = _Service(release: _newer, apk: file);
    final inst = _Installer();
    await openSettings(tester, service: svc, installer: inst);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(svc.downloads, 1);
    expect(inst.installed, [file.path]);
  });

  testWidgets('installs not allowed -> explains and opens settings', (
    tester,
  ) async {
    final svc = _Service(release: _newer, apk: apk());
    final inst = _Installer(can: false);
    await openSettings(tester, service: svc, installer: inst);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Allow installing updates'), findsOneWidget);
    expect(inst.installed, isEmpty);
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(inst.openedSettings, 1);
  });

  testWidgets('platform without self-update opens the release page', (
    tester,
  ) async {
    final svc = _Service(release: _newer, apk: apk());
    final inst = _Installer(supported: false);
    await openSettings(tester, service: svc, installer: inst);
    expect(find.textContaining('You have v'), findsOneWidget);
    expect(find.textContaining('20 MB'), findsNothing, reason: 'no APK here');
    await tester.tap(find.text('Open release page'));
    await tester.pumpAndSettle();
    expect(svc.downloads, 0);
    expect(platform.openedUrls.single.toString(), _newer.pageUrl);
  });

  group('dialogs', () {
    /// A bare page with a check button: no app shell.
    Future<void> check(
      WidgetTester tester, {
      required _Service service,
      required _Installer installer,
      AppPalette palette = claudeDark,
    }) async {
      await tester.pumpWidget(
        host(
          Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => checkForUpdate(context, ref, manual: true),
                  child: const Text('check'),
                ),
              ),
            ),
          ),
          palette: palette,
          overrides: [
            platformApiProvider.overrideWithValue(platform),
            updateServiceProvider.overrideWithValue(service),
            apkInstallerProvider.overrideWithValue(installer),
            updatePrefsStoreProvider.overrideWithValue(_MemPrefs()),
            updateDirProvider.overrideWithValue(() async => tmp),
          ],
        ),
      );
      await tester.tap(find.text('check'));
      await tester.pumpAndSettle();
    }

    double width(WidgetTester tester) => tester
        .getSize(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(Material),
              )
              .first,
        )
        .width;

    final long = ReleaseInfo(
      tag: 'v9.0.0',
      version: '9.0.0',
      notes: List.filled(
        40,
        'A long line of release notes, repeated.',
      ).join('\n'),
      pageUrl: _newer.pageUrl,
      apkUrl: _newer.apkUrl,
      apkSize: _newer.apkSize,
    );

    testWidgets('capped on a wide window', (tester) async {
      useView(tester, const Size(1920, 1080));
      await check(
        tester,
        service: _Service(release: long, apk: apk()),
        installer: _Installer(supported: false),
      );
      expect(width(tester), 560);
      expect(find.textContaining('20 MB'), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: pointer);

    testWidgets('no APK attached: no size, only the page', (tester) async {
      await check(
        tester,
        service: _Service(
          release: ReleaseInfo(
            tag: 'v9.0.0',
            version: '9.0.0',
            notes: '',
            pageUrl: _newer.pageUrl,
            apkSize: _newer.apkSize,
          ),
          apk: apk(),
        ),
        installer: _Installer(),
      );
      expect(find.textContaining('20 MB'), findsNothing);
      expect(find.text('Open release page'), findsOneWidget);
    });

    testWidgets('back leaves the download dialog, and only it is closed', (
      tester,
    ) async {
      final svc = _Service(release: _newer, apk: apk())..gate = Completer();
      final installer = _Installer();
      await check(tester, service: svc, installer: installer);
      await tester.tap(find.text('Update'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Downloading v0.2.0'), findsOneWidget);

      svc.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('check'), findsOneWidget);
      expect(installer.installed, hasLength(1));
    });

    for (final (name, failure) in <(String, Object)>[
      ('a TLS failure', const HandshakeException('bad certificate')),
      ('a full disk', const FileSystemException('No space left on device')),
    ]) {
      testWidgets('$name closes the download dialog and is reported', (
        tester,
      ) async {
        final svc = _Service(release: _newer, apk: apk())..failure = failure;
        final installer = _Installer();
        await check(tester, service: svc, installer: installer);
        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(Dialog), findsNothing);
        expect(find.text('Download failed'), findsOneWidget);
        expect(installer.installed, isEmpty);
        // The page is usable again.
        await tester.tap(find.text('check'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Update available'), findsOneWidget);
      });
    }

    testWidgets('progress and permission dialogs are capped too', (
      tester,
    ) async {
      useView(tester, const Size(1280, 800));
      final svc = _Service(release: _newer, apk: apk())..gate = Completer();
      await check(tester, service: svc, installer: _Installer(can: false));
      expect(width(tester), 560);
      await tester.tap(find.text('Update'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Downloading v0.2.0'), findsOneWidget);
      expect(width(tester), lessThanOrEqualTo(560));
      svc.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Allow installing updates'), findsOneWidget);
      expect(width(tester), lessThanOrEqualTo(560));
    });

    for (final palette in allPalettes) {
      for (final scale in textScales) {
        Future<void> fits(WidgetTester tester, Size size) async {
          useView(tester, size, textScale: scale);
          final svc = _Service(release: long, apk: apk())..gate = Completer();
          await check(
            tester,
            service: svc,
            installer: _Installer(can: false),
            palette: palette,
          );
          expect(tester.takeException(), isNull);
          expect(width(tester), lessThanOrEqualTo(size.width));
          await tester.tap(find.text('Update'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
          svc.gate!.complete();
          await tester.pumpAndSettle();
          expect(find.text('Allow installing updates'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsNothing);
        }

        for (final size in const [Size(360, 640), Size(915, 412)]) {
          testWidgets(
            'touch fits ${size.width}x${size.height} ${palette.id} x$scale',
            (tester) => fits(tester, size),
          );
        }
        for (final size in const [Size(360, 480), Size(800, 400)]) {
          testWidgets(
            'pointer fits ${size.width}x${size.height} ${palette.id} x$scale',
            (tester) => fits(tester, size),
            variant: pointer,
          );
        }
      }
    }
  });
}
