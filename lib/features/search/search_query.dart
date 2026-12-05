import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The search text, shared by the Search tab and the top bar's box.
class SearchQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String query) => state = query;
}

final searchQueryProvider = NotifierProvider<SearchQuery, String>(
  SearchQuery.new,
);

/// Ticks each time someone asks for the search box to take focus; the mounted
/// box listens.
class SearchFocus extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state++;
}

final searchFocusProvider = NotifierProvider<SearchFocus, int>(SearchFocus.new);
