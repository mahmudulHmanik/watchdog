import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';

/// WCAG contrast ratio, 1..21.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('exactly Light and Dark, ids unique', () {
    expect(allPalettes, [claudeLight, claudeDark]);
    expect([claudeLight.id, claudeLight.name], ['light', 'Light']);
    expect([claudeDark.id, claudeDark.name], ['dark', 'Dark']);
    expect(claudeLight.dark, isFalse);
    expect(claudeDark.dark, isTrue);
  });

  test('the spec tokens', () {
    expect(claudeLight.bg, const Color(0xFFFAF9F5));
    expect(claudeLight.accent, const Color(0xFFB5532F));
    expect(claudeLight.text, const Color(0xFF141413));
    expect(claudeDark.bg, const Color(0xFF262624));
    expect(claudeDark.accent, const Color(0xFFD97757));
    expect(claudeDark.text, const Color(0xFFFAF9F5));
  });

  for (final p in allPalettes) {
    group('contrast ${p.id}', () {
      test('text on every surface', () {
        for (final s in [p.bg, p.bar, p.card, p.highlight]) {
          expect(contrast(p.text, s), greaterThanOrEqualTo(4.5));
        }
      });

      test('muted on every surface', () {
        for (final s in [p.bg, p.bar, p.card, p.highlight]) {
          expect(contrast(p.muted, s), greaterThanOrEqualTo(4.5));
        }
      });

      test('text on the accent button', () {
        expect(contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      });

      test('accent as text on the page, as a mark everywhere', () {
        expect(contrast(p.accent, p.bg), greaterThanOrEqualTo(4.5));
        // Selected rows paint accent labels on card/highlight: UI-component
        // contrast (3:1) is the floor there.
        for (final s in [p.bar, p.card, p.highlight]) {
          expect(contrast(p.accent, s), greaterThanOrEqualTo(3));
        }
      });

      test('ok and error read on the page and on cards', () {
        for (final c in [p.ok, p.error]) {
          for (final s in [p.bg, p.card]) {
            expect(contrast(c, s), greaterThanOrEqualTo(4.5));
          }
        }
      });
    });
  }
}
