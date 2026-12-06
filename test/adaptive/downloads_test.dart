import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/downloads/ui/downloads_screen.dart';
import 'package:watchdog/platform/platform_api.dart';
import 'package:watchdog/platform/reveal.dart';

import '../ui/fakes.dart';
import 'harness.dart';

const _awkward =
    'Dune, Part "Two" (2024) #1 100% ডিউন.2160p.WEB-DL.DDP5.1.Atmos.mkv';
const _longError =
    'Connection closed while receiving data from the server, after 3 retries';

DownloadProgress _dl(
  String id,
  DownloadState state, {
  String? name,
  double progress = .5,
  String? path,
  String? error,
}) => DownloadProgress(
  id: id,
  filename: name ?? 'file-$id.mkv',
  state: state,
  progress: progress,
  error: error,
  filePath: path,
  bytesReceived: 1536 * 1024 * 1024,
  bytesTotal: 3072 * 1024 * 1024,
  speedMBps: state == DownloadState.running ? 12.4 : null,
  eta: state == DownloadState.running
      ? const Duration(hours: 1, minutes: 5)
      : null,
);

/// One download in every state. The finished file does not exist, so nothing
/// ever reaches the real player.
List<DownloadProgress> _mixed() => [
  _dl('run', DownloadState.running),
  _dl(
    'done',
    DownloadState.complete,
    name: _awkward,
    progress: 1,
    path: '/storage/emulated/0/Movies/watchdog/$_awkward',
  ),
  _dl('queued', DownloadState.queued, progress: 0),
  _dl('paused', DownloadState.paused),
  _dl('saving', DownloadState.finishing, progress: 1),
  _dl('failed', DownloadState.failed, error: _longError),
  _dl('canceled', DownloadState.canceled),
];

List<DownloadProgress> _many(int n) => [
  for (var i = 0; i < n; i++) _dl('$i', DownloadState.paused),
];

late FakePlatform _platform;
final _runs = <List<String>>[];

Future<void> _pump(
  WidgetTester t, {
  List<DownloadProgress>? items,
  AppPalette palette = claudeDark,
  Map<String, int> exitCodes = const {},
}) async {
  _runs.clear();
  _platform = FakePlatform()..downloadList = items ?? _mixed();
  await t.pumpWidget(
    host(
      const DownloadsScreen(),
      palette: palette,
      overrides: [
        platformApiProvider.overrideWithValue(_platform),
        repositoryProvider.overrideWithValue(FakeRepository()),
        fileRevealerProvider.overrideWithValue(
          FileRevealer(
            run: (executable, arguments) async {
              _runs.add([executable, ...arguments]);
              return exitCodes[executable] ?? 0;
            },
          ),
        ),
      ],
    ),
  );
  await t.pumpAndSettle();
}

Finder _row(String id) => find.byKey(ValueKey('download-$id'));

Finder _in(String id, Finder f) => find.descendant(of: _row(id), matching: f);

/// A point on the row that is not a button.
Offset _body(WidgetTester t, String id) =>
    t.getTopLeft(_row(id)) + const Offset(40, 16);

/// The way each input type opens a row's menu without the overflow button.
Future<void> _openMenu(WidgetTester t, String id) async {
  if (Theme.of(t.element(_row(id))).platform == TargetPlatform.android) {
    await t.longPressAt(_body(t, id));
  } else {
    await t.tapAt(
      _body(t, id),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
  }
  await t.pumpAndSettle();
}

Future<void> _overflow(WidgetTester t, String id) async {
  await t.tap(_in(id, find.byTooltip('More actions')));
  await t.pumpAndSettle();
}

/// Entries of the open menu, sheet or popup, in order.
List<String> _entries(WidgetTester t) {
  final popup = find.byType(PopupMenuItem<int>);
  final items = popup.evaluate().isNotEmpty
      ? popup
      : find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListTile),
        );
  return [
    for (var i = 0; i < items.evaluate().length; i++)
      t
          .widget<Text>(
            find.descendant(of: items.at(i), matching: find.byType(Text)).first,
          )
          .data!,
  ];
}

Future<void> _choose(WidgetTester t, String label) async {
  final menu = find.byType(PopupMenuItem<int>).evaluate().isNotEmpty
      ? find.byType(PopupMenuItem<int>)
      : find.byType(ListTile);
  final entry = find.ancestor(of: find.text(label), matching: menu).last;
  await t.ensureVisible(entry);
  await t.pumpAndSettle();
  await t.tap(entry);
  await t.pumpAndSettle();
}

Future<void> _dismiss(WidgetTester t) async {
  await t.tapAt(const Offset(2, 2));
  await t.pumpAndSettle();
}

/// Id of the focused row, and whether the row itself (not a button) has focus.
(String?, bool) _focus() {
  final c = FocusManager.instance.primaryFocus?.context;
  return (
    c?.findAncestorWidgetOfExactType<DownloadTile>()?.d.id,
    c?.findAncestorWidgetOfExactType<IconButton>() == null,
  );
}

Future<void> _key(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pumpAndSettle();
}

ScrollableState _list(WidgetTester t) =>
    t.state<ScrollableState>(find.byType(Scrollable).first);

void main() {
  group('size matrix', () {
    const touch = [
      (Size(360, 640), false),
      (Size(400, 900), false),
      (Size(915, 412), false), // phone landscape stays a list
      (Size(1280, 800), true),
    ];
    const mouse = [
      (Size(360, 480), false),
      (Size(800, 400), true),
      (Size(940, 1050), true),
      (Size(1920, 1080), true),
    ];
    Future<void> check(
      WidgetTester t,
      Size size,
      bool columns,
      AppPalette palette,
      double scale,
    ) async {
      useView(t, size, textScale: scale);
      await _pump(t, palette: palette);
      expect(t.takeException(), isNull);
      expect(
        find.text('Status'),
        columns ? findsOneWidget : findsNothing,
        reason: 'columns',
      );
      // Build every row, then the longest menu and the confirmation.
      await t.scrollUntilVisible(
        _row('canceled'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.takeException(), isNull);
      _list(t).position.jumpTo(0);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        _in('done', find.byTooltip('More actions')),
        60,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(_in('done', find.byTooltip('More actions')));
      await t.pumpAndSettle();
      await _overflow(t, 'done');
      expect(t.takeException(), isNull);
      await _choose(t, 'Remove');
      expect(find.text('Remove download?'), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(_platform.calls, isEmpty);
    }

    for (final palette in allPalettes) {
      for (final scale in [1.0, ...textScales]) {
        for (final (size, columns) in touch) {
          testWidgets(
            'touch ${size.width}x${size.height} ${palette.id} x$scale',
            (t) => check(t, size, columns, palette, scale),
          );
        }
        for (final (size, columns) in mouse) {
          testWidgets(
            'pointer ${size.width}x${size.height} ${palette.id} x$scale',
            (t) => check(t, size, columns, palette, scale),
            variant: pointer,
          );
        }
      }
    }
  });

  group('layout', () {
    testWidgets('wide: columns, capped at 1100 and centred', (t) async {
      useView(t, const Size(1920, 1080));
      await _pump(t);
      final row = t.getRect(_row('run'));
      // The cap includes the page's 24 side padding, less the row's own 12.
      expect(row.width, 1100 - 2 * 12);
      expect(row.center.dx, 960);
      expect(
        t.getTopLeft(find.text('Downloads')).dx,
        t.getTopLeft(find.text('Name')).dx,
        reason: 'the heading is centred with the rows',
      );
      // Cells line up under their headings.
      for (final (heading, cell) in [
        ('Name', 'file-run.mkv'),
        ('Status', 'Downloading · 50%'),
        ('Size', '1.5 GB / 3.0 GB'),
        ('Speed', '12 MB/s'),
      ]) {
        expect(
          t.getTopLeft(_in('run', find.text(cell))).dx,
          t.getTopLeft(find.text(heading)).dx,
          reason: heading,
        );
      }
      expect(_in('run', find.text('1h 05m left')), findsOneWidget);
      expect(_in('run', find.byType(LinearProgressIndicator)), findsOneWidget);
      expect(_in('done', find.text('Movies/watchdog/$_awkward')), findsOne);
      expect(_in('done', find.byType(LinearProgressIndicator)), findsNothing);
      expect(_in('failed', find.text('Failed')), findsOneWidget);
      expect(_in('failed', find.text(_longError)), findsOneWidget);
      expect(find.text('Saving to Movies…  · 100%'), findsNothing);
      expect(_in('saving', find.text('Saving to Movies… · 100%')), findsOne);
    }, variant: pointer);

    testWidgets('just wide enough: the rows fill the window', (t) async {
      useView(t, const Size(760, 900));
      await _pump(t);
      expect(find.text('Status'), findsOneWidget);
      expect(t.getRect(_row('run')).width, 760 - 2 * 8);
    }, variant: pointer);

    for (final size in const [Size(640, 900), Size(759, 900)]) {
      testWidgets('rail but ${size.width} wide: the list', (t) async {
        useView(t, size);
        await _pump(t);
        expect(find.text('Status'), findsNothing);
        expect(find.byType(AppBar), findsNothing);
        expect(find.text('Downloads'), findsOneWidget);
      }, variant: pointer);
    }

    testWidgets('compact: app bar and one status line per download', (t) async {
      useView(t, const Size(600, 1800));
      await _pump(t);
      expect(find.widgetWithText(AppBar, 'Downloads'), findsOneWidget);
      expect(
        find.text(
          'Downloading · 50% · 1.5 GB / 3.0 GB · 12 MB/s · 1h 05m left',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Failed · 1.5 GB / 3.0 GB · $_longError'),
        findsOneWidget,
      );
      expect(find.text('Movies/watchdog/$_awkward'), findsOneWidget);
    });

    testWidgets('buttons go under the name only where it gets squeezed', (
      t,
    ) async {
      bool below(WidgetTester t) =>
          t.getTopLeft(_in('paused', find.byTooltip('Resume'))).dy >=
          t.getBottomLeft(_in('paused', find.text('file-paused.mkv'))).dy;

      useView(t, const Size(400, 1800));
      await _pump(t);
      expect(below(t), isFalse);
      t.view.physicalSize = const Size(360, 1800);
      await t.pumpAndSettle();
      expect(below(t), isTrue);
    });

    testWidgets('inline buttons per state', (t) async {
      useView(t, const Size(1280, 1000));
      await _pump(t);
      const all = [
        'Pause',
        'Resume',
        'Cancel',
        'Play',
        'Open in external player',
        'Remove',
        'More actions',
      ];
      for (final (id, shown) in [
        ('run', ['Pause', 'Cancel', 'More actions']),
        ('queued', ['Pause', 'Cancel', 'More actions']),
        ('paused', ['Resume', 'Cancel', 'More actions']),
        ('saving', ['Cancel', 'More actions']),
        ('done', ['Play', 'Open in external player', 'Remove', 'More actions']),
        ('failed', ['Remove', 'More actions']),
        ('canceled', ['Remove', 'More actions']),
      ]) {
        for (final tip in all) {
          expect(
            _in(id, find.byTooltip(tip)),
            shown.contains(tip) ? findsOneWidget : findsNothing,
            reason: '$id: $tip',
          );
        }
      }
    });

    testWidgets('empty', (t) async {
      await _pump(t, items: []);
      expect(find.text('No downloads yet.'), findsOneWidget);
    });

    testWidgets('unknown progress: an indeterminate bar', (t) async {
      useView(t, const Size(1000, 800));
      _platform = FakePlatform()
        ..downloadList = [
          const DownloadProgress(
            id: 'u',
            filename: 'u.mkv',
            state: DownloadState.running,
            progress: -1,
          ),
        ];
      await t.pumpWidget(
        host(
          const DownloadsScreen(),
          overrides: [platformApiProvider.overrideWithValue(_platform)],
        ),
      );
      await t.pump();
      await t.pump();
      expect(
        t
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      expect(find.text('Downloading'), findsOneWidget);
      expect(t.takeException(), isNull);
    }, variant: pointer);

    testWidgets('live updates reach a wide row', (t) async {
      useView(t, const Size(1000, 800));
      await _pump(t, items: [_dl('run', DownloadState.running)]);
      _platform.updates.add(
        _dl('run', DownloadState.complete, progress: 1, path: '/x/y.mkv'),
      );
      await t.pumpAndSettle();
      expect(find.text('Complete'), findsOneWidget);
      expect(find.text('/x/y.mkv'), findsOneWidget);
      expect(find.text('12 MB/s'), findsNothing);
    }, variant: pointer);
  });

  group('menu', () {
    const touch = {
      'run': ['Pause', 'Cancel download'],
      'queued': ['Pause', 'Cancel download'],
      'paused': ['Resume', 'Cancel download'],
      'saving': ['Cancel download'],
      'done': ['Play', 'Open in external player', 'Remove'],
      'failed': ['Remove'],
      'canceled': ['Remove'],
    };
    const mouse = {
      'done': [
        'Play',
        'Open in external player',
        'Show in folder',
        'Copy path',
        'Remove',
      ],
    };

    for (final width in const [400.0, 1280.0]) {
      testWidgets('touch $width: long-press and overflow give one sheet', (
        t,
      ) async {
        useView(t, Size(width, 1800));
        await _pump(t);
        for (final MapEntry(key: id, value: entries) in touch.entries) {
          await _openMenu(t, id);
          expect(find.byType(BottomSheet), findsOneWidget, reason: id);
          expect(_entries(t), entries, reason: id);
          await _dismiss(t);
          await _overflow(t, id);
          expect(_entries(t), entries, reason: id);
          await _dismiss(t);
        }
        expect(_platform.calls, isEmpty);
        expect(_platform.openedLocal, isEmpty);
      });

      testWidgets('pointer $width: right-click and overflow give one popup', (
        t,
      ) async {
        useView(t, Size(width, 1800));
        await _pump(t);
        for (final id in touch.keys) {
          final entries = mouse[id] ?? touch[id]!;
          await _openMenu(t, id);
          expect(find.byType(BottomSheet), findsNothing);
          expect(_entries(t), entries, reason: id);
          await _dismiss(t);
          await _overflow(t, id);
          expect(_entries(t), entries, reason: id);
          await _dismiss(t);
        }
        expect(_platform.calls, isEmpty);
      }, variant: pointer);
    }

    testWidgets('a finished item without a file: nothing to play or show', (
      t,
    ) async {
      useView(t, const Size(1000, 800));
      await _pump(t, items: [_dl('x', DownloadState.complete, progress: 1)]);
      await _openMenu(t, 'x');
      expect(_entries(t), ['Play', 'Open in external player', 'Remove']);
      for (final label in ['Play', 'Open in external player']) {
        expect(
          t
              .widget<PopupMenuItem<int>>(
                find.ancestor(
                  of: find.text(label),
                  matching: find.byType(PopupMenuItem<int>),
                ),
              )
              .enabled,
          isFalse,
        );
      }
    }, variant: pointer);

    Future<void> transfers(WidgetTester t) async {
      useView(t, const Size(1000, 1000));
      await _pump(t);
      for (final (id, label) in [
        ('run', 'Pause'),
        ('paused', 'Resume'),
        ('saving', 'Cancel download'),
      ]) {
        await _openMenu(t, id);
        await _choose(t, label);
      }
      expect(_platform.calls, ['pause:run', 'resume:paused', 'cancel:saving']);
    }

    testWidgets('touch: pause, resume, cancel', transfers);
    testWidgets('pointer: pause, resume, cancel', transfers, variant: pointer);

    Future<void> playing(WidgetTester t) async {
      useView(t, const Size(1000, 1000));
      await _pump(t);
      await _openMenu(t, 'done');
      await _choose(t, 'Open in external player');
      expect(_platform.openedLocal, [
        '/storage/emulated/0/Movies/watchdog/$_awkward',
      ]);
      await _openMenu(t, 'done');
      await _choose(t, 'Play');
      expect(find.textContaining('File not found'), findsOneWidget);
      expect(_platform.openedLocal, hasLength(1));
      expect(_platform.opened, isEmpty);
    }

    testWidgets('touch: play and external player', playing);
    testWidgets('pointer: play and external player', playing, variant: pointer);

    testWidgets('a platform error is shown', (t) async {
      useView(t, const Size(1000, 800));
      _platform = _Refusing()..downloadList = [_dl('r', DownloadState.running)];
      await t.pumpWidget(
        host(
          const DownloadsScreen(),
          overrides: [platformApiProvider.overrideWithValue(_platform)],
        ),
      );
      await t.pumpAndSettle();
      await _openMenu(t, 'r');
      await _choose(t, 'Pause');
      expect(find.textContaining('Cannot pause r'), findsOneWidget);
    }, variant: pointer);
  });

  group('tap and click', () {
    Future<void> taps(WidgetTester t) async {
      useView(t, const Size(1000, 1000));
      await _pump(t);
      for (final id in ['run', 'paused', 'failed']) {
        await t.tapAt(_body(t, id));
        await t.pumpAndSettle();
      }
      expect(_platform.calls, isEmpty);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await t.tapAt(_body(t, 'done'));
      await t.pumpAndSettle();
      expect(find.textContaining('File not found'), findsOneWidget);
    }

    testWidgets('touch: only a finished download plays', taps);
    testWidgets(
      'pointer: only a finished download plays',
      taps,
      variant: pointer,
    );

    testWidgets('hover highlights the row', (t) async {
      useView(t, const Size(1000, 800));
      await _pump(t);
      Color? fill() => t
          .widgetList<DecoratedBox>(_in('run', find.byType(DecoratedBox)))
          .map((b) => (b.decoration as BoxDecoration).color)
          .first;
      expect(fill(), isNull);
      final g = await t.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      addTearDown(g.removePointer);
      await g.moveTo(_body(t, 'run'));
      await t.pumpAndSettle();
      expect(fill(), t.element(_row('run')).tokens.hi);
    }, variant: pointer);
  });

  group('removal', () {
    Future<void> confirm(WidgetTester t) async {
      useView(t, const Size(1000, 1000));
      await _pump(t);
      Future<void> ask() async {
        await _openMenu(t, 'done');
        await _choose(t, 'Remove');
        expect(find.text('Remove download?'), findsOneWidget);
        expect(
          t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isFalse,
          reason: 'keeping the file is the default',
        );
        expect(_platform.calls, isEmpty, reason: 'asks first');
      }

      await ask();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(_platform.calls, isEmpty);

      await ask();
      await _dismiss(t);
      expect(find.text('Remove download?'), findsNothing);
      expect(_platform.calls, isEmpty);

      await ask();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(_platform.calls, ['remove:done:false']);

      await t.tap(_in('failed', find.byTooltip('Remove')));
      await t.pumpAndSettle();
      await t.tap(find.text('Also delete file'));
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(_platform.calls.last, 'remove:failed:true');
    }

    testWidgets('touch: always confirmed', confirm);
    testWidgets('pointer: always confirmed', confirm, variant: pointer);

    testWidgets('a confirmation survives crossing both breakpoints', (t) async {
      useView(t, const Size(1000, 900));
      await _pump(t);
      await t.tap(_in('done', find.byTooltip('Remove')));
      await t.pumpAndSettle();
      for (final width in const [700.0, 500.0]) {
        t.view.physicalSize = Size(width, 900);
        await t.pumpAndSettle();
        expect(find.text('Remove download?'), findsOneWidget);
      }
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(_platform.calls, ['remove:done:false']);
      expect(t.takeException(), isNull);
    }, variant: pointer);

    testWidgets('resizing keeps the list and its scroll position', (t) async {
      useView(t, const Size(1000, 600));
      await _pump(t, items: _many(40));
      final before = _list(t);
      before.position.jumpTo(600);
      await t.pumpAndSettle();
      for (final width in const [700.0, 500.0, 1000.0]) {
        t.view.physicalSize = Size(width, 600);
        await t.pumpAndSettle();
        expect(_list(t), same(before), reason: '$width');
        expect(before.position.pixels, 600, reason: '$width');
        expect(t.takeException(), isNull);
      }
    }, variant: pointer);
  });

  group('show in folder and copy path', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('dl'));
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<void> run(
      WidgetTester t,
      String path,
      String label, {
      Map<String, int> exitCodes = const {},
    }) async {
      useView(t, const Size(1000, 800));
      await _pump(
        t,
        items: [_dl('f', DownloadState.complete, progress: 1, path: path)],
        exitCodes: exitCodes,
      );
      await _openMenu(t, 'f');
      await _choose(t, label);
    }

    testWidgets('selects the file, quietly', (t) async {
      final path = (File('${tmp.path}/$_awkward')..writeAsBytesSync([1])).path;
      await run(t, path, 'Show in folder');
      expect(_runs.single, ['dbus-send', ...showItemsArguments(path)]);
      expect(find.byType(SnackBar), findsNothing);
    }, variant: pointer);

    testWidgets('a deleted file: the folder opens and it says so', (t) async {
      await run(t, '${tmp.path}/gone.mkv', 'Show in folder');
      expect(_runs.single, ['xdg-open', tmp.path]);
      expect(find.text('File not found. Opened its folder.'), findsOneWidget);
    }, variant: pointer);

    testWidgets('no file manager: reported', (t) async {
      final path = (File('${tmp.path}/a.mkv')..writeAsBytesSync([1])).path;
      await run(
        t,
        path,
        'Show in folder',
        exitCodes: {'dbus-send': 1, 'xdg-open': 3},
      );
      expect(_runs, hasLength(2));
      expect(
        find.text('Could not open a file manager for ${tmp.path}'),
        findsOneWidget,
      );
    }, variant: pointer);

    testWidgets('copy path copies the real path', (t) async {
      const path = '/storage/emulated/0/Movies/watchdog/$_awkward';
      await run(t, path, 'Copy path');
      expect(_platform.copied, [path]);
      expect(find.text('Path copied'), findsOneWidget);
      expect(_runs, isEmpty);
    }, variant: pointer);
  });

  group('keyboard', () {
    testWidgets('Tab and arrows move between rows', (t) async {
      useView(t, const Size(1000, 900));
      await _pump(t);
      await _key(t, LogicalKeyboardKey.tab);
      expect(_focus(), ('run', true));
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_focus(), ('done', true));
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_focus(), ('queued', true), reason: 'not playable, still a row');
      await _key(t, LogicalKeyboardKey.arrowUp);
      expect(_focus(), ('done', true));
      // Tab walks the row's own buttons, then reaches the next row.
      for (var i = 0; i < 4; i++) {
        await _key(t, LogicalKeyboardKey.tab);
        expect(_focus(), ('done', false), reason: 'button $i');
      }
      await _key(t, LogicalKeyboardKey.tab);
      expect(_focus(), ('queued', true));
    }, variant: pointer);

    testWidgets('arrows work in the compact list too', (t) async {
      useView(t, const Size(360, 640));
      await _pump(t);
      await _key(t, LogicalKeyboardKey.tab);
      expect(_focus(), ('run', true));
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_focus().$1, 'done');
    }, variant: pointer);

    testWidgets('arrows scroll a long list along', (t) async {
      useView(t, const Size(800, 400));
      await _pump(t, items: _many(30));
      await _key(t, LogicalKeyboardKey.tab);
      for (var i = 1; i < 30; i++) {
        await _key(t, LogicalKeyboardKey.arrowDown);
        expect(_focus(), ('$i', true));
      }
      expect(t.getRect(_row('29')).bottom, lessThanOrEqualTo(400));
    }, variant: pointer);

    testWidgets('Enter plays a finished download', (t) async {
      useView(t, const Size(1000, 900));
      await _pump(t);
      await _key(t, LogicalKeyboardKey.tab);
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.textContaining('File not found'), findsOneWidget);
      expect(find.byType(PopupMenuItem<int>), findsNothing);
    }, variant: pointer);

    testWidgets('Enter on any other row opens its menu', (t) async {
      useView(t, const Size(1000, 900));
      await _pump(t);
      await _key(t, LogicalKeyboardKey.tab);
      await _key(t, LogicalKeyboardKey.enter);
      expect(_entries(t), ['Pause', 'Cancel download']);
      await _key(t, LogicalKeyboardKey.escape);
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(_focus(), ('run', true), reason: 'focus comes back');
      expect(_platform.calls, isEmpty);
    }, variant: pointer);

    testWidgets('Enter on a button is the button, not the row', (t) async {
      useView(t, const Size(1000, 900));
      await _pump(t);
      await _key(t, LogicalKeyboardKey.tab);
      await _key(t, LogicalKeyboardKey.tab);
      expect(_focus(), ('run', false));
      await _key(t, LogicalKeyboardKey.enter);
      expect(_platform.calls, ['pause:run']);
      expect(find.byType(PopupMenuItem<int>), findsNothing);
    }, variant: pointer);

    for (final (name, key, shift) in [
      ('Menu key', LogicalKeyboardKey.contextMenu, false),
      ('Shift+F10', LogicalKeyboardKey.f10, true),
    ]) {
      testWidgets('$name opens the focused row\'s menu', (t) async {
        useView(t, const Size(1000, 900));
        await _pump(t);
        await _key(t, LogicalKeyboardKey.tab);
        await _key(t, LogicalKeyboardKey.arrowDown);
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await _key(t, key);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(_entries(t), contains('Show in folder'));
      }, variant: pointer);
    }

    testWidgets('focus shows on the row and survives an update', (t) async {
      useView(t, const Size(1000, 900));
      await _pump(t);
      await _key(t, LogicalKeyboardKey.tab);
      await _key(t, LogicalKeyboardKey.arrowDown);
      await _key(t, LogicalKeyboardKey.arrowDown);
      bool framed() => t
          .widgetList<DecoratedBox>(_in('queued', find.byType(DecoratedBox)))
          .any(
            (b) =>
                b.position == DecorationPosition.foreground &&
                (b.decoration as BoxDecoration).border != null,
          );
      expect(framed(), isTrue);
      _platform.updates.add(_dl('queued', DownloadState.running));
      await t.pumpAndSettle();
      expect(_focus(), ('queued', true));
      expect(framed(), isTrue);
    }, variant: pointer);
  });
}

class _Refusing extends FakePlatform {
  @override
  Future<void> pauseDownload(String id) async =>
      throw StateError('Cannot pause $id');
}
