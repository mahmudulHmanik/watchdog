import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/adaptive_panel.dart';
import 'package:watchdog/core/ui/hover_frame.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/home/home_filter.dart';

/// Selection value while a kind chip is on: neither "All" nor a category.
const _noRow = -1;

/// The searchable category list; picking one selects its Home chip.
Future<void> showCategorySheet(BuildContext context, WidgetRef ref) async {
  final cats = [...?ref.read(categoriesProvider).value]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final selected = ref.read(homeKindProvider) == null
      ? ref.read(selectedCategoryProvider)
      : _noRow;
  // One widget for every build: the sheet's route asks for it again on each
  // frame of the soft keyboard's animation, and the list is not rebuilt.
  final sheet = CategorySheet(categories: cats, selected: selected);
  final pick = await showAdaptivePanel<(int?,)>(
    context,
    isScrollControlled: true,
    builder: (_) => sheet,
  );
  if (pick != null && context.mounted) pickHomeChip(ref, categoryId: pick.$1);
}

/// Searchable, scrollable list: "All" first, then categories (A-Z) with
/// title counts. Pops `(id,)` (null id = All); dismiss pops null.
class CategorySheet extends StatefulWidget {
  const CategorySheet({
    super.key,
    required this.categories,
    required this.selected,
  });
  final List<Category> categories;
  final int? selected;

  @override
  State<CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<CategorySheet> {
  String _q = '';

  /// "All" (null) and the categories matching the search.
  List<Category?> get _matches {
    final q = _q.trim().toLowerCase();
    return [
      if (q.isEmpty || 'all'.contains(q)) null,
      for (final c in widget.categories)
        if (q.isEmpty || c.name.toLowerCase().contains(q)) c,
    ];
  }

  void _pick(int? id) => Navigator.pop(context, (id,));

  @override
  Widget build(BuildContext context) {
    final items = _matches;
    final h = MediaQuery.sizeOf(context).height;
    return _AboveKeyboard(
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: h * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  key: const Key('category-search'),
                  // With a keyboard: type at once, Enter takes the first match.
                  autofocus: isPointer(context),
                  onChanged: (v) => setState(() => _q = v),
                  onSubmitted: (_) {
                    final found = _matches;
                    if (found.isNotEmpty) _pick(found.first?.id);
                  },
                  decoration: const InputDecoration(
                    hintText: 'Search categories',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                ),
              ),
              Flexible(
                child: items.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No matching category'),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final c = items[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: _CategoryRow(
                              key: Key('category-${c?.id ?? 'all'}'),
                              category: c,
                              selected: c?.id == widget.selected,
                              onTap: () => _pick(c?.id),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lifts [child] above the soft keyboard. Only this follows the keyboard's
/// animation: [child] is the same widget on each of its frames.
class _AboveKeyboard extends StatelessWidget {
  const _AboveKeyboard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
  });

  /// Null is "All".
  final Category? category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = category;
    return MergeSemantics(
      child: HoverFrame(
        onTap: onTap,
        builder: (context, hovered, focused) => Semantics(
          selected: selected,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: selected
                ? t.selected()
                : BoxDecoration(
                    color: hovered ? t.hi : null,
                    borderRadius: t.radius(),
                    // As wide as the selected border, so rows never shift.
                    border: Border.all(
                      color: focused ? t.accent : Colors.transparent,
                    ),
                  ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c?.name ?? 'All',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? t.accent : null,
                    ),
                  ),
                ),
                if (c != null)
                  Text(
                    '${c.titleCount}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.check, size: 18, color: t.accent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
