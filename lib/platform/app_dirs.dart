import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:path_provider/path_provider.dart';

/// The app's own cache folder: poster images, player temp files, external
/// player playlists and downloaded updates live in it, and the app deletes
/// files there without asking. Never use a folder shared with other programs.
///
/// Android: `getTemporaryDirectory()`, the app-private `cacheDir` that
/// res/xml/file_paths.xml exposes as `cache-path`.
///
/// Linux: `$XDG_CACHE_HOME/<app id>` (normally
/// `~/.cache/dev.watchdog.watchdog`; path_provider_linux 2.2.2 creates it).
/// `getTemporaryDirectory()` there is the shared `$TMPDIR` or `/tmp`, where a
/// user's own files would pass for ours.
Future<Directory> appCacheDir() =>
    defaultTargetPlatform == TargetPlatform.android
    ? getTemporaryDirectory()
    : getApplicationCacheDirectory();

/// Where the Android file picker puts its copies of picked files
/// (`<cache>/file_picker/<uuid>/<name>`, android_file_picker 2.2.1). Only files
/// in here are ours to delete: the Linux picker hands back the user's own path.
String pickerCopiesDir(String cacheDir) => '$cacheDir/file_picker';
