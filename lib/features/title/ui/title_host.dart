/// How other code finds the title page that is on screen: to play in it, or to
/// replace it (closing its player first) when another title is wanted.
library;

import 'package:material_ui/material_ui.dart';
import 'package:watchdog/features/player/playback_scope.dart';
import 'package:watchdog/features/shell/shell_nav.dart' show titleRouteName;

/// A title page that can play in place ([PlaybackHost]) and hand its route over.
abstract interface class TitlePageHost implements PlaybackHost {
  /// The title this page shows; 0 or less for a page of ad-hoc local files.
  int get titleId;

  /// This page is the top route of its navigator.
  bool get isTop;

  /// Closes the player (waits for its teardown), then replaces this page with
  /// [page]. Does nothing when it is already going.
  Future<void> replaceWith(Widget page);
}

/// The route of a title page. The shell watches the name.
Route<void> titleRoute(Widget page) => MaterialPageRoute<void>(
  settings: const RouteSettings(name: titleRouteName),
  builder: (_) => page,
);

final _pages = Expando<List<TitlePageHost>>('title pages');

/// Called by a page for the navigator it lives in.
void registerTitleHost(NavigatorState navigator, TitlePageHost host) {
  (_pages[navigator] ??= []).add(host);
}

void unregisterTitleHost(NavigatorState navigator, TitlePageHost host) {
  _pages[navigator]?.remove(host);
}

/// The title page that [context] sits in, or else the one that covers the
/// navigator [context] belongs to (cards act on the navigator's context, which
/// is above its pages). Null when there is none.
TitlePageHost? titlePageAbove(BuildContext context) {
  final scope = PlaybackScope.maybeOf(context);
  if (scope is TitlePageHost) return scope;
  final navigator = Navigator.maybeOf(context);
  if (navigator == null) return null;
  for (final h in (_pages[navigator] ?? const <TitlePageHost>[]).reversed) {
    if (h.isTop) return h;
  }
  return null;
}
