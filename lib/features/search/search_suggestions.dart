/// Type-ahead data for the search box. Logic only: titles and actors for the
/// text typed so far, answered the same way the Search screen answers it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../data/search/query.dart' show normalize;
import '../browse/browse_providers.dart' show revisionProvider;
import 'search_providers.dart';

const suggestionTitleLimit = 8;
const suggestionPeopleLimit = 4;

/// Shortest query (after [normalize]) that is looked up. One character
/// matches most of the library and ranks nothing useful.
const suggestionMinChars = 2;

/// Quiet time before a query reaches the database; tests override it.
final suggestionDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 150),
);

class SearchSuggestions {
  const SearchSuggestions({this.titles = const [], this.people = const []});

  /// Best match first, at most [suggestionTitleLimit].
  final List<MediaTitle> titles;

  /// Actors by name, at most [suggestionPeopleLimit]; empty without TMDB data.
  final List<PersonHit> people;

  bool get isEmpty => titles.isEmpty && people.isEmpty;
}

/// Suggestions for one query text.
///
/// Titles are the first rows of the Search screen's result list for the same
/// text, so [searchFilterProvider] applies to them. Actors ignore the filter,
/// like the actor strip. Blank and one-character queries answer at once
/// without touching the repository.
final searchSuggestionsProvider = FutureProvider.autoDispose
    .family<SearchSuggestions, String>((ref, query) {
      final q = query.trim();
      if (normalize(q).length < suggestionMinChars) {
        return const SearchSuggestions();
      }
      return _suggest(ref, q);
    });

Future<SearchSuggestions> _suggest(Ref ref, String q) async {
  // Set when a newer build or the closing of the box makes this one useless.
  // (`ref.mounted` stays true between an invalidation and the rebuild.)
  var superseded = false;
  ref.onDispose(() => superseded = true);

  // All dependencies are watched before the first await.
  ref.watch(revisionProvider);
  final filter = ref.watch(searchFilterProvider);
  final repo = ref.watch(repositoryProvider);
  // False until known, so titles never wait for it (nor for its retries after
  // an error). Rebuilds only when the answer flips: the first TMDB match
  // arrives, or the data is cleared.
  final withPeople = ref.watch(
    tmdbHasDataProvider.select((v) => v.value ?? false),
  );

  const dropped = SearchSuggestions(); // never shown: Riverpod discards it
  await _quiet(ref, ref.watch(suggestionDebounceProvider));
  if (superseded) return dropped;
  final titles = await repo.search(
    q,
    filter: filter,
    limit: suggestionTitleLimit,
  );
  if (superseded) return dropped;
  final people = withPeople
      ? await repo.searchPeople(q, limit: suggestionPeopleLimit)
      : const <PersonHit>[];
  return SearchSuggestions(titles: titles, people: people);
}

/// Completes after [wait], or at once when this build is superseded, leaving no
/// timer behind.
Future<void> _quiet(Ref ref, Duration wait) {
  final done = Completer<void>();
  final timer = Timer(wait, () {
    if (!done.isCompleted) done.complete();
  });
  ref.onDispose(() {
    timer.cancel();
    if (!done.isCompleted) done.complete();
  });
  return done.future;
}
