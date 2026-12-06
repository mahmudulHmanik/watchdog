/// The keyboard shortcut overlay (`?` or F1).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/adaptive_panel.dart';

typedef _Row = ({List<String> keys, String does});

const _sections = <(String, List<_Row>)>[
  (
    'Everywhere',
    [
      (keys: ['/', 'Ctrl+K'], does: 'Search'),
      (keys: ['Ctrl+1 to 4'], does: 'Home, Search, Downloads, Settings'),
      (keys: ['Ctrl+B'], does: 'Collapse or open the guide'),
      (keys: ['F5', 'Ctrl+R'], does: 'Refresh'),
      (keys: ['Alt+Left', 'Esc', 'Mouse back'], does: 'Back'),
      (keys: ['?', 'F1'], does: 'Keyboard shortcuts'),
    ],
  ),
  (
    'Search box',
    [
      (keys: ['Up', 'Down'], does: 'Pick a suggestion'),
      (keys: ['Enter'], does: 'Search'),
      (keys: ['Esc'], does: 'Close or clear'),
    ],
  ),
  (
    'Grids and lists',
    [
      (keys: ['Tab', 'Arrows'], does: 'Move'),
      (keys: ['Enter'], does: 'Open'),
      (keys: ['Shift+Enter'], does: 'Play or resume'),
      (keys: ['Menu', 'Shift+F10'], does: 'Actions'),
    ],
  ),
  (
    'Player',
    [
      (keys: ['K'], does: 'Play or pause'),
      (keys: ['J', 'L'], does: 'Back or forward 10 s'),
      (keys: ['M'], does: 'Mute'),
      (keys: ['F'], does: 'Fullscreen'),
      (keys: ['T'], does: 'Theater mode (wide windows)'),
      (keys: ['Shift+N', 'Shift+P'], does: 'Next or previous episode'),
      (keys: ['0-9'], does: 'Jump to that tenth of the video'),
      (keys: ['<', '>'], does: 'Slower or faster'),
      (keys: ['C'], does: 'Subtitles on or off'),
      (keys: ['Space'], does: 'Play or pause (page or video focused)'),
      (
        keys: ['Left', 'Right'],
        does: 'Back or forward 5 s (page or video focused)',
      ),
      (keys: ['Up', 'Down'], does: 'Volume (page or video focused)'),
      (keys: ['Esc'], does: 'Leave fullscreen, then close'),
    ],
  ),
];

Future<void> showShortcutHelp(BuildContext context) => showAdaptivePanel<void>(
  context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const ShortcutHelp(),
);

class ShortcutHelp extends StatelessWidget {
  const ShortcutHelp({super.key});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    void close() => unawaited(Navigator.of(context).maybePop());
    // Section titles and rows, flattened for the lazy list.
    final items = <Object>[
      for (final (title, rows) in _sections) ...[title, ...rows],
    ];
    return CallbackShortcuts(
      bindings: {
        const CharacterActivator('?'): close,
        const SingleActivator(LogicalKeyboardKey.f1): close,
      },
      child: Focus(
        autofocus: true,
        child: SafeArea(
          key: const Key('shortcut-help'),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Keyboard shortcuts',
                            style: th.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: close,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: items.length,
                    itemBuilder: (_, i) => switch (items[i]) {
                      final _Row row => _Line(row),
                      final title => Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 4),
                        child: Text(
                          '$title',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: context.tokens.accent,
                          ),
                        ),
                      ),
                    },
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

class _Line extends StatelessWidget {
  const _Line(this.row);
  final _Row row;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final k in row.keys)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: t.plain(r: 6, color: t.palette.bg),
                      child: Text(k, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Text(row.does, style: const TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }
}
