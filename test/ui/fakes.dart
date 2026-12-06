import 'package:watchdog/tmdb/tmdb_models.dart';
import 'package:flutter_test/flutter_test.dart' show addTearDown, WidgetTester;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart' show BuildContext, Size;
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/theme/theme_store.dart';
import 'package:watchdog/features/player/domain/player_settings.dart';
import 'package:watchdog/features/player/player_providers.dart';
import 'package:watchdog/features/title/player_actions.dart';
import 'package:watchdog/core/config/crawl_config.dart';
import 'package:watchdog/crawler/listing_client.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/platform/platform_api.dart';

MediaTitle mkTitle(
  int id,
  String name, {
  TitleKind kind = TitleKind.movie,
  int categoryId = 1,
  int? year,
  int? quality,
}) => MediaTitle(
  id: id,
  categoryId: categoryId,
  name: name,
  kind: kind,
  folderUrl: 'http://h/$id/',
  year: year,
  quality: quality,
  addedAt: DateTime(2020),
);

MediaFile mkFile(
  int id,
  int titleId,
  String name, {
  int? seasonId,
  bool playable = true,
  int? sizeKb,
}) => MediaFile(
  id: id,
  titleId: titleId,
  name: name,
  url: 'http://h/$titleId/$name',
  ext: name.split('.').last,
  playable: playable,
  seasonId: seasonId,
  sizeKb: sizeKb,
);

/// In-memory Repository for widget tests; unneeded methods throw.
class FakeRepository implements Repository {
  FakeRepository({
    this.cats = const [],
    this.titles = const [],
    this.files = const [],
    this.seasonList = const [],
  });
  final List<Category> cats;
  final List<MediaTitle> titles;
  final List<MediaFile> files;
  final List<SeasonEpisodes> seasonList;
  final watched = <int, bool>{};
  final progress = <int, WatchState>{};
  final resumeItems = <ResumeItem>[];
  final seasonMarks = <(int, int?, bool)>[];
  final _changes = StreamController<void>.broadcast();
  final _tmdbChanges = StreamController<void>.broadcast();

  List<MediaTitle> _filtered(BrowseFilter f) => [
    for (final t in titles)
      if ((f.categoryId == null || t.categoryId == f.categoryId) &&
          (!f.hasYearFilter ||
              f.years.contains(t.year) ||
              f.yearRanges.any((r) => t.year != null && r.contains(t.year!))) &&
          (f.qualities.isEmpty || f.qualities.contains(t.quality)) &&
          (f.kind == null || t.kind == f.kind) &&
          (f.genreIds.isEmpty ||
              (tmdbData[t.id]?.genres.any((g) => f.genreIds.contains(g.id)) ??
                  false)))
        t,
  ];

  /// Same orders as the real repository.
  static int _compare(MediaTitle a, MediaTitle b, BrowseSort s) {
    final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    final byName = name != 0 ? name : a.id.compareTo(b.id);
    switch (s) {
      case BrowseSort.nameAsc:
        return byName;
      case BrowseSort.yearDesc:
        // Newest first, unknown years last.
        final y = (b.year ?? -1).compareTo(a.year ?? -1);
        return y != 0 ? y : byName;
      case BrowseSort.recentlyAdded:
        final d = b.addedAt.compareTo(a.addedAt);
        return d != 0 ? d : b.id.compareTo(a.id);
    }
  }

  List<T> _page<T>(List<T> l, int o, int n) => l.skip(o).take(n).toList();

  // ---- TMDB (configurable for widget tests) ----
  final tmdbData = <int, TmdbInfo>{};
  final tmdbSaved = <(int, TmdbDetails, bool)>[];
  final tmdbUnmatchedIds = <int>[];
  var tmdbCleared = false;
  var indexCleared = false;
  var tmdbProgressValue = const TmdbProgress();
  var genreFacets = <FacetValue<TmdbGenre>>[];
  var tmdbLanguageFacets = <FacetValue<String>>[];
  var people = <PersonHit>[];

  @override
  Future<TmdbInfo?> tmdbInfo(int titleId) async => tmdbData[titleId];
  @override
  Future<void> saveTmdbMatch(
    int titleId,
    TmdbDetails d, {
    bool manual = false,
  }) async {
    tmdbSaved.add((titleId, d, manual));
    // Read back like the real store would.
    tmdbData[titleId] = TmdbInfo(
      titleId: titleId,
      status: manual ? TmdbStatus.manual : TmdbStatus.matched,
      fetchedAt: DateTime.now(),
      tmdbId: d.id,
      mediaType: d.mediaType,
      overview: d.overview,
      tagline: d.tagline,
      rating: d.rating,
      voteCount: d.voteCount,
      runtime: d.runtime,
      originalLanguage: d.originalLanguage,
      releaseYear: d.year,
      posterPath: d.posterPath,
      backdropPath: d.backdropPath,
      genres: d.genres,
      cast: d.cast,
    );
  }

  @override
  Future<void> saveTmdbUnmatched(int titleId) async {
    tmdbUnmatchedIds.add(titleId);
    tmdbData[titleId] = TmdbInfo(
      titleId: titleId,
      status: TmdbStatus.unmatched,
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<List<MediaTitle>> titlesNeedingTmdb({
    int limit = 50,
    Duration retryUnmatchedAfter = const Duration(days: 30),
    TmdbQueueCursor? after,
  }) async => const [];
  @override
  Future<TmdbProgress> tmdbProgress({
    Duration retryUnmatchedAfter = const Duration(days: 30),
  }) async => tmdbProgressValue;
  @override
  Future<List<FacetValue<TmdbGenre>>> genres([
    BrowseFilter within = const BrowseFilter(),
  ]) async => genreFacets;
  @override
  Future<List<FacetValue<String>>> tmdbLanguages([
    BrowseFilter within = const BrowseFilter(),
  ]) async => tmdbLanguageFacets;
  @override
  Future<List<PersonHit>> searchPeople(String query, {int limit = 8}) async => [
    for (final p in people)
      if (p.name.toLowerCase().contains(query.toLowerCase())) p,
  ].take(limit).toList();
  @override
  Future<PersonHit?> person(int id) async {
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<void> clearTmdb() async => tmdbCleared = true;

  @override
  Stream<void> get tmdbChanges => _tmdbChanges.stream;

  /// Simulate a TMDB write (what the real repository fires per save).
  void fireTmdbChange() => _tmdbChanges.add(null);
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Future<List<Category>> categories() async => cats;
  @override
  Future<List<MediaTitle>> browse(
    BrowseFilter filter, {
    int offset = 0,
    int limit = 50,
  }) async => _page(
    _filtered(filter)..sort((a, b) => _compare(a, b, filter.sort)),
    offset,
    limit,
  );
  @override
  Future<int> countTitles([BrowseFilter filter = const BrowseFilter()]) async =>
      _filtered(filter).length;
  @override
  Future<List<MediaTitle>> search(
    String query, {
    BrowseFilter filter = const BrowseFilter(),
    int offset = 0,
    int limit = 50,
  }) async => _page(
    [
      for (final t in _filtered(filter))
        if (t.name.toLowerCase().contains(query.toLowerCase())) t,
    ],
    offset,
    limit,
  );
  @override
  Future<IndexCounts> counts() async =>
      IndexCounts(titles: titles.length, files: files.length);
  @override
  Future<List<FacetValue<int>>> years([
    BrowseFilter within = const BrowseFilter(),
  ]) async => [
    for (final y in {for (final t in _filtered(within)) ?t.year})
      FacetValue(y, _filtered(within).where((t) => t.year == y).length),
  ];
  @override
  Future<List<FacetValue<String>>> languages([
    BrowseFilter within = const BrowseFilter(),
  ]) async => const [];
  @override
  Future<List<FacetValue<int>>> qualities([
    BrowseFilter within = const BrowseFilter(),
  ]) async => const [];
  @override
  Future<MediaTitle?> title(int id) async =>
      titles.where((t) => t.id == id).firstOrNull;
  @override
  Future<List<SeasonEpisodes>> seasons(int titleId) async => seasonList;
  @override
  Future<List<MediaFile>> titleFiles(int titleId) async =>
      files.where((f) => f.titleId == titleId && f.seasonId == null).toList();
  @override
  Future<Map<int, WatchState>> watchStates(Iterable<int> fileIds) async => {
    for (final id in fileIds)
      if (watched[id] == true)
        id: WatchState(fileId: id, watched: true)
      else if (progress[id] != null)
        id: progress[id]!,
  };
  @override
  Future<void> markTitleWatched(
    int titleId, {
    int? seasonId,
    bool watched = true,
  }) async => seasonMarks.add((titleId, seasonId, watched));
  @override
  Future<void> markWatched(int fileId, {bool watched = true}) async =>
      this.watched[fileId] = watched;
  @override
  Future<List<ResumeItem>> continueWatching({int limit = 20}) async =>
      resumeItems;
  @override
  Future<void> clearIndex({bool includeWatch = false}) async =>
      indexCleared = true;

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class FakePlatform implements PlatformApi {
  final openedLocal = <String>[];
  @override
  Future<void> openLocalFile(String path, {String? mimeType}) async {
    openedLocal.add(path);
  }

  List<DownloadProgress> downloadList = [];
  final updates = StreamController<DownloadProgress>.broadcast();
  Object? downloadError;
  final calls = <String>[];

  final opened = <List<ExternalMedia>>[];
  final copied = <String>[];
  final downloads_ = <String>[];
  Object? openError;

  @override
  Future<void> openExternal(List<ExternalMedia> items) async {
    if (openError != null) throw openError!;
    opened.add(items);
  }

  final openedUrls = <Uri>[];
  Object? openUrlError;
  @override
  Future<void> openUrl(Uri url) async {
    if (openUrlError != null) throw openUrlError!;
    openedUrls.add(url);
  }

  @override
  Future<void> copyUrl(String url) async => copied.add(url);

  @override
  Future<String> enqueueDownload(
    String url,
    String filename, {
    int? fileId,
    String? directory,
  }) async {
    if (downloadError != null) throw downloadError!;
    downloads_.add(url);
    return 'd1';
  }

  @override
  Stream<DownloadProgress> get downloadUpdates => updates.stream;
  @override
  Future<List<DownloadProgress>> downloads() async => downloadList;
  @override
  Future<void> pauseDownload(String id) async => calls.add('pause:$id');
  @override
  Future<void> resumeDownload(String id) async => calls.add('resume:$id');
  @override
  Future<void> cancelDownload(String id) async => calls.add('cancel:$id');
  @override
  Future<void> removeDownload(String id, {bool deleteFile = false}) async =>
      calls.add('remove:$id:$deleteFile');

  StorageUsage usage = const StorageUsage(
    indexBytes: 23 * 1024 * 1024,
    imageCacheBytes: 41 * 1024 * 1024,
    playerCacheBytes: 2 * 1024 * 1024,
    downloadsBytes: 3 * 1024 * 1024 * 1024,
  );
  Object? usageError;

  /// When set, [storageUsage] waits for it (to see the loading state).
  Completer<void>? usageGate;
  @override
  Future<StorageUsage> storageUsage() async {
    await usageGate?.future;
    if (usageError != null) throw usageError!;
    return usage;
  }

  @override
  Future<void> clearImageCache() async {
    calls.add('clearImageCache');
    usage = StorageUsage(
      indexBytes: usage.indexBytes,
      playerCacheBytes: usage.playerCacheBytes,
      downloadsBytes: usage.downloadsBytes,
    );
  }

  @override
  Future<void> clearPlayerCache() async {
    calls.add('clearPlayerCache');
    usage = StorageUsage(
      indexBytes: usage.indexBytes,
      imageCacheBytes: usage.imageCacheBytes,
      downloadsBytes: usage.downloadsBytes,
    );
  }

  @override
  Future<int> deleteAllDownloads() async {
    calls.add('deleteAllDownloads');
    usage = StorageUsage(
      indexBytes: usage.indexBytes,
      imageCacheBytes: usage.imageCacheBytes,
      playerCacheBytes: usage.playerCacheBytes,
    );
    return 3;
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class FakeActions implements PlayerActions {
  final calls = <String>[];
  @override
  Future<void> playFile(BuildContext c, MediaFile f, MediaTitle t) async =>
      calls.add('file:${f.id}');
  @override
  Future<bool> playEpisode(
    BuildContext c,
    Repository repo,
    MediaTitle t,
    MediaFile f,
  ) async {
    calls.add('episode:${f.id}');
    return true;
  }

  @override
  Future<bool> playSeason(
    BuildContext c,
    Repository repo,
    MediaTitle t,
    int seasonId,
  ) async {
    calls.add('season:$seasonId');
    return true;
  }
}

class UpClient implements ListingClient {
  @override
  Future<String> fetch(Uri url, {required Duration timeout}) async => '';
  @override
  void close() {}
}

/// Listing client where every host is unreachable (off-BDIX).
class DownClient implements ListingClient {
  @override
  Future<String> fetch(Uri url, {required Duration timeout}) =>
      Future.error(Exception('unreachable'));
  @override
  void close() {}
}

List<Override> testOverrides(
  FakeRepository repo,
  FakePlatform platform, [
  FakeActions? actions,
  bool online = false,
  PlayerSettingsStore? playerStore,
]) => [
  playerSettingsStoreProvider.overrideWithValue(
    playerStore ?? MemoryPlayerSettingsStore(),
  ),
  if (actions != null) playerActionsProvider.overrideWithValue(actions),
  repositoryProvider.overrideWithValue(repo),
  platformApiProvider.overrideWithValue(platform),
  listingClientProvider.overrideWithValue(online ? UpClient() : DownClient()),
  crawlConfigProvider.overrideWithValue(CrawlConfig.defaults()),
  // The shell starts the real index run otherwise (network).
  indexBootstrapProvider.overrideWith((ref) async {}),
];

/// Tall viewport so lazy lists/grids build everything in tests. Narrow enough
/// to stay on the compact (bottom bar) layout.
void useTallView(WidgetTester tester) =>
    _useView(tester, const Size(600, 1800));

/// A phone in portrait.
void usePhoneView(WidgetTester tester) =>
    _useView(tester, const Size(400, 800));

void _useView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Theme settings that give exactly [p] (tests pick a look, not a choice).
ThemeSettings themeFor(AppPalette p) =>
    ThemeSettings(choice: p.dark ? ThemeChoice.dark : ThemeChoice.light);
