/// The search box and what its two homes share: the text, the query the results
/// are for, and how one becomes the other. Compact windows show the box above
/// the Search results, wider ones in the shell's top bar (`TopSearch`); only one
/// is mounted per chrome, and a resize hands it the text, cursor and focus.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import '../search_providers.dart';
import '../search_query.dart';

/// Quiet time before typed text changes the results.
const searchDebounce = Duration(milliseconds: 250);

/// A pushed page covers the tabs.
bool _overPage(ShellNav shell) => shell.content.currentState?.canPop() ?? false;

/// The query the Search results are for: [searchQueryProvider] once typing has
/// paused, or at once on Enter.
class SearchResultsQuery extends Notifier<String> {
  Timer? _timer;

  @override
  String build() {
    ref.onDispose(() => _timer?.cancel());
    return ref.read(searchQueryProvider).trim();
  }

  /// Applies [text] after [searchDebounce]. With [reveal] the Search tab then
  /// comes up, unless the user has opened a page or another tab meanwhile.
  void typed(String text, {bool reveal = false}) {
    _timer?.cancel();
    final tab = ref.read(navIndexProvider);
    _timer = Timer(searchDebounce, () {
      apply(text);
      if (reveal &&
          state.isNotEmpty &&
          ref.read(navIndexProvider) == tab &&
          !_overPage(ref.read(shellNavProvider))) {
        ref.read(navIndexProvider.notifier).go(tabSearch);
      }
    });
  }

  void apply(String text) {
    _timer?.cancel();
    state = text.trim();
  }
}

final searchResultsQueryProvider = NotifierProvider<SearchResultsQuery, String>(
  SearchResultsQuery.new,
);

/// The text and cursor of the box. At the tabs it is [searchQueryProvider].
/// Over a pushed page what is typed is a draft: it reaches the results only
/// through Enter, and is dropped when the pages are left.
final searchTextProvider = Provider<TextEditingController>((ref) {
  final text = TextEditingController(text: ref.read(searchQueryProvider));
  void show(String query) {
    if (text.text == query) return;
    text.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
  }

  ref.listen(searchQueryProvider, (_, query) => show(query));
  final route = ref.watch(shellNavProvider).route;
  void changed() {
    if (!route.value.canPop) show(ref.read(searchQueryProvider));
  }

  route.addListener(changed);
  ref.onDispose(() {
    route.removeListener(changed);
    text.dispose();
  });
  return text;
});

/// Enter: the results for [text], now, on the Search tab with no page over it.
void submitSearch(WidgetRef ref, String text) {
  ref.read(searchQueryProvider.notifier).set(text);
  ref.read(searchResultsQueryProvider.notifier).apply(text);
  ref.read(shellNavProvider).goTab(tabSearch);
}

/// An actor was picked: the text is cleared and their titles are shown.
void showPersonTitles(WidgetRef ref, PersonHit person) {
  ref.read(searchTextProvider).clear();
  submitSearch(ref, '');
  final filter = ref.read(searchFilterProvider);
  ref
      .read(searchFilterProvider.notifier)
      .set(filter.copyWith(personId: person.id));
}

/// Set while a focused box is being taken down, for the box that replaces it.
class _Handoff {
  bool wanted = false;
}

final _handoffProvider = Provider((ref) => _Handoff());

/// Narrowest top bar box that still has room for the icon and the key hint.
const _roomy = 220.0;

/// The search field (key `search-field`). Enter searches; Esc clears, then
/// unfocuses; it takes the focus when [searchFocusProvider] asks.
class SearchField extends ConsumerStatefulWidget {
  const SearchField({
    super.key,
    this.topBar = false,
    this.focusNode,
    this.onKey,
    this.onUsed,
  });

  /// The dense box of the top bar: typing at the tabs brings up Search, and a
  /// tap elsewhere gives up the focus.
  final bool topBar;
  final FocusNode? focusNode;

  /// First refusal on keys (the suggestion list).
  final KeyEventResult Function(KeyEvent e)? onKey;

  /// The user typed, tapped or asked for the box: a closed list may come back.
  final VoidCallback? onUsed;

  @override
  ConsumerState<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<SearchField> {
  FocusNode? _own;
  FocusNode get _focus =>
      widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'search'));
  late final _Handoff _handoff;

  @override
  void initState() {
    super.initState();
    _handoff = ref.read(_handoffProvider);
    WidgetsBinding.instance.addPostFrameCallback(_takeOver);
  }

  /// Takes the focus from the box this one has just replaced.
  void _takeOver(Duration _) {
    if (!mounted || !_handoff.wanted) return;
    _handoff.wanted = false;
    // The compact box can be mounted out of sight.
    if (!widget.topBar &&
        (ref.read(navIndexProvider) != tabSearch ||
            _overPage(ref.read(shellNavProvider)))) {
      return;
    }
    _focus.requestFocus();
  }

  @override
  void deactivate() {
    if (_focus.hasFocus) {
      final handoff = _handoff..wanted = true;
      // Only a box mounted in this same frame may take it.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scheduleMicrotask(() => handoff.wanted = false),
      );
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _edited(String text) {
    widget.onUsed?.call();
    // Over a page this is a draft (see [searchTextProvider]).
    if (_overPage(ref.read(shellNavProvider))) return;
    ref.read(searchQueryProvider.notifier).set(text);
    ref
        .read(searchResultsQueryProvider.notifier)
        .typed(text, reveal: widget.topBar);
  }

  void _clear() {
    ref.read(searchTextProvider).clear();
    _edited('');
  }

  void _submit() {
    final text = ref.read(searchTextProvider).text;
    _focus.unfocus();
    submitSearch(ref, text);
  }

  /// "/" or Ctrl+K: the old text is selected, so typing replaces it.
  void _requested() {
    widget.onUsed?.call();
    _focus.requestFocus();
    final text = ref.read(searchTextProvider);
    text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.text.length,
    );
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    if (e is KeyUpEvent ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed ||
        keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    // While an input method composes, the keys are its own.
    final composing = ref.read(searchTextProvider).value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final first = widget.onKey?.call(e) ?? KeyEventResult.ignored;
    if (first != KeyEventResult.ignored) return first;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (e is! KeyRepeatEvent) _submit();
    } else if (k == LogicalKeyboardKey.escape) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      if (ref.read(searchTextProvider).text.isEmpty) {
        _focus.unfocus();
      } else {
        _clear();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(searchFocusProvider, (_, _) => _requested());
    final text = ref.watch(searchTextProvider);
    final actors =
        widget.topBar && (ref.watch(tmdbHasDataProvider).value ?? false);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _key,
      child: LayoutBuilder(
        builder: (context, constraints) => ListenableBuilder(
          listenable: Listenable.merge([text, _focus]),
          builder: (context, _) => TextField(
            key: const Key('search-field'),
            controller: text,
            focusNode: _focus,
            // A box that replaces another keeps its cursor.
            selectAllOnFocus: false,
            textInputAction: TextInputAction.search,
            onChanged: _edited,
            onTap: widget.onUsed,
            onSubmitted: (_) => _submit(),
            onTapOutside: widget.topBar ? (_) => _focus.unfocus() : null,
            style: widget.topBar ? const TextStyle(fontSize: 14) : null,
            decoration: widget.topBar
                ? _barDecoration(
                    context,
                    text.text,
                    constraints.maxWidth >= _roomy,
                    actors,
                  )
                : InputDecoration(
                    hintText: 'Search',
                    suffixIcon: text.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close),
                            onPressed: _clear,
                          ),
                  ),
          ),
        ),
      ),
    );
  }

  InputDecoration _barDecoration(
    BuildContext context,
    String text,
    bool roomy,
    bool actors,
  ) {
    const icon = BoxConstraints(minWidth: 36, minHeight: 36);
    final t = context.tokens;
    Widget? suffix;
    if (text.isNotEmpty) {
      suffix = IconButton(
        tooltip: 'Clear',
        iconSize: 18,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: t.radius(8)),
        ),
        icon: const Icon(Icons.close),
        onPressed: () {
          _clear();
          _focus.requestFocus();
        },
      );
    } else if (roomy && !_focus.hasFocus && isPointer(context)) {
      // The key that gets here.
      suffix = ExcludeSemantics(
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: t.plain(r: 4),
            child: Text(
              '/',
              style: TextStyle(fontSize: 12, color: t.palette.muted),
            ),
          ),
        ),
      );
    }
    return InputDecoration(
      isDense: true,
      hintText: actors ? 'Search titles, actors' : 'Search titles',
      hintMaxLines: 1,
      hintStyle: TextStyle(
        color: t.palette.muted,
        overflow: TextOverflow.ellipsis,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      prefixIcon: roomy
          ? Icon(Icons.search, size: 18, color: t.palette.muted)
          : null,
      prefixIconConstraints: icon,
      suffixIcon: suffix,
      suffixIconConstraints: icon,
    );
  }
}
