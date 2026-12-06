import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/theme_providers.dart';
import 'package:watchdog/core/theme/theme_store.dart';

/// System / Light / Dark as three pills. They wrap on narrow windows and at
/// large text sizes instead of overflowing.
class ThemeSection extends ConsumerWidget {
  const ThemeSection({super.key});

  static const _options = [
    (ThemeChoice.system, 'System', Icons.brightness_auto_outlined),
    (ThemeChoice.light, 'Light', Icons.light_mode_outlined),
    (ThemeChoice.dark, 'Dark', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final choice = ref.watch(themeSettingsProvider.select((s) => s.choice));
    final dark = ref.watch(platformBrightnessProvider) == Brightness.dark;
    final n = ref.read(themeSettingsProvider.notifier);
    final sub = switch (choice) {
      ThemeChoice.system =>
        'Matches your device (now ${dark ? 'dark' : 'light'}).',
      ThemeChoice.light => 'Always light.',
      ThemeChoice.dark => 'Always dark.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          key: const Key('theme-choice'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (c, label, icon) in _options)
              ChoiceChip(
                key: Key('theme-${c.name}'),
                selected: choice == c,
                onSelected: (_) => n.setChoice(c),
                avatar: Icon(
                  icon,
                  size: 18,
                  color: choice == c ? t.palette.onAccent : t.palette.muted,
                ),
                label: Text(label),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          sub,
          key: const Key('theme-sub'),
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
