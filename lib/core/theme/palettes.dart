import 'package:material_ui/material_ui.dart';

/// Colour tokens of one theme (CLAUDE.md "Themes").
class AppPalette {
  const AppPalette({
    required this.id,
    required this.name,
    required this.dark,
    required this.bg,
    required this.bar,
    required this.card,
    required this.highlight,
    required this.border,
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.ok,
    required this.error,
  });
  final String id;
  final String name;
  final bool dark;
  final Color bg,
      bar,
      card,
      highlight,
      border,
      text,
      muted,
      accent,
      onAccent,
      ok,
      error;
}

/// Warm paper light theme with a terracotta accent.
const claudeLight = AppPalette(
  id: 'light',
  name: 'Light',
  dark: false,
  bg: Color(0xFFFAF9F5),
  bar: Color(0xFFF5F4ED),
  card: Color(0xFFFFFFFF),
  highlight: Color(0xFFEFEDE4),
  border: Color(0xFFE3E0D3),
  text: Color(0xFF141413),
  muted: Color(0xFF6B6A64),
  accent: Color(0xFFB5532F),
  onAccent: Color(0xFFFFFFFF),
  ok: Color(0xFF2E7D4F),
  error: Color(0xFFB3261E),
);

/// Warm charcoal dark theme with a coral accent.
const claudeDark = AppPalette(
  id: 'dark',
  name: 'Dark',
  dark: true,
  bg: Color(0xFF262624),
  bar: Color(0xFF1F1E1D),
  card: Color(0xFF30302E),
  highlight: Color(0xFF3A3A37),
  border: Color(0xFF4A4A46),
  text: Color(0xFFFAF9F5),
  muted: Color(0xFFA8A69C),
  accent: Color(0xFFD97757),
  onAccent: Color(0xFF1F1E1D),
  ok: Color(0xFF7FBF8E),
  error: Color(0xFFF28B82),
);

const allPalettes = [claudeLight, claudeDark];
