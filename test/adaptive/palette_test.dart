// One smoke over Light and Dark: the whole app, each tab, on a
// wide window with a mouse and on a phone, with no build or layout exception.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/app.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/theme/theme_providers.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import '../ui/fakes.dart';
import 'harness.dart';

Future<void> _everyPalette(WidgetTester t, Size size) async {
  useView(t, size);
  for (final p in allPalettes) {
    await t.pumpWidget(
      ProviderScope(
        key: ValueKey(p.id),
        overrides: [
          ...testOverrides(FakeRepository(), FakePlatform(), FakeActions()),
          initialThemeProvider.overrideWithValue(themeFor(p)),
        ],
        child: const WatchdogApp(),
      ),
    );
    await t.pumpAndSettle();
    final shell = ProviderScope.containerOf(t.element(find.byType(WatchdogApp)))
        .read(shellNavProvider);
    for (final tab in [tabHome, tabSearch, tabDownloads, tabSettings]) {
      shell.goTab(tab);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '${p.id}, tab $tab');
    }
  }
}

void main() {
  testWidgets(
    'every palette on a wide window',
    (t) => _everyPalette(t, const Size(1920, 1080)),
    variant: pointer,
  );
  testWidgets(
    'every palette on a phone',
    (t) => _everyPalette(t, const Size(400, 800)),
  );
}
