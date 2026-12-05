/// What the cards of Home and Search offer: the menu of a title and of a
/// continue-watching entry, and the actions behind them. The actions hold on to
/// the navigator they were asked over, not to the card: a re-index can move or
/// drop a card while its menu, its files or the player are on the way.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/ui/actions_menu.dart';
import 'package:watchdog/core/ui/adaptive_panel.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/format.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart' show openTitle;
import 'package:watchdog/features/title/player_actions.dart';
import 'package:watchdog/features/title/resume.dart';
import 'package:watchdog/features/title/title_providers.dart';
import 'package:watchdog/features/title/ui/file_actions_sheet.dart'
    show describeError, showToast;
import 'package:watchdog/platform/platform_api.dart';

/// The menu of a title: Open, Play or Resume, external player, Download (not
/// for series) and Copy link. Files are fetched only when an entry needs them.
List<MenuAction> titleMenu(BuildContext c, WidgetRef ref, MediaTitle t) {
  final run = _CardActions(c);
  final resuming =
      ref
          .read(continueWatchingProvider)
          .value
          ?.any((i) => i.title.id == t.id) ??
      false;
  return [
    MenuAction('Open', Icons.info_outline, () => run.open(t)),
    MenuAction(
      resuming ? 'Resume' : 'Play',
      Icons.play_arrow,
      () => unawaited(run.play(t)),
    ),
    MenuAction(
      'Open in external player',
      Icons.open_in_new,
      () => unawaited(run.external(t)),
    ),
    if (t.kind != TitleKind.series)
      MenuAction('Download', Icons.download, () => unawaited(run.download(t))),
    MenuAction('Copy link', Icons.link, () => unawaited(run.copyLink(t))),
  ];
}

/// Plays or resumes [t] at once, without opening its page (Shift+Enter).
Future<void> playTitle(BuildContext c, MediaTitle t) => _CardActions(c).play(t);

/// The menu of a continue-watching entry.
List<MenuAction> resumeMenu(BuildContext c, ResumeItem item) {
  final run = _CardActions(c);
  return [
    MenuAction(
      'Resume',
      Icons.play_arrow,
      () => unawaited(run.playFile(item.title, item.file)),
    ),
    MenuAction('Open title', Icons.info_outline, () => run.open(item.title)),
    MenuAction(
      'Mark watched',
      Icons.check,
      () => unawaited(run.markWatched(item)),
    ),
  ];
}

/// Resumes a continue-watching entry at once.
Future<void> playResume(BuildContext c, ResumeItem item) =>
    _CardActions(c).playFile(item.title, item.file);

/// Titles whose files are being fetched for a card action: a second press
/// meanwhile does nothing.
final _fetching = Provider<Set<int>>((ref) => <int>{});

/// The number of the newest card action that had to fetch: an older one that
/// lands later is dropped.
final _newest = Provider<List<int>>((ref) => [0]);

/// The route on top of [navigator], without popping anything.
Route<Object?>? _topOf(NavigatorState navigator) {
  Route<Object?>? top;
  if (navigator.mounted) {
    navigator.popUntil((route) {
      top = route;
      return true;
    });
  }
  return top;
}

/// How long a fetch may take before it is announced.
const _slow = Duration(milliseconds: 500);

class _CardActions {
  _CardActions(BuildContext c)
    : _navigator = Navigator.of(c),
      _root = Navigator.of(c, rootNavigator: true),
      _container = ProviderScope.containerOf(c, listen: false);
  final NavigatorState _navigator, _root;
  final ProviderContainer _container;

  /// Where the user is: the top of both navigators, and the tab.
  (Route<Object?>?, Route<Object?>?, int) _where() =>
      (_topOf(_navigator), _topOf(_root), _container.read(navIndexProvider));

  /// Where pages, panels and toasts hang from.
  BuildContext? get _page => _navigator.mounted ? _navigator.context : null;

  PlatformApi get _platform => _container.read(platformApiProvider);

  void _toast(String text, {bool error = false}) {
    final page = _page;
    if (page != null) showToast(page, text, error: error);
  }

  Future<void> _guarded(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      _toast(describeError(e), error: true);
    }
  }

  void open(MediaTitle t) {
    final page = _page;
    if (page != null) openTitle(page, t);
  }

  Future<void> play(MediaTitle t) async {
    final file = await _toPlay(t);
    if (file != null) await playFile(t, file);
  }

  /// In the app: an episode with its queue, anything else alone. Refreshes the
  /// progress marks afterwards.
  Future<void> playFile(MediaTitle t, MediaFile f) async {
    final page = _page;
    if (page == null) return;
    final actions = _container.read(playerActionsProvider);
    final repo = _container.read(repositoryProvider);
    await _guarded(() async {
      if (f.seasonId != null) {
        await actions.playEpisode(page, repo, t, f);
      } else {
        await actions.playFile(page, f, t);
      }
    });
    _refreshMarks(t.id);
  }

  Future<void> markWatched(ResumeItem item) => _guarded(() async {
    await _container.read(repositoryProvider).markWatched(item.file.id);
    _refreshMarks(item.title.id);
  });

  Future<void> external(MediaTitle t) async {
    final file = t.kind == TitleKind.series
        ? await _toPlay(t)
        : await _choose(t, playableOnly: true);
    if (file == null) return;
    await _guarded(
      () => _platform.openExternal([
        ExternalMedia(url: file.url, title: '${t.name} - ${file.name}'),
      ]),
    );
  }

  Future<void> download(MediaTitle t) async {
    final file = await _choose(t, playableOnly: false);
    if (file == null) return;
    await _guarded(() async {
      await _platform.enqueueDownload(file.url, file.name, fileId: file.id);
      final page = _page;
      if (page == null || !page.mounted) return;
      showToast(
        page,
        'Download queued',
        action: SnackBarAction(
          label: 'View',
          onPressed: () {
            if (_navigator.mounted) _navigator.popUntil((r) => r.isFirst);
            _container.read(navIndexProvider.notifier).go(tabDownloads);
          },
        ),
      );
    });
  }

  /// A series links to its folder; a movie to the video file itself.
  Future<void> copyLink(MediaTitle t) async {
    final url = t.kind == TitleKind.series
        ? t.folderUrl
        : (await _choose(t, playableOnly: false))?.url;
    if (url == null) return;
    await _guarded(() async {
      await _platform.copyUrl(url);
      _toast('Link copied');
    });
  }

  void _refreshMarks(int titleId) => _container
    ..invalidate(titleDetailProvider(titleId))
    ..invalidate(continueWatchingProvider);

  /// The file Play and Resume start with; null after saying why not.
  Future<MediaFile?> _toPlay(MediaTitle t) async {
    final found = await _withFiles(t, (repo) => _resumeFile(repo, t));
    if (found != null && found.isEmpty) {
      _toast('Nothing playable in this title.', error: true);
    }
    return found?.firstOrNull;
  }

  /// One file of a movie: the only one, else the one picked from a list.
  Future<MediaFile?> _choose(MediaTitle t, {required bool playableOnly}) async {
    final files = await _withFiles(
      t,
      (repo) async => [
        for (final f in await repo.titleFiles(t.id))
          if (f.playable || !playableOnly) f,
      ],
    );
    if (files == null) return null;
    if (files.length == 1) return files.single;
    if (files.isEmpty) {
      _toast(
        playableOnly
            ? 'Nothing playable in this title.'
            : 'This title has no files.',
        error: true,
      );
      return null;
    }
    final page = _page;
    if (page == null || !page.mounted) return null;
    return showAdaptivePanel<MediaFile>(
      page,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FileChoice(files),
    );
  }

  /// Fetches [t]'s files if they are not stored yet, then [read]s them. Null:
  /// the fetch failed (and said so), one is already on its way, or the user has
  /// meanwhile asked for something else or gone elsewhere: a player or a panel
  /// opening over that would be a surprise.
  Future<List<MediaFile>?> _withFiles(
    MediaTitle t,
    Future<List<MediaFile>> Function(Repository repo) read,
  ) async {
    final busy = _container.read(_fetching);
    if (!busy.add(t.id)) return null;
    final newest = _container.read(_newest);
    final request = ++newest[0];
    final from = _where();
    final page = _page;
    final messenger = page == null ? null : ScaffoldMessenger.maybeOf(page);
    var announced = false;
    final timer = Timer(_slow, () {
      announced = true;
      messenger
        ?..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Loading files…'),
            duration: Duration(minutes: 1),
          ),
        );
    });
    void settle() {
      timer.cancel();
      busy.remove(t.id);
      if (announced && (messenger?.mounted ?? false)) {
        messenger!.clearSnackBars();
      }
    }

    try {
      await _container.read(titleFilesLoaderProvider).ensureLoaded(t.id);
      final files = await read(_container.read(repositoryProvider));
      settle();
      return request == newest[0] && _where() == from ? files : null;
    } catch (e) {
      settle();
      _toast(describeError(e), error: true);
      return null;
    }
  }
}

/// What Play starts, as a list of one (empty: nothing playable): the file of
/// the continue-watching entry, else the first unwatched episode, else a
/// movie's file with progress or its first.
Future<List<MediaFile>> _resumeFile(Repository repo, MediaTitle t) async {
  final series = t.kind == TitleKind.series;
  final seasons = series ? await repo.seasons(t.id) : const <SeasonEpisodes>[];
  final all = series
      ? [for (final s in seasons) ...s.files]
      : await repo.titleFiles(t.id);
  final files = [
    for (final f in all)
      if (f.playable) f,
  ];
  if (files.isEmpty) return const [];
  final entry = (await repo.continueWatching())
      .where((i) => i.title.id == t.id)
      .firstOrNull;
  final last = files.where((f) => f.id == entry?.file.id).firstOrNull;
  if (last != null) return [last];
  final states = await repo.watchStates([for (final f in files) f.id]);
  if (series) return [?pickResume(seasons, states)];
  bool started(MediaFile f) {
    final s = states[f.id];
    return s != null && !s.watched && s.positionMs > 0;
  }

  return [files.where(started).firstOrNull ?? files.first];
}

/// The versions of a movie, for Download, the external player and Copy link.
class _FileChoice extends StatelessWidget {
  const _FileChoice(this.files);
  final List<MediaFile> files;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Semantics(
              header: true,
              child: Text(
                'Choose a file',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: files.length,
              itemBuilder: (context, i) {
                final f = files[i];
                final q = qualityOfName(f.name);
                return ListTile(
                  key: Key('pick-file-${f.id}'),
                  autofocus: i == 0,
                  title: Text(
                    f.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (q != null) '${q}p',
                      if (f.sizeKb != null) formatSizeKb(f.sizeKb),
                      f.ext.toUpperCase(),
                      if (!f.playable) 'not playable',
                    ].join(' · '),
                  ),
                  onTap: () => Navigator.pop(context, f),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
