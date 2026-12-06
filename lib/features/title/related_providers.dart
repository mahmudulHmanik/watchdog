/// "More like this": titles of the same kind from about the same years that
/// share genres with the open one. Composed from `Repository.browse` and
/// `countTitles` only.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';

import 'tmdb_title_providers.dart';

/// Most titles shown.
const relatedMax = 24;

/// Titles read per pool (one pool per genre, or one for the category).
const relatedPool = 40;

/// Genres of the open title that get a pool of their own.
const relatedGenres = 3;

/// Candidates must be within this many years of the open title.
const relatedYears = 5;

/// A stable 32-bit mix of two ints (no per-run randomness, unlike
/// `Object.hash` on some platforms): the same title always gets the same
/// "random" choices.
int mix32(int a, int b) {
  var h = (a * 0x9E3779B1 + b * 0x85EBCA6B + 0x27D4EB2F) & 0xFFFFFFFF;
  h ^= h >> 15;
  h = (h * 0x2C1B3C6D) & 0xFFFFFFFF;
  h ^= h >> 12;
  h = (h * 0x297A2D39) & 0xFFFFFFFF;
  h ^= h >> 15;
  return h;
}

/// Where a pool of [total] titles starts so that [window] of them are read:
/// seeded, so the page shows the same ones every time, and never past the end.
int relatedOffset(int seed, int total, {int window = relatedPool}) =>
    total <= window ? 0 : seed % (total - window + 1);

/// Picks the titles to show from [pools] (one list per genre of [self], or
/// one list for its category). Pure.
///
/// - [self] and duplicates are dropped; the year must be within
///   [relatedYears] of [self]'s (when it has one).
/// - Ranked by shared genres (the number of pools a title is in), then by
///   year distance, then by a seeded tie-break ([seed], default from the id),
///   at most [max].
List<MediaTitle> rankRelated(
  MediaTitle self,
  List<List<MediaTitle>> pools, {
  int? seed,
  int max = relatedMax,
}) {
  final s = seed ?? mix32(self.id, 0);
  final shared = <int, int>{};
  final byId = <int, MediaTitle>{};
  for (final pool in pools) {
    final seen = <int>{};
    for (final t in pool) {
      if (t.id == self.id || !seen.add(t.id)) continue;
      final y = self.year;
      if (y != null && (t.year == null || (t.year! - y).abs() > relatedYears)) {
        continue;
      }
      byId[t.id] = t;
      shared[t.id] = (shared[t.id] ?? 0) + 1;
    }
  }
  int distance(MediaTitle t) =>
      self.year == null || t.year == null ? 0 : (t.year! - self.year!).abs();
  final out = byId.values.toList()
    ..sort((a, b) {
      final c = shared[b.id]!.compareTo(shared[a.id]!);
      if (c != 0) return c;
      final y = distance(a).compareTo(distance(b));
      if (y != 0) return y;
      final r = mix32(s, a.id).compareTo(mix32(s, b.id));
      return r != 0 ? r : a.id.compareTo(b.id);
    });
  return out.take(max).toList();
}

/// The related titles of one title. Deterministic for a given library: the
/// same pools are read at offsets seeded by the title id.
final relatedTitlesProvider = FutureProvider.autoDispose
    .family<List<MediaTitle>, int>((ref, id) async {
      final repo = ref.watch(repositoryProvider);
      final self = await repo.title(id);
      if (self == null) return const [];
      var genres = <int>[];
      try {
        final info = await ref.watch(tmdbInfoProvider(id).future);
        if (info != null && info.status != TmdbStatus.unmatched) {
          genres = [for (final g in info.genres) g.id];
        }
      } catch (_) {
        // No TMDB data: the category stands in.
      }
      genres = genres.take(relatedGenres).toList();
      final y = self.year;
      final years = y == null
          ? const <YearRange>[]
          : [YearRange(from: y - relatedYears, to: y + relatedYears)];
      final seed = mix32(self.id, 0);
      // One pool per genre; the category when TMDB has nothing to say.
      final filters = [
        if (genres.isEmpty)
          BrowseFilter(
            kind: self.kind,
            categoryId: self.categoryId,
            yearRanges: years,
          )
        else
          for (final g in genres)
            BrowseFilter(kind: self.kind, genreIds: {g}, yearRanges: years),
      ];
      Future<List<MediaTitle>> pool(BrowseFilter f, int salt) async {
        final total = await repo.countTitles(f);
        if (total <= 0) return const [];
        return repo.browse(
          f,
          offset: relatedOffset(mix32(seed, salt), total),
          limit: relatedPool,
        );
      }

      final pools = await Future.wait([
        for (final (i, f) in filters.indexed) pool(f, i),
      ]);
      return rankRelated(self, pools, seed: seed);
    });
