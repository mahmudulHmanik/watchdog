import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';

/// Kind chip selected on Home (Movies, Series); null = none.
class HomeKind extends Notifier<TitleKind?> {
  @override
  TitleKind? build() => null;
  void set(TitleKind? kind) => state = kind;
}

final homeKindProvider = NotifierProvider<HomeKind, TitleKind?>(HomeKind.new);

/// Selects a Home chip: a category, a kind, or (neither) "All". Picking one
/// clears the other, so use this instead of setting the providers.
void pickHomeChip(WidgetRef ref, {int? categoryId, TitleKind? kind}) {
  assert(categoryId == null || kind == null, 'one chip at a time');
  ref.read(selectedCategoryProvider.notifier).set(categoryId);
  ref.read(homeKindProvider.notifier).set(kind);
}
