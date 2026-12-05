import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/home/home_providers.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/index_service.dart';

/// Pull to refresh (and the refresh button / F5): re-index, then say why if it
/// did not succeed. Safe to call from a widget that goes away meanwhile.
Future<void> refreshLibrary(BuildContext c, WidgetRef ref) async {
  // A run is already going (first index): the banner shows it; do not hang
  // the pull-to-refresh spinner for minutes.
  final service = ref.read(indexServiceProvider);
  if (service.isRunning) return;
  final messenger = ScaffoldMessenger.of(c);
  final revision = ref.read(revisionProvider.notifier);
  final container = ProviderScope.containerOf(c, listen: false);
  final r = await service.reindex();
  revision.bump();
  container.invalidate(bdixOnlineProvider);
  if (r.outcome != IndexOutcome.success) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          r.message ??
              (r.offBdix
                  ? 'Not on BDIX: servers unreachable.'
                  : 'Index ${r.outcome.name}.'),
        ),
      ),
    );
  }
}
