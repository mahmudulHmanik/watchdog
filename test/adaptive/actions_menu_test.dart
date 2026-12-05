import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/theme/palettes.dart';
import 'package:watchdog/core/ui/actions_menu.dart';

import 'harness.dart';

final _ran = <String>[];

List<MenuAction> _actions() => [
  MenuAction('Play', Icons.play_arrow, () => _ran.add('play')),
  MenuAction(
    'Copy link',
    Icons.link,
    () => _ran.add('copy'),
    detail: 'Direct BDIX URL',
  ),
  const MenuAction('Download', Icons.download, null),
  MenuAction(
    'Remove',
    Icons.delete,
    () => _ran.add('remove'),
    destructive: true,
  ),
];

late BuildContext _anchor;
late NavigatorState _root, _nested;
late FocusNode _focus;
var _built = 0;
var _taps = 0;

/// A card with a menu, inside a nested navigator.
Future<void> _pump(WidgetTester t, {ShapeMode shape = ShapeMode.box}) async {
  _ran.clear();
  _built = 0;
  _taps = 0;
  _focus = FocusNode();
  addTearDown(_focus.dispose);
  await t.pumpWidget(
    host(
      shape: shape,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (context) {
            _nested = Navigator.of(context);
            _root = Navigator.of(context, rootNavigator: true);
            return Scaffold(
              body: Center(
                child: ContextMenuRegion(
                  actions: () {
                    _built++;
                    return _actions();
                  },
                  child: Builder(
                    builder: (context) {
                      _anchor = context;
                      return InkWell(
                        focusNode: _focus,
                        onTap: () => _taps++,
                        child: const SizedBox(
                          width: 120,
                          height: 60,
                          child: Text('card'),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Finder _item(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(PopupMenuItem<int>),
);

void main() {
  group('touch: a bottom sheet', () {
    testWidgets('on the root navigator, with details and states', (t) async {
      await _pump(t);
      unawaited(showActions(_anchor, _actions()));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(_root.canPop(), isTrue);
      expect(_nested.canPop(), isFalse);
      expect(find.text('Direct BDIX URL'), findsOneWidget);
      expect(
        t.widget<ListTile>(find.widgetWithText(ListTile, 'Download')).enabled,
        isFalse,
      );
      expect(
        t.widget<ListTile>(find.widgetWithText(ListTile, 'Remove')).textColor,
        everforest.error,
      );
      await t.tap(find.text('Download'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'disabled');
      await t.tap(find.text('Copy link'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(_ran, ['copy']);
    });

    testWidgets('dismissing runs nothing', (t) async {
      await _pump(t);
      unawaited(showActions(_anchor, _actions()));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(_ran, isEmpty);
    });

    testWidgets('no actions: nothing opens', (t) async {
      await _pump(t);
      await showActions(_anchor, const []);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('long-press opens it; tap still taps', (t) async {
      await _pump(t);
      await t.tap(find.text('card'));
      expect((_taps, _built), (1, 0));
      await t.longPress(find.text('card'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect((_taps, _built), (1, 1));
      await t.tap(find.text('Play'));
      await t.pumpAndSettle();
      expect(_ran, ['play']);
    });

    for (final shape in ShapeMode.values) {
      testWidgets('fits a small phone at large text (${shape.name})', (
        t,
      ) async {
        useView(t, const Size(360, 640), textScale: 2);
        await _pump(t, shape: shape);
        unawaited(showActions(_anchor, _actions()));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  });

  group('pointer: a popup', () {
    testWidgets('at the given position; disabled entry; choose', (t) async {
      await _pump(t);
      unawaited(showActions(_anchor, _actions(), at: const Offset(100, 90)));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(PopupMenuItem<int>), findsNWidgets(4));
      expect(_root.canPop(), isTrue);
      expect(_nested.canPop(), isFalse);
      final first = t.getTopLeft(_item('Play'));
      expect(first.dx, closeTo(100, 1));
      expect(first.dy, inInclusiveRange(90, 100)); // below the menu padding
      expect(find.text('Direct BDIX URL'), findsOneWidget);
      expect(t.widget<PopupMenuItem<int>>(_item('Download')).enabled, isFalse);
      expect(
        t.widget<Text>(find.text('Remove')).style?.color,
        everforest.error,
      );
      await t.tap(find.text('Download'));
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNWidgets(4));
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(_ran, ['remove']);
    }, variant: pointer);

    testWidgets('without a position: over the widget; Esc closes', (t) async {
      await _pump(t);
      unawaited(showActions(_anchor, _actions()));
      await t.pumpAndSettle();
      final anchor = t.getRect(find.byType(InkWell).first);
      expect(
        t.getRect(_item('Play')).overlaps(anchor.inflate(10)),
        isTrue,
        reason: 'near the anchor',
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(_ran, isEmpty);
    }, variant: pointer);

    testWidgets('right-click opens it at the pointer', (t) async {
      await _pump(t);
      final at = t.getCenter(find.text('card'));
      await t.tapAt(
        at,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNWidgets(4));
      expect(t.getTopLeft(_item('Play')).dx, closeTo(at.dx, 1));
      expect(_taps, 0);
    }, variant: pointer);

    testWidgets('a held mouse button does not open it', (t) async {
      await _pump(t);
      final g = await t.startGesture(
        t.getCenter(find.text('card')),
        kind: PointerDeviceKind.mouse,
      );
      await t.pump(const Duration(seconds: 1));
      await g.up();
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      expect(_taps, 1);
    }, variant: pointer);

    for (final (name, key, shift) in [
      ('Menu key', LogicalKeyboardKey.contextMenu, false),
      ('Shift+F10', LogicalKeyboardKey.f10, true),
    ]) {
      testWidgets('$name opens it for the focused card', (t) async {
        await _pump(t);
        Future<void> press() async {
          if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyEvent(key);
          if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await t.pumpAndSettle();
        }

        await press();
        expect(find.byType(PopupMenuItem<int>), findsNothing, reason: 'idle');
        _focus.requestFocus();
        await t.pump();
        await press();
        expect(find.byType(PopupMenuItem<int>), findsNWidgets(4));
        expect(_built, 1);
      }, variant: pointer);
    }

    for (final shape in ShapeMode.values) {
      testWidgets('fits a small window at large text (${shape.name})', (
        t,
      ) async {
        useView(t, const Size(360, 480), textScale: 2);
        await _pump(t, shape: shape);
        unawaited(showActions(_anchor, _actions(), at: const Offset(340, 460)));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }, variant: pointer);
    }
  });
}
