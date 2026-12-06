/// Everything the player does to the operating system's window: fullscreen and
/// the portrait lock. One seam, so widget tests can record the calls and
/// nothing in the player touches `SystemChrome` directly.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show defaultEnterNativeFullscreen, defaultExitNativeFullscreen;

abstract interface class PlayerSystemUi {
  /// Enters or leaves fullscreen: immersive and landscape on Android, the
  /// native window on desktop. Leaving restores the bars, frees rotation, and
  /// then re-applies a portrait hold that is still wanted.
  Future<void> fullscreen(bool on);

  /// Keeps the screen in portrait (phones, while a session exists and not in
  /// fullscreen). Counted: a page that is replaced is disposed after its
  /// successor has started, so two holds overlap. The returned callback gives
  /// one hold back (calling it twice is harmless); the last one frees rotation.
  VoidCallback holdPortrait();
}

class DefaultPlayerSystemUi implements PlayerSystemUi {
  DefaultPlayerSystemUi({
    bool? android,
    this._enter = defaultEnterNativeFullscreen,
    this._exit = defaultExitNativeFullscreen,
    this._orient = SystemChrome.setPreferredOrientations,
  }) : _android = android ?? Platform.isAndroid;

  final bool _android;
  final Future<void> Function() _enter;
  final Future<void> Function() _exit;
  final Future<void> Function(List<DeviceOrientation>) _orient;
  int _holds = 0;
  bool _fullscreen = false;

  static const _portrait = [DeviceOrientation.portraitUp];

  @override
  Future<void> fullscreen(bool on) async {
    if (_fullscreen == on) return;
    _fullscreen = on;
    if (on) {
      await _enter();
      return;
    }
    await _exit();
    // The exit freed rotation; a page that still wants portrait gets it back.
    if (_holds > 0 && _android && !_fullscreen) await _orient(_portrait);
  }

  @override
  VoidCallback holdPortrait() {
    _holds++;
    if (_holds == 1 && _android && !_fullscreen) unawaited(_orient(_portrait));
    var given = false;
    return () {
      if (given) return;
      given = true;
      _holds--;
      if (_holds == 0 && _android && !_fullscreen) {
        unawaited(_orient(const []));
      }
    };
  }
}

final playerSystemUiProvider = Provider<PlayerSystemUi>(
  (ref) => DefaultPlayerSystemUi(),
);
