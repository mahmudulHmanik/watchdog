import 'package:material_ui/material_ui.dart';

import '../layout/adaptive.dart';

/// Widest picker sheet on a tablet.
const _tabletSheet = 640.0;

/// A picker: a bottom sheet on touch, a centred dialog on pointer platforms,
/// both on the root navigator (above the shell chrome). [isScrollControlled]
/// and [useSafeArea] shape the sheet; [maxWidth] caps the dialog.
Future<T?> showAdaptivePanel<T>(
  BuildContext c, {
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  double maxWidth = 560,
}) {
  if (!isPointer(c)) {
    return showModalBottomSheet<T>(
      context: c,
      useRootNavigator: true,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      // Phones keep the full width (the theme's constraint).
      constraints: isPhone(c)
          ? null
          : const BoxConstraints(maxWidth: _tabletSheet),
      builder: builder,
    );
  }
  return showDialog<T>(
    context: c,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      constraints: BoxConstraints(maxWidth: maxWidth),
      clipBehavior: Clip.antiAlias,
      // The same width whatever the content; the height follows it.
      child: SizedBox(
        width: maxWidth,
        child: Builder(builder: builder),
      ),
    ),
  );
}
