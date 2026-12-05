import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/features/home/ui/bdix_pill.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/ui/index_status_chip.dart';

/// Widest search box in the top bar.
const _searchMax = 640.0;

/// The app's name, set as the title of the chrome.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: context.tokens.radius(8),
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(
        'watchdog',
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// The top bar of wide windows: guide button, back, wordmark, search, index
/// status, BDIX pill and, with a mouse, refresh. It consumes the top inset.
class TopBar extends ConsumerWidget {
  const TopBar({
    super.key,
    required this.height,
    required this.menuTooltip,
    required this.onMenu,
    required this.onBack,
    required this.onHome,
    required this.search,
    this.showCount = false,
    this.onRefresh,
  });
  final double height;
  final String menuTooltip;
  final VoidCallback onMenu, onHome;

  /// Null while there is nothing to go back to.
  final VoidCallback? onBack;
  final Widget search;

  /// The index chip also shows the title count.
  final bool showCount;

  /// Null hides the button.
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final indexing = ref.watch(
      indexStateProvider.select((s) => s.value?.running ?? false),
    );
    return Material(
      color: t.palette.bar,
      shape: Border(bottom: BorderSide(color: t.border)),
      child: SafeArea(
        bottom: false,
        // The bar has a fixed height, like the bottom bar's labels.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: SizedBox(
            height: height,
            child: Row(
              children: [
                SizedBox(
                  width: Dim.rail,
                  child: Center(
                    child: IconButton(
                      key: const Key('shell-menu'),
                      tooltip: menuTooltip,
                      onPressed: onMenu,
                      icon: const Icon(Icons.menu),
                    ),
                  ),
                ),
                if (onBack == null)
                  const IconButton(
                    key: Key('shell-back'),
                    tooltip: 'Back',
                    onPressed: null,
                    icon: BackButtonIcon(),
                  )
                else
                  BackButton(key: const Key('shell-back'), onPressed: onBack),
                Wordmark(key: const Key('shell-home'), onTap: onHome),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: _searchMax),
                        child: search,
                      ),
                    ),
                  ),
                ),
                IndexStatusChip(showCount: showCount),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: BdixPill(),
                ),
                if (onRefresh != null)
                  IconButton(
                    key: const Key('shell-refresh'),
                    tooltip: 'Refresh library (F5)',
                    onPressed: indexing ? null : onRefresh,
                    icon: const Icon(Icons.refresh),
                  ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
