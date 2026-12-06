import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/title_tile.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import '../search_providers.dart';
import '../search_suggestions.dart';
import 'people_strip.dart';
import 'search_field.dart';
import 'tmdb_labels.dart';

/// Narrowest suggestion list, window permitting: it grows past a narrow box.
const _listMin = 480.0;

/// One line of the list: what it is, and what picking it does.
typedef _Item = ({String id, VoidCallback pick});

/// Search box of the wide layouts' top bar, with suggestions under it. At the
/// tabs the results follow the typing; over a pushed page only the suggestions
/// do, until Enter or a pick leaves it.
///
/// Up and Down choose a line, Enter takes it (the first one searches for the
/// text), Esc closes the list, then clears, then unfocuses.
class TopSearch extends ConsumerStatefulWidget {
  const TopSearch({super.key});

  @override
  ConsumerState<TopSearch> createState() => _TopSearchState();
}

class _TopSearchState extends ConsumerState<TopSearch> {
  final _focus = FocusNode(debugLabel: 'top-search');
  final _portal = OverlayPortalController()..show();
  late final TextEditingController _text;
  late final ShellNav _shell;
  String _seen = '';

  /// Closed by Esc or by navigating, until the user types or comes back.
  bool _dismissed = false;

  /// The chosen line; null is the first one, "search for the text".
  String? _chosen;

  /// What was last found, shown while the next text is being looked up.
  SearchSuggestions? _found;
  List<_Item> _items = const [];
  final _spots = <String, GlobalKey>{};

  bool get _open =>
      _focus.hasFocus && !_dismissed && _text.text.trim().isNotEmpty;

  int get _at => math.max(0, _items.indexWhere((i) => i.id == _chosen));

  @override
  void initState() {
    super.initState();
    _text = ref.read(searchTextProvider)..addListener(_textChanged);
    _seen = _text.text;
    _shell = ref.read(shellNavProvider)..route.addListener(_dismiss);
    _focus.addListener(_focusChanged);
  }

  @override
  void dispose() {
    _text.removeListener(_textChanged);
    _shell.route.removeListener(_dismiss);
    if (_shell.chromeBack == _dismiss) _shell.chromeBack = null;
    _focus
      ..removeListener(_focusChanged)
      ..dispose();
    super.dispose();
  }

  void _textChanged() {
    if (_text.text == _seen) return;
    setState(() {
      _seen = _text.text;
      _chosen = null;
    });
  }

  void _focusChanged() => setState(() {
    if (_focus.hasFocus) _dismissed = false;
    _chosen = null;
  });

  void _dismiss() {
    if (!_dismissed) setState(() => _dismissed = true);
  }

  void _reopen() {
    if (_dismissed) setState(() => _dismissed = false);
  }

  void _step(int by) {
    final next = (_at + by) % _items.length;
    setState(() => _chosen = next == 0 ? null : _items[next].id);
    final id = _items[next].id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final line = _spots[id]?.currentContext;
      if (line == null || !line.mounted) return;
      // Only as far as needed to show the line.
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        unawaited(Scrollable.ensureVisible(line, alignmentPolicy: policy));
      }
    });
  }

  KeyEventResult _key(KeyEvent e) {
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      if (_text.text.trim().isEmpty) return KeyEventResult.ignored;
      if (_open) {
        _step(k == LogicalKeyboardKey.arrowDown ? 1 : -1);
      } else {
        setState(() => _dismissed = false);
      }
      return KeyEventResult.handled;
    }
    if (!_open) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.escape) {
      if (e is! KeyRepeatEvent) _dismiss();
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter) &&
        _at > 0) {
      if (e is! KeyRepeatEvent) _items[_at].pick();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored; // the field's own Enter searches
  }

  void _leave() {
    _dismiss();
    _focus.unfocus();
  }

  void _search() {
    _leave();
    submitSearch(ref, _text.text);
  }

  void _openTitle(MediaTitle t) {
    _leave();
    openTitle(_shell.content.currentState?.context ?? context, t);
  }

  void _openPerson(PersonHit p) {
    _leave();
    showPersonTitles(ref, p);
  }

  @override
  Widget build(BuildContext context) {
    // Leaving for another tab by key closes the list.
    ref.listen(navIndexProvider, (_, tab) {
      if (tab != tabSearch) _dismiss();
    });
    final open = _open;
    final query = _text.text.trim();
    var loading = false, failed = false;
    var filters = 0;
    if (open) {
      final async = ref.watch(searchSuggestionsProvider(query));
      final short = query.length < suggestionMinChars;
      if (short) {
        _found = null;
      } else if (async.value != null) {
        _found = async.value;
      }
      loading = !short && _found == null && !async.hasError;
      failed = _found == null && async.hasError;
      final f = ref.watch(searchFilterProvider);
      filters = f.activeCount + (f.kind == null ? 0 : 1);
    } else {
      _found = null;
      _spots.clear();
    }
    final found = _found;
    final items = _items = [
      (id: '', pick: _search),
      for (final t in found?.titles ?? const <MediaTitle>[])
        (id: 't${t.id}', pick: () => _openTitle(t)),
      for (final p in found?.people ?? const <PersonHit>[])
        (id: 'p${p.id}', pick: () => _openPerson(p)),
    ];
    final at = _at;
    // Touch back closes the list before it leaves anything: this stops the pop,
    // and the shell's back handler then calls [_dismiss] instead of leaving.
    _shell.chromeBack = open ? _dismiss : null;
    // Built here, not in the overlay's builder: OverlayPortal asks that again
    // on every change of the window's insets (the soft keyboard animating),
    // and the same widget is not rebuilt.
    final suggestions = !open
        ? null
        : TextFieldTapRegion(
            // A tap in the list is not a tap outside the field.
            child: _List(
              query: query,
              found: found,
              filters: filters,
              loading: loading,
              failed: failed,
              items: items,
              chosen: at,
              spot: (id) => _spots.putIfAbsent(id, GlobalKey.new),
            ),
          );
    return PopScope(
      canPop: !open,
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: (context, info) {
          if (suggestions == null) return const SizedBox.shrink();
          // The window's own text size: the bar above clamps it.
          final scaler = MediaQueryData.fromView(View.of(context)).textScaler;
          final box = MatrixUtils.transformPoint(
            info.childPaintTransform,
            Offset.zero,
          );
          final room = info.overlaySize;
          final width = math.min(
            math.max(info.childSize.width, _listMin),
            room.width - 16,
          );
          final double rightmost = math.max(8, room.width - 8 - width);
          final left = (box.dx + (info.childSize.width - width) / 2).clamp(
            8.0,
            rightmost,
          );
          final top = box.dy + info.childSize.height + 4;
          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                width: width,
                child: _AboveKeyboard(
                  below: top,
                  room: room.height,
                  textScaler: scaler,
                  child: suggestions,
                ),
              ),
            ],
          );
        },
        child: SearchField(
          topBar: true,
          focusNode: _focus,
          onKey: _key,
          onUsed: _reopen,
        ),
      ),
    );
  }
}

/// Gives [child] the room between [below] and the soft keyboard (or the foot of
/// the [room] high overlay), and the window's text size.
class _AboveKeyboard extends StatelessWidget {
  const _AboveKeyboard({
    required this.below,
    required this.room,
    required this.textScaler,
    required this.child,
  });
  final double below, room;
  final TextScaler textScaler;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.max(96.0, room - media.viewInsets.bottom - below - 8),
      ),
      child: MediaQuery(
        data: media.copyWith(textScaler: textScaler),
        child: child,
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({
    required this.query,
    required this.found,
    required this.filters,
    required this.loading,
    required this.failed,
    required this.items,
    required this.chosen,
    required this.spot,
  });
  final String query;
  final SearchSuggestions? found;
  final int filters, chosen;
  final bool loading, failed;

  /// The lines in order: search, the titles of [found], then its people.
  final List<_Item> items;
  final Key Function(String id) spot;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final titles = found?.titles ?? const <MediaTitle>[];
    final people = found?.people ?? const <PersonHit>[];
    var line = 0;
    Widget row({
      required Key key,
      required Widget leading,
      required Widget title,
      String? detail,
    }) {
      final i = line++;
      return KeyedSubtree(
        key: spot(items[i].id),
        child: _Line(
          key: key,
          selected: i == chosen,
          onTap: items[i].pick,
          leading: leading,
          title: title,
          detail: detail,
        ),
      );
    }

    Widget note(String text, {Key? key, IconData? icon}) => Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: t.palette.muted),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: t.palette.muted),
            ),
          ),
        ],
      ),
    );

    return Material(
      key: const Key('suggestions'),
      color: t.palette.card,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: t.radius(12),
        side: BorderSide(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Suggestions',
        // A dozen lines at most, so built whole: the arrow keys reach any.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(
                key: const Key('suggest-search'),
                leading: Icon(Icons.search, size: 20, color: t.palette.muted),
                title: Text(
                  'Search for "$query"',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              if (filters > 0)
                note(
                  filters == 1
                      ? '1 search filter applies to the titles'
                      : '$filters search filters apply to the titles',
                  key: const Key('suggest-filtered'),
                  icon: Icons.filter_list,
                ),
              for (final m in titles)
                row(
                  key: Key('suggest-title-${m.id}'),
                  leading: Poster(m.bestPosterUrl, width: 32, height: 48),
                  title: highlighted(
                    context,
                    m.name,
                    query,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  detail: [
                    switch (m.kind) {
                      TitleKind.series => 'TV Series',
                      TitleKind.movie => 'Movie',
                      TitleKind.event => 'Event',
                    },
                    if (m.year != null) '${m.year}',
                    ?m.language,
                  ].join(' · '),
                ),
              if (people.isNotEmpty) note('Actors'),
              for (final p in people)
                row(
                  key: Key('suggest-person-${p.id}'),
                  leading: ExcludeSemantics(child: PersonAvatar(p, size: 32)),
                  title: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  detail: titleCountLabel(p.titleCount),
                ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.fromLTRB(10, 6, 10, 6),
                  child: LinearProgressIndicator(minHeight: 2),
                )
              else if (failed)
                note('Suggestions are not available.')
              else if (found != null && found!.isEmpty)
                note('No suggestions.'),
            ],
          ),
        ),
      ),
    );
  }
}

/// A suggestion: pointed at it lights up, chosen by key it is marked like any
/// selection. It never takes the focus from the field.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.title,
    this.detail,
  });
  final bool selected;
  final VoidCallback onTap;
  final Widget leading, title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          canRequestFocus: false,
          borderRadius: t.radius(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            // The border is always there, so choosing never moves the text.
            decoration: selected
                ? t.selected(r: 8)
                : BoxDecoration(border: Border.all(color: Colors.transparent)),
            child: Row(
              children: [
                SizedBox(width: 32, child: Center(child: leading)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      if (detail != null)
                        Text(
                          detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: t.palette.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
