import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/page_scaffold.dart';

/// Widest content column on wide windows; phones use the full width.
const _maxContentWidth = 680.0;

/// Keeps confirmations from stretching across a wide window.
const settingsDialogSize = BoxConstraints(minWidth: 280, maxWidth: 560);

/// A settings page: an app bar on compact windows and a heading row on wider
/// ones, over a centred, capped column.
class SettingsPageScaffold extends StatefulWidget {
  const SettingsPageScaffold({
    super.key,
    required this.title,
    required this.children,
  });
  final String title;
  final List<Widget> children;

  @override
  State<SettingsPageScaffold> createState() => _SettingsPageScaffoldState();
}

class _SettingsPageScaffoldState extends State<SettingsPageScaffold> {
  /// The page around the list differs per chrome (app bar or heading row); the
  /// key keeps the list (scroll, focus, an open confirmation) across that.
  final _list = GlobalKey();

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: widget.title,
    // With the inset below: the heading lines up with the capped column.
    maxWidth: Dim.prose,
    body: LayoutBuilder(
      key: _list,
      builder: (context, c) {
        final safe = MediaQuery.paddingOf(context);
        final compact = chromeOf(context) == Chrome.compact;
        final centred = (c.maxWidth - _maxContentWidth) / 2;
        final inset = compact
            ? 0.0
            : PosterGridSpec.of(c.maxWidth, TextScaler.noScaling).padding +
                  math.max(0.0, (c.maxWidth - Dim.prose) / 2);
        // Never null: a list that changes between no padding and padding
        // remounts its rows and drops their open dialogs.
        return ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? math.max(16 + safe.left, centred) : inset,
            compact ? 16 : 4,
            compact ? math.max(16 + safe.right, centred) : inset,
            24 + safe.bottom,
          ),
          children: widget.children,
        );
      },
    ),
  );
}

/// Titled block of a settings page. Bordered blocks are a card holding rows
/// (ListTiles, switches) separated by hairlines; free-form content brings its
/// own padding.
class SettingsBlock extends StatelessWidget {
  const SettingsBlock({
    super.key,
    required this.title,
    required this.children,
    this.bordered = true,
    this.dividers = true,
  });
  final String title;
  final List<Widget> children;
  final bool bordered;
  final bool dividers;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final body = <Widget>[
      for (var i = 0; i < children.length; i++) ...[
        if (dividers && i > 0) Divider(height: 1, color: t.border),
        children[i],
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                color: muted,
              ),
            ),
          ),
          if (bordered)
            // Material (not a colored DecoratedBox) so row ink stays visible.
            Material(
              color: t.palette.card,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: t.radius(),
                side: BorderSide(color: t.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: body,
            ),
        ],
      ),
    );
  }
}

/// Padding for free-form content inside a bordered [SettingsBlock].
const settingsPad = EdgeInsets.all(14);

/// Draws a 2 px accent border over [child] while the keyboard is on it (or on
/// something inside it).
class SettingsFocusRing extends StatefulWidget {
  const SettingsFocusRing({super.key, required this.child});
  final Widget child;

  @override
  State<SettingsFocusRing> createState() => _SettingsFocusRingState();
}

class _SettingsFocusRingState extends State<SettingsFocusRing> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_modeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode _) {
    if (_focused) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final show =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (f) => setState(() => _focused = f),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: show ? Border.all(color: t.accent, width: 2) : null,
          borderRadius: t.radius(),
        ),
        child: widget.child,
      ),
    );
  }
}

/// A bordered card that opens or picks something: ripple on touch, a tint under
/// the mouse, the theme's selected look and the keyboard's focus border.
class SettingsOption extends StatelessWidget {
  const SettingsOption({
    super.key,
    this.selected,
    required this.onTap,
    required this.padding,
    this.color,
    required this.child,
  });

  /// Null where nothing is ever selected.
  final bool? selected;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final on = selected ?? false;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: SettingsFocusRing(
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: on ? t.selected() : t.plain(color: color),
              child: InkWell(
                borderRadius: t.radius(),
                hoverColor: t.hi.withValues(alpha: 0.5),
                // A card, so the hand, like the app's other cards.
                mouseCursor: SystemMouseCursors.click,
                onTap: onTap,
                child: Padding(
                  // The Box selection border is 1 px wider: nothing shifts.
                  padding: padding.subtract(
                    EdgeInsets.all(on && t.box ? 1 : 0),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with its current value at the end. Where the value would take more
/// than half of it (narrow panes, large text) the value moves under the title.
class SettingsValueTile extends StatelessWidget {
  const SettingsValueTile({
    super.key,
    this.tileKey,
    required this.title,
    required this.value,
    this.subtitle,
    this.titleStyle,
    this.valueStyle,
    this.onTap,
  });

  /// Key of the [ListTile].
  final Key? tileKey;
  final String title, value;
  final Widget? subtitle;
  final TextStyle? titleStyle, valueStyle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.labelSmall ?? const TextStyle();
    return SettingsFocusRing(
      child: LayoutBuilder(
        builder: (context, c) {
          final painter = TextPainter(
            text: TextSpan(text: value, style: label.merge(valueStyle)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          // 56: the tile's own padding and the gap before the value.
          final beside = painter.width <= (c.maxWidth - 56) / 2;
          painter.dispose();
          final end = Text(value, style: valueStyle);
          return ListTile(
            key: tileKey,
            title: Text(title, style: titleStyle),
            subtitle: beside
                ? subtitle
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [end, ?subtitle],
                  ),
            trailing: beside ? end : null,
            onTap: onTap,
          );
        },
      ),
    );
  }
}

/// A settings group: icon, title and a live one-line summary.
class SettingsGroupTile extends StatelessWidget {
  const SettingsGroupTile({
    super.key,
    required this.icon,
    required this.title,
    required this.summary,
    required this.onTap,
    this.selected,
  });
  final IconData icon;
  final String title;
  final String summary;
  final VoidCallback onTap;

  /// Null in a list that opens pages (it gets a chevron); beside the pages,
  /// whether this group's page is the one shown.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final beside = selected != null;
    return Padding(
      padding: EdgeInsets.only(bottom: beside ? 8 : 10),
      child: SettingsOption(
        selected: selected,
        onTap: onTap,
        color: t.palette.card,
        padding: beside
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: t.accent),
            SizedBox(width: beside ? 12 : 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: selected ?? false ? t.accent : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    // The narrow column beside a page needs a second line.
                    maxLines: beside ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
            if (!beside) ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: muted),
            ],
          ],
        ),
      ),
    );
  }
}
