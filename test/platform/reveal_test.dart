import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/platform/reveal.dart';

/// Names a third-party server can hand us.
const _names = [
  'plain.mkv',
  'with space.mkv',
  'comma, one, two.mkv',
  "single ' and \" double.mkv",
  '#1 100% done %20 ?.mkv',
  r'$(touch pwned); `x` && y | z > w.mkv',
  'ডিউন পর্ব ২ 🎬.mkv',
  '--option.mkv',
  'back\\slash [1] {2}.mkv',
];

/// Records command lines; no program is ever started.
class _Run {
  _Run([this.codes = const {}, this.missing = const {}]);

  /// Exit code per executable (default 0).
  final Map<String, int> codes;

  /// Executables that cannot be started.
  final Set<String> missing;
  final calls = <(String, List<String>)>[];

  Future<int> call(String executable, List<String> arguments) async {
    calls.add((executable, arguments));
    if (missing.contains(executable)) {
      throw ProcessException(executable, arguments, 'No such file', 2);
    }
    return codes[executable] ?? 0;
  }

  List<String> get executables => [for (final c in calls) c.$1];
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('reveal'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String make(String name) =>
      (File('${tmp.path}/$name')..writeAsBytesSync([1])).path;

  group('showItemsArguments', () {
    test('one URI, no commas to split on, empty startup id', () {
      for (final name in _names) {
        final path = '/home/u/Downloads/watchdog/$name';
        final args = showItemsArguments(path);
        expect(args, contains('--print-reply'));
        expect(args, contains('--dest=org.freedesktop.FileManager1'));
        expect(args, contains('org.freedesktop.FileManager1.ShowItems'));
        expect(args.last, 'string:');
        final value = args[args.length - 2];
        expect(value, startsWith('array:string:file:///home/u/'));
        final uri = value.substring('array:string:'.length);
        expect(uri, isNot(contains(',')), reason: name);
        expect(uri, isNot(contains(' ')), reason: name);
        expect(uri, isNot(contains('#')), reason: name);
        expect(uri, isNot(contains('"')), reason: name);
        // The file manager gets exactly this file back.
        expect(Uri.parse(uri).toFilePath(windows: false), path, reason: name);
      }
    });

    test('percent encodes the specials', () {
      expect(
        showItemsArguments('/d/a b,c#d%e.mkv')
            .firstWhere((a) => a.startsWith('array:')),
        'array:string:file:///d/a%20b%2Cc%23d%25e.mkv',
      );
    });
  });

  group('FileRevealer.reveal', () {
    test('selects the file through the file manager service', () async {
      for (final name in _names) {
        final path = make(name);
        final run = _Run();
        expect(
          await FileRevealer(run: run.call).reveal(path),
          RevealOutcome.selected,
        );
        expect(run.executables, ['dbus-send'], reason: name);
        expect(run.calls.single.$2, showItemsArguments(path));
      }
    });

    for (final (why, run) in [
      ('no service answers', _Run({'dbus-send': 1})),
      ('dbus-send is missing', _Run(const {}, {'dbus-send'})),
    ]) {
      test('$why: opens the folder, as one plain argument', () async {
        final path = make('a, b #1.mkv');
        run.calls.clear();
        expect(
          await FileRevealer(run: run.call).reveal(path),
          RevealOutcome.folderOpened,
        );
        expect(run.executables, ['dbus-send', 'xdg-open']);
        expect(run.calls.last.$2, [tmp.path]);
      });
    }

    for (final (why, run) in [
      ('both fail', _Run({'dbus-send': 1, 'xdg-open': 3})),
      ('neither exists', _Run(const {}, {'dbus-send', 'xdg-open'})),
    ]) {
      test('$why: says so', () async {
        final path = make('x.mkv');
        await expectLater(
          FileRevealer(run: run.call).reveal(path),
          throwsA(
            isA<RevealException>().having(
              (e) => e.message,
              'message',
              'Could not open a file manager for ${tmp.path}',
            ),
          ),
        );
      });
    }

    test('a deleted file: only its folder is opened, and reported', () async {
      final run = _Run();
      expect(
        await FileRevealer(run: run.call).reveal('${tmp.path}/gone.mkv'),
        RevealOutcome.fileMissing,
      );
      expect(run.executables, ['xdg-open']);
      expect(run.calls.single.$2, [tmp.path]);
    });

    test('a deleted folder: nothing runs', () async {
      final run = _Run();
      await expectLater(
        FileRevealer(run: run.call).reveal('${tmp.path}/no/gone.mkv'),
        throwsA(
          isA<RevealException>().having(
            (e) => '$e',
            'text',
            'Folder not found: ${tmp.path}/no',
          ),
        ),
      );
      expect(run.calls, isEmpty);
    });

    test('only absolute paths: nothing runs otherwise', () async {
      for (final path in ['', 'x.mkv', '--help', 'file:///etc/hosts']) {
        final run = _Run();
        await expectLater(
          FileRevealer(run: run.call).reveal(path),
          throwsA(isA<RevealException>()),
        );
        expect(run.calls, isEmpty, reason: path);
      }
    });

    test('never starts a shell', () async {
      final run = _Run({'dbus-send': 1});
      await FileRevealer(run: run.call).reveal(make('; rm -rf ~.mkv'));
      expect(run.executables, ['dbus-send', 'xdg-open']);
    });
  });
}
