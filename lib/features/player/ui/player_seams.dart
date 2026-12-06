/// The two places where the in-page player meets libmpv, as providers, so a
/// widget test can run the whole player (lifecycle, controls, keys) with a fake
/// session and a stand-in video and never load media_kit.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/domain/subtitle_style.dart';
import 'package:watchdog/features/player/player_session.dart';
import 'package:watchdog/features/player/ui/player_overlays.dart';
import 'package:watchdog/features/series/domain/playlist.dart';
import 'package:watchdog/platform/app_dirs.dart';

/// Creates the session of an [InlinePlayer]. The real one is a
/// [PlayerSession] (a media_kit `Player`).
typedef PlayerSessionFactory = PlaybackSession Function({
  required PlayerSettings settings,
  required Playlist playlist,
  String? cacheDir,
  double? initialVolume,
  void Function()? onHwdecAutoOff,
  void Function(SubtitleStyle)? onSubtitleStyle,
});

final playerSessionFactoryProvider = Provider<PlayerSessionFactory>(
  (ref) =>
      ({
        required settings,
        required playlist,
        cacheDir,
        initialVolume,
        onHwdecAutoOff,
        onSubtitleStyle,
      }) => PlayerSession(
        repo: ref.read(repositoryProvider),
        settings: settings,
        playlist: playlist,
        cacheDir: cacheDir,
        initialVolume: initialVolume,
        onHwdecAutoOff: onHwdecAutoOff,
        onSubtitleStyle: onSubtitleStyle,
      ),
);

/// The video texture and its subtitle view.
typedef VideoSurfaceBuilder = Widget Function(
  BuildContext context,
  PlaybackSession session, {
  required bool fullscreen,
});

final videoSurfaceBuilderProvider = Provider<VideoSurfaceBuilder>(
  (ref) =>
      (context, session, {required fullscreen}) =>
          buildPlayerVideo(session, fullscreen: fullscreen),
);

/// The app's own cache folder (never the shared system temp), or null when it
/// cannot be found: the player's temp files in it are cleared when it closes.
final playerCacheDirProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    try {
      return (await appCacheDir()).path;
    } catch (_) {
      return null;
    }
  },
);
