/// Shows a downloaded file in the Linux file manager.
///
/// File names come from a third-party server: nothing here goes through a
/// shell, every value is one process argument.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runs [executable] with [arguments] (no shell) and returns its exit code.
/// Throws [ProcessException] when it cannot be started.
typedef RunProgram = Future<int> Function(
  String executable,
  List<String> arguments,
);

/// Longest wait for a helper; one still running then counts as success
/// (`xdg-open` can stay alive as long as the file manager it started).
const _wait = Duration(seconds: 12);

Future<int> runProgram(String executable, List<String> arguments) async {
  final p = await Process.start(executable, arguments);
  unawaited(p.stdout.drain<void>());
  unawaited(p.stderr.drain<void>());
  return p.exitCode.timeout(_wait, onTimeout: () => 0);
}

/// `dbus-send` arguments for `org.freedesktop.FileManager1.ShowItems`, which
/// opens the folder with the file selected. `array:string:` splits its value
/// on commas, so those are percent-encoded like the other specials.
List<String> showItemsArguments(String path) => [
  '--session',
  '--type=method_call',
  // Waits for the answer, so "no such service" is a non-zero exit.
  '--print-reply',
  '--reply-timeout=10000',
  '--dest=org.freedesktop.FileManager1',
  '/org/freedesktop/FileManager1',
  'org.freedesktop.FileManager1.ShowItems',
  'array:string:${Uri.file(path, windows: false).toString().replaceAll(',', '%2C')}',
  // Empty startup id (no quotes: there is no shell to strip them).
  'string:',
];

enum RevealOutcome {
  /// The file manager accepted the request to select the file.
  selected,

  /// No file manager service answered: only the folder was opened.
  folderOpened,

  /// The file is gone; its folder was opened.
  fileMissing,
}

/// Nothing could be shown; [message] is meant for the user.
class RevealException implements Exception {
  const RevealException(this.message);
  final String message;

  @override
  String toString() => message;
}

class FileRevealer {
  const FileRevealer({this.run = runProgram});

  /// Seam so tests never start a real program.
  final RunProgram run;

  /// Shows the file at the absolute [path], falling back to opening its
  /// folder. Throws [RevealException] when neither works.
  Future<RevealOutcome> reveal(String path) async {
    // An absolute path can never be read as an option.
    if (!path.startsWith('/')) {
      throw RevealException('Not a local file: $path');
    }
    final file = File(path);
    final folder = file.parent.path;
    final exists = file.existsSync();
    if (exists && await _ok('dbus-send', showItemsArguments(path))) {
      return RevealOutcome.selected;
    }
    if (!Directory(folder).existsSync()) {
      throw RevealException('Folder not found: $folder');
    }
    if (await _ok('xdg-open', [folder])) {
      return exists ? RevealOutcome.folderOpened : RevealOutcome.fileMissing;
    }
    throw RevealException('Could not open a file manager for $folder');
  }

  Future<bool> _ok(String executable, List<String> arguments) async {
    try {
      return await run(executable, arguments) == 0;
    } on ProcessException {
      return false;
    }
  }
}

/// Overridden in tests.
final fileRevealerProvider = Provider<FileRevealer>(
  (ref) => const FileRevealer(),
);
