import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/actions_menu.dart';
import 'package:watchdog/core/ui/page_scaffold.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/ui/format.dart';
import 'package:watchdog/features/player/player_launcher.dart';
import 'package:watchdog/features/title/ui/file_actions_sheet.dart'
    show describeError, showToast;
import 'package:watchdog/platform/platform_api.dart';
import 'package:watchdog/platform/reveal.dart';

import '../download_ids.dart';
import '../downloads_providers.dart';

String stateLabel(DownloadProgress d) => switch (d.state) {
  DownloadState.queued => 'Queued',
  DownloadState.running => 'Downloading',
  DownloadState.finishing => 'Saving to Movies…',
  DownloadState.paused => 'Paused',
  DownloadState.complete => 'Complete',
  DownloadState.failed => 'Failed',
  DownloadState.canceled => 'Canceled',
};

String bytesLabel(DownloadProgress d) {
  final r = d.bytesReceived, t = d.bytesTotal;
  if (r == null && t == null) return '';
  String f(int b) => formatSizeKb((b / 1024).round());
  return t == null ? f(r!) : '${f(r ?? 0)} / ${f(t)}';
}

/// "12.4 MB/s" / "850 kB/s"; empty when unknown or zero.
String speedLabel(double? mbps) {
  if (mbps == null || mbps <= 0) return '';
  return mbps >= 1
      ? '${mbps.toStringAsFixed(mbps >= 10 ? 0 : 1)} MB/s'
      : '${(mbps * 1000).round()} kB/s';
}

/// "1h 05m left" / "4m 12s left" / "35s left"; empty when unknown.
String etaLabel(Duration? d) {
  if (d == null || d.isNegative) return '';
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m left';
  if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s left';
  return '${s}s left';
}

/// Content width from which, beside the shell's rail or guide, rows have
/// columns.
const _columnsFrom = 760.0;

/// Left inset inside a row of columns.
const _rowInset = 12.0;

/// Room for four icon buttons (touch targets; mouse ones are smaller).
const _buttonsWidth = 4 * 48.0, _pointerButtonsWidth = 4 * 40.0;

class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  /// The page around the body differs per chrome; the key keeps the list
  /// (scroll, focus, an open confirmation) when the window crosses over.
  final _body = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(downloadsProvider);
    return PageScaffold(
      title: 'Downloads',
      maxWidth: Dim.listMax,
      body: KeyedSubtree(
        key: _body,
        child: list.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text(describeError(e))),
          data: (items) => items.isEmpty
              ? const Center(child: Text('No downloads yet.'))
              : _DownloadList(items),
        ),
      ),
    );
  }
}

Key _rowKey(DownloadProgress d) => ValueKey('download-${d.id}');

class _DownloadList extends StatelessWidget {
  const _DownloadList(this.items);
  final List<DownloadProgress> items;

  @override
  Widget build(BuildContext context) {
    final compact = chromeOf(context) == Chrome.compact;
    return LayoutBuilder(
      builder: (context, c) {
        final columns = !compact && c.maxWidth >= _columnsFrom;
        // Columns line up with the page heading; past Dim.listMax they are
        // centred.
        final side = columns
            ? PosterGridSpec.of(c.maxWidth, TextScaler.noScaling).padding -
                  _rowInset +
                  math.max(0.0, (c.maxWidth - Dim.listMax) / 2)
            : 0.0;
        final bottom = MediaQuery.paddingOf(context).bottom;
        return Column(
          children: [
            if (columns) _ColumnHeader(side) else const SizedBox.shrink(),
            Expanded(
              child: ListView.builder(
                // Never null: that would change the list's shape between the
                // two layouts and rebuild every row (losing focus and an open
                // confirmation).
                padding: columns
                    ? EdgeInsets.fromLTRB(side, 4, side, 8 + bottom)
                    : EdgeInsets.only(bottom: bottom),
                itemCount: items.length,
                findChildIndexCallback: (key) {
                  final i = items.indexWhere((d) => _rowKey(d) == key);
                  return i < 0 ? null : i;
                },
                itemBuilder: (_, i) => DownloadTile(
                  items[i],
                  key: _rowKey(items[i]),
                  columns: columns,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The cells of one line, so that the header and the rows stay aligned.
class _Columns extends StatelessWidget {
  const _Columns({
    required this.name,
    required this.status,
    required this.size,
    required this.speed,
    this.buttons = const [],
  });
  final Widget name, status, size, speed;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(flex: 10, child: name),
      const SizedBox(width: 12),
      Expanded(flex: 7, child: status),
      const SizedBox(width: 12),
      Expanded(flex: 6, child: size),
      const SizedBox(width: 12),
      Expanded(flex: 5, child: speed),
      SizedBox(
        width: isPointer(context) ? _pointerButtonsWidth : _buttonsWidth,
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
      ),
    ],
  );
}

class _ColumnHeader extends StatelessWidget {
  const _ColumnHeader(this.side);
  final double side;

  @override
  Widget build(BuildContext context) {
    Widget cell(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: context.tokens.palette.muted),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Container(
        padding: const EdgeInsets.fromLTRB(_rowInset, 4, 4, 6),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.tokens.border)),
        ),
        child: _Columns(
          name: cell('Name'),
          status: cell('Status'),
          size: cell('Size'),
          speed: cell('Speed'),
        ),
      ),
    );
  }
}

/// A focusable row. A click or tap runs [onTap] when set; Enter (or Space) on
/// the row itself runs [onActivate].
class _RowFrame extends StatefulWidget {
  const _RowFrame({
    required this.onTap,
    required this.onActivate,
    required this.child,
  });
  final VoidCallback? onTap;
  final void Function(BuildContext row) onActivate;
  final Widget child;

  @override
  State<_RowFrame> createState() => _RowFrameState();
}

class _RowFrameState extends State<_RowFrame> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return FocusableActionDetector(
      onShowHoverHighlight: (v) {
        if (mounted) setState(() => _hovered = v);
      },
      onShowFocusHighlight: (v) {
        if (mounted) setState(() => _focused = v);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onActivate(context),
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) => widget.onActivate(context),
        ),
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _hovered ? t.hi : null,
          borderRadius: t.radius(12),
        ),
        child: DecoratedBox(
          // In front, so that focus never moves the content.
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: _focused ? Border.all(color: t.accent, width: 2) : null,
            borderRadius: t.radius(12),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              // Focus belongs to the whole row, playable or not.
              canRequestFocus: false,
              borderRadius: t.radius(12),
              hoverColor: Colors.transparent,
              onTap: widget.onTap,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class DownloadTile extends ConsumerWidget {
  const DownloadTile(this.d, {super.key, this.columns = false});
  final DownloadProgress d;

  /// Lay out as a row of columns (wide windows).
  final bool columns;

  bool get _complete => d.state == DownloadState.complete;
  bool get _paused => d.state == DownloadState.paused;
  bool get _canPause =>
      d.state == DownloadState.running || d.state == DownloadState.queued;
  bool get _active =>
      _canPause || _paused || d.state == DownloadState.finishing;

  Future<void> _do(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(PlatformApi) f,
  ) async {
    try {
      await f(ref.read(platformApiProvider));
      ref.invalidate(downloadsProvider);
    } catch (e) {
      if (context.mounted) showToast(context, describeError(e), error: true);
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    if (!context.mounted) return;
    var deleteFile = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          // Small windows at large text sizes.
          scrollable: true,
          title: const Text('Remove download?'),
          content: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: deleteFile,
            onChanged: (v) => set(() => deleteFile = v ?? false),
            title: const Text('Also delete file'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      await _do(
        context,
        ref,
        (p) => p.removeDownload(d.id, deleteFile: deleteFile),
      );
    }
  }

  /// Tap / play button: the in-app player (works for every saved location).
  Future<void> _play(BuildContext context, WidgetRef ref) async {
    final path = d.filePath;
    if (path == null || !context.mounted) return;
    if (!File(path).existsSync()) {
      showToast(context, 'File not found: $path', error: true);
      return;
    }
    // Re-resolve from the url: the stored id may be dangling after a cache
    // trim / migration, which would silently disable resume and watched marks.
    int? id;
    try {
      id = await resolveDownloadFileId(ref.read(repositoryProvider), d);
    } catch (_) {
      id = d.fileId;
    }
    if (!context.mounted) return;
    await PlayerLauncher.openLocal(context, path: path, fileId: id);
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final path = d.filePath;
    if (path == null) return;
    try {
      await ref.read(platformApiProvider).openLocalFile(path);
    } catch (e) {
      if (context.mounted) showToast(context, describeError(e), error: true);
    }
  }

  Future<void> _reveal(BuildContext context, WidgetRef ref, String path) async {
    if (!context.mounted) return;
    try {
      final r = await ref.read(fileRevealerProvider).reveal(path);
      if (r == RevealOutcome.fileMissing && context.mounted) {
        showToast(context, 'File not found. Opened its folder.', error: true);
      }
    } catch (e) {
      if (context.mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _copyPath(
    BuildContext context,
    WidgetRef ref,
    String path,
  ) async {
    if (!context.mounted) return;
    try {
      await ref.read(platformApiProvider).copyUrl(path);
      if (context.mounted) showToast(context, 'Path copied');
    } catch (e) {
      if (context.mounted) showToast(context, describeError(e), error: true);
    }
  }

  Future<void> _pause(BuildContext context, WidgetRef ref) =>
      _do(context, ref, (p) => p.pauseDownload(d.id));

  Future<void> _resume(BuildContext context, WidgetRef ref) =>
      _do(context, ref, (p) => p.resumeDownload(d.id));

  Future<void> _cancel(BuildContext context, WidgetRef ref) =>
      _do(context, ref, (p) => p.cancelDownload(d.id));

  /// The one list behind long-press, right-click, the Menu key and the
  /// overflow button.
  List<MenuAction> _menu(BuildContext context, WidgetRef ref) {
    final path = _complete ? d.filePath : null;
    return [
      if (_complete) ...[
        MenuAction(
          'Play',
          Icons.play_circle_outline,
          path == null ? null : () => _play(context, ref),
        ),
        MenuAction(
          'Open in external player',
          Icons.open_in_new,
          path == null ? null : () => _open(context, ref),
        ),
      ],
      if (path != null && isPointer(context)) ...[
        MenuAction(
          'Show in folder',
          Icons.folder_open,
          () => _reveal(context, ref, path),
        ),
        MenuAction(
          'Copy path',
          Icons.content_copy,
          () => _copyPath(context, ref, path),
        ),
      ],
      if (_canPause)
        MenuAction('Pause', Icons.pause, () => _pause(context, ref)),
      if (_paused)
        MenuAction('Resume', Icons.play_arrow, () => _resume(context, ref)),
      if (_active)
        MenuAction('Cancel download', Icons.close, () => _cancel(context, ref))
      else
        MenuAction(
          'Remove',
          Icons.delete_outline,
          () => _remove(context, ref),
          destructive: true,
        ),
    ];
  }

  List<Widget> _buttons(BuildContext context, WidgetRef ref) => [
    if (_canPause)
      IconButton(
        tooltip: 'Pause',
        icon: const Icon(Icons.pause),
        onPressed: () => _pause(context, ref),
      ),
    if (_paused)
      IconButton(
        tooltip: 'Resume',
        icon: const Icon(Icons.play_arrow),
        onPressed: () => _resume(context, ref),
      ),
    if (_active)
      IconButton(
        tooltip: 'Cancel',
        icon: const Icon(Icons.close),
        onPressed: () => _cancel(context, ref),
      )
    else ...[
      if (_complete) ...[
        IconButton(
          tooltip: 'Play',
          icon: Icon(Icons.play_circle_outline, color: context.tokens.accent),
          onPressed: () => _play(context, ref),
        ),
        IconButton(
          tooltip: 'Open in external player',
          icon: const Icon(Icons.open_in_new),
          onPressed: () => _open(context, ref),
        ),
      ],
      IconButton(
        tooltip: 'Remove',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _remove(context, ref),
      ),
    ],
    Builder(
      builder: (anchor) => IconButton(
        tooltip: 'More actions',
        icon: const Icon(Icons.more_vert),
        onPressed: () => showActions(anchor, _menu(context, ref)),
      ),
    ),
  ];

  String get _percent =>
      _active && d.progress >= 0 ? ' · ${(d.progress * 100).round()}%' : '';

  /// Where a finished file is, without Android's storage prefix.
  String? get _shownPath => _complete
      ? d.filePath?.replaceFirst(RegExp(r'^/storage/emulated/\d+/'), '')
      : null;

  Color _stateColor(BuildContext context) => switch (d.state) {
    DownloadState.complete => context.tokens.palette.ok,
    DownloadState.failed => context.tokens.palette.error,
    _ => context.tokens.palette.muted,
  };

  static Widget _name(String name) => Text(
    name,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
  );

  static Widget _detail(String text, Color color, {int maxLines = 1}) => Text(
    text,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: 11, color: color),
  );

  Widget _bar(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: LinearProgressIndicator(
      value: d.progress >= 0 ? d.progress : null,
      minHeight: 4,
      backgroundColor: context.tokens.border,
    ),
  );

  /// The list tile: everything under the file name, buttons at the side.
  Widget _tile(BuildContext context, WidgetRef ref) {
    // Built with the tile's context, which the actions keep using.
    final buttons = _buttons(context, ref);
    final muted = context.tokens.palette.muted;
    final bytes = bytesLabel(d);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _name(d.filename),
        if (_active) _bar(context),
        if (_shownPath case final path?) _detail(path, muted),
        Text(
          [
            stateLabel(d) + _percent,
            if (bytes.isNotEmpty) bytes,
            if (d.state == DownloadState.running) ...[
              if (speedLabel(d.speedMBps).isNotEmpty) speedLabel(d.speedMBps),
              if (etaLabel(d.eta).isNotEmpty) etaLabel(d.eta),
            ],
            if (d.state == DownloadState.failed && d.error != null) d.error!,
          ].join(' · '),
          style: TextStyle(fontSize: 12, color: _stateColor(context)),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        // Where four buttons would squeeze the file name (very narrow windows,
        // large text) they go under it instead.
        final minText = MediaQuery.textScalerOf(context).scale(14) * 12;
        if (c.maxWidth - 20 - _buttonsWidth >= minText) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
            child: Row(
              children: [
                Expanded(child: info),
                ...buttons,
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(padding: const EdgeInsets.only(right: 12), child: info),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
            ],
          ),
        );
      },
    );
  }

  Widget _columnsRow(BuildContext context, WidgetRef ref) {
    final muted = context.tokens.palette.muted;
    final running = d.state == DownloadState.running;
    Widget cell(String text, [Color? color]) =>
        Text(text, style: TextStyle(fontSize: 12, color: color ?? muted));
    return Padding(
      padding: const EdgeInsets.fromLTRB(_rowInset, 8, 4, 8),
      child: _Columns(
        name: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _name(d.filename),
            if (_shownPath case final path?) _detail(path, muted),
            if (d.state == DownloadState.failed && d.error != null)
              _detail(d.error!, _stateColor(context), maxLines: 2),
          ],
        ),
        status: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cell(stateLabel(d) + _percent, _stateColor(context)),
            if (_active) _bar(context),
          ],
        ),
        size: cell(bytesLabel(d)),
        speed: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (running && speedLabel(d.speedMBps).isNotEmpty)
              cell(speedLabel(d.speedMBps)),
            if (running && etaLabel(d.eta).isNotEmpty) cell(etaLabel(d.eta)),
          ],
        ),
        buttons: _buttons(context, ref),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ContextMenuRegion(
    actions: () => _menu(context, ref),
    child: _RowFrame(
      onTap: _complete ? () => _play(context, ref) : null,
      onActivate: (row) => _complete && d.filePath != null
          ? _play(context, ref)
          : showActions(row, _menu(context, ref)),
      child: columns ? _columnsRow(context, ref) : _tile(context, ref),
    ),
  );
}
