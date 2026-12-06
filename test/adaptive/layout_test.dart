import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/layout/adaptive.dart';

import 'harness.dart';

Chrome _pointer(double w, double h) => chromeFor(Size(w, h), pointer: true);
Chrome _touch(double w, double h) => chromeFor(Size(w, h), pointer: false);

PosterGridSpec _grid(double w, [double scale = 1]) =>
    PosterGridSpec.of(w, TextScaler.linear(scale));

/// A card as the grid sizes it: poster, gap, two title lines, one meta line.
class _Card extends StatelessWidget {
  const _Card(this.spec);
  final PosterGridSpec spec;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('card'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(height: spec.cardWidth * 1.5),
      const SizedBox(height: 8),
      const Text(
        'A very long title that takes two whole lines of the card',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13),
      ),
      const Text(
        'English Movies · 2021',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12),
      ),
    ],
  );
}

void main() {
  group('chrome', () {
    test('pointer: the width alone decides', () {
      expect(_pointer(360, 480), Chrome.compact);
      expect(_pointer(639, 900), Chrome.compact);
      expect(_pointer(640, 900), Chrome.rail);
      expect(_pointer(800, 400), Chrome.rail);
      expect(_pointer(1199, 800), Chrome.rail);
      expect(_pointer(1200, 800), Chrome.guide);
      expect(_pointer(1280, 400), Chrome.guide);
      expect(_pointer(2560, 1440), Chrome.guide);
    });

    test('touch: a phone is compact in both orientations', () {
      expect(_touch(360, 800), Chrome.compact);
      expect(_touch(800, 360), Chrome.compact);
      expect(_touch(915, 412), Chrome.compact, reason: 'phone landscape');
      expect(_touch(1280, 599), Chrome.compact);
    });

    test('touch: tablets follow the width', () {
      expect(_touch(600, 960), Chrome.compact);
      expect(_touch(640, 600), Chrome.rail);
      expect(_touch(800, 1280), Chrome.rail);
      expect(_touch(1280, 800), Chrome.guide);
    });

    for (final (platform, isMouse) in [
      (TargetPlatform.android, false),
      (TargetPlatform.iOS, false),
      (TargetPlatform.fuchsia, false),
      (TargetPlatform.linux, true),
      (TargetPlatform.macOS, true),
      (TargetPlatform.windows, true),
    ]) {
      testWidgets('input type comes from the theme (${platform.name})', (
        t,
      ) async {
        useView(t, const Size(915, 412));
        late BuildContext c;
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Builder(
              builder: (context) {
                c = context;
                return const SizedBox();
              },
            ),
          ),
        );
        expect(isPointer(c), isMouse);
        expect(isPhone(c), !isMouse);
        expect(chromeOf(c), isMouse ? Chrome.rail : Chrome.compact);
      });
    }

    testWidgets('a tablet is not a phone', (t) async {
      useView(t, const Size(800, 1280));
      late BuildContext c;
      await t.pumpWidget(
        host(
          Builder(
            builder: (context) {
              c = context;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(isPhone(c), isFalse);
      expect(chromeOf(c), Chrome.rail);
    });
  });

  test('video height: 16:9 up to 60% of the height', () {
    expect(cappedVideoHeight(360, 800), 202.5);
    expect(cappedVideoHeight(800, 400), 240);
    expect(cappedVideoHeight(360, 480), 202.5);
  });

  group('poster grid', () {
    test('columns by content width', () {
      expect(_grid(360).columns, 2);
      expect(_grid(392).columns, 3);
      expect(_grid(600).columns, 3);
      expect(_grid(959).columns, 5);
      expect(_grid(960).columns, 5);
      expect(_grid(2100).columns, 11);
      expect(_grid(100).columns, 2, reason: 'never fewer than two');
    });

    test('1280 window with the guide: five cards of about 186', () {
      final g = _grid(1280 - Dim.guide);
      expect(g.columns, 5);
      expect(g.cardWidth, closeTo(185.6, 0.01));
    });

    test('padding and gap by band', () {
      for (final (w, pad, gap) in [
        (599.0, 12.0, 8.0),
        (600.0, 20.0, 12.0),
        (959.0, 20.0, 12.0),
        (960.0, 24.0, 16.0),
        (2100.0, 24.0, 16.0),
      ]) {
        expect((_grid(w).padding, _grid(w).gap), (pad, gap), reason: '$w');
      }
    });

    test('wider than the cap: same cards, centred', () {
      final cap = _grid(Dim.contentMax), wide = _grid(2560);
      expect(wide.columns, cap.columns);
      expect(wide.cardWidth, cap.cardWidth);
      expect(wide.padding, cap.padding + (2560 - Dim.contentMax) / 2);
    });

    test('cards fill the width exactly and keep the minimum', () {
      for (var w = 300.0; w <= 3000; w += 7) {
        final g = _grid(w);
        expect(
          2 * g.padding + g.columns * g.cardWidth + (g.columns - 1) * g.gap,
          closeTo(w, 0.001),
        );
        final min = w < 600 ? 112 : (w < 960 ? 150 : 168);
        if (g.columns > 2) expect(g.cardWidth, greaterThanOrEqualTo(min));
      }
    });

    test('the text block grows with the text scale', () {
      double text(double s) {
        final g = _grid(360, s);
        return g.mainExtent - g.cardWidth * 1.5;
      }

      expect(text(1), greaterThan(60));
      expect(text(2), greaterThan(text(1.3)));
      expect(text(1.3), greaterThan(text(1)));
    });

    test('delegate carries the spec', () {
      final g = _grid(1040);
      final d = g.delegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(d.crossAxisCount, g.columns);
      expect(d.mainAxisExtent, g.mainExtent);
      expect((d.mainAxisSpacing, d.crossAxisSpacing), (g.gap, g.gap));
    });

    for (final palette in allPalettes) {
      testWidgets('a two-line card fits the extent (${palette.id})', (t) async {
        for (final size in [...touchSizes, ...pointerSizes]) {
          for (final scale in [1.0, ...textScales]) {
            useView(t, size, textScale: scale);
            late PosterGridSpec spec;
            await t.pumpWidget(
              host(
                palette: palette,
                Scaffold(
                  body: LayoutBuilder(
                    builder: (context, c) {
                      spec = PosterGridSpec.of(
                        c.maxWidth,
                        MediaQuery.textScalerOf(context),
                      );
                      return GridView.builder(
                        padding: EdgeInsets.symmetric(horizontal: spec.padding),
                        gridDelegate: spec.delegate,
                        itemCount: 4,
                        itemBuilder: (_, _) => _Card(spec),
                      );
                    },
                  ),
                ),
              ),
            );
            expect(t.takeException(), isNull, reason: '$size x$scale');
            final card = t.getSize(find.byKey(const ValueKey('card')).first);
            expect(card.width, closeTo(spec.cardWidth, 0.01));
            expect(card.height, closeTo(spec.mainExtent, 0.01));
          }
        }
      });
    }
  });
}
