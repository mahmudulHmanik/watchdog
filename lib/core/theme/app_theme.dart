import 'package:material_ui/material_ui.dart';

import '../layout/adaptive.dart';
import 'palettes.dart';

/// Extra palette tokens for custom widgets. One shape language: pills and
/// soft rounded corners, thin borders.
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens(this.palette);
  final AppPalette palette;

  Color get badge => palette.bar.withValues(alpha: 0.9);
  Color get okBg => palette.ok.withValues(alpha: 0.18);
  Color get hi => palette.highlight;
  Color get border => palette.border;
  Color get accent => palette.accent;

  /// Corner radius for cards/thumbs (pass 999 for a pill).
  BorderRadius radius([double r = 12]) => BorderRadius.circular(r);

  /// Selected look: highlight fill and a 1 px accent border.
  BoxDecoration selected({double r = 12}) => BoxDecoration(
    color: palette.highlight,
    border: Border.all(color: palette.accent),
    borderRadius: radius(r),
  );

  BoxDecoration plain({double r = 12, Color? color}) => BoxDecoration(
    color: color,
    border: Border.all(color: palette.border),
    borderRadius: radius(r),
  );

  @override
  AppTokens copyWith() => this;
  @override
  AppTokens lerp(AppTokens? other, double t) => other ?? this;
}

extension AppTokensX on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
}

/// Bundled family (assets/fonts, variable). Scripts Inter lacks fall through
/// to the system fonts.
const _family = 'Inter';

/// Builds the Material 3 theme for [p].
ThemeData buildTheme(AppPalette p) {
  final scheme = ColorScheme(
    brightness: p.dark ? Brightness.dark : Brightness.light,
    primary: p.accent,
    onPrimary: p.onAccent,
    secondary: p.accent,
    onSecondary: p.onAccent,
    tertiary: p.ok,
    onTertiary: p.onAccent,
    error: p.error,
    onError: p.onAccent,
    surface: p.bg,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    surfaceContainerLowest: p.bar,
    surfaceContainerLow: p.card,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.highlight,
    surfaceContainerHighest: p.highlight,
    outline: p.border,
    outlineVariant: p.border,
  );

  const pill = StadiumBorder();
  final card = BorderRadius.circular(16);
  final plainBorder = BorderSide(color: p.border);
  final selectedBorder = BorderSide(color: p.accent);
  final ring = BorderSide(color: p.accent, width: 2);
  // Keyboard focus shows a 2 px accent ring; [base] is the resting border.
  WidgetStateProperty<BorderSide?> side(
    BorderSide? base, {
    bool pick = false,
  }) => WidgetStateProperty.resolveWith(
    (st) => st.contains(WidgetState.focused)
        ? ring
        : pick && st.contains(WidgetState.selected)
        ? selectedBorder
        : base,
  );
  // For themes whose style replaces the ambient one: the font must come along.
  TextStyle label(Color c, {double size = 12, FontWeight? weight}) => TextStyle(
    fontFamily: _family,
    fontSize: size,
    fontWeight: weight ?? FontWeight.w400,
    color: c,
  );
  // Disabled controls fade, like Material's own.
  Color dim(Set<WidgetState> st, Color c) =>
      st.contains(WidgetState.disabled) ? c.withValues(alpha: 0.38) : c;
  final indicatorColor = p.highlight;
  final floating = RoundedRectangleBorder(
    borderRadius: card,
    side: plainBorder,
  );

  return ThemeData(
    useMaterial3: true,
    extensions: [AppTokens(p)],
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    fontFamily: _family,
    appBarTheme: AppBarThemeData(
      backgroundColor: p.bar,
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: p.bar,
      indicatorColor: indicatorColor,
      indicatorShape: pill,
      iconTheme: WidgetStateProperty.resolveWith(
        (st) => IconThemeData(
          color: st.contains(WidgetState.selected) ? p.accent : p.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (st) => TextStyle(
          fontSize: 12,
          fontWeight: st.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
          color: st.contains(WidgetState.selected) ? p.accent : p.muted,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: p.bar,
      elevation: 0,
      minWidth: Dim.rail,
      labelType: NavigationRailLabelType.all,
      useIndicator: true,
      indicatorColor: indicatorColor,
      indicatorShape: pill,
      selectedIconTheme: IconThemeData(color: p.accent),
      unselectedIconTheme: IconThemeData(color: p.muted),
      selectedLabelTextStyle: label(p.accent, weight: FontWeight.w600),
      unselectedLabelTextStyle: label(p.muted),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.bar,
      elevation: 0,
      width: Dim.guide,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
      ),
      endShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
      ),
    ),
    navigationDrawerTheme: NavigationDrawerThemeData(
      backgroundColor: p.bar,
      elevation: 0,
      indicatorColor: indicatorColor,
      indicatorShape: pill,
      iconTheme: WidgetStateProperty.resolveWith(
        (st) => IconThemeData(
          color: st.contains(WidgetState.selected) ? p.accent : p.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (st) => st.contains(WidgetState.selected)
            ? label(p.accent, size: 14, weight: FontWeight.w600)
            : label(p.text, size: 14),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      shape: floating,
      iconColor: p.muted,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.card),
        shape: WidgetStatePropertyAll(floating),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: p.highlight,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(12),
      ),
      textStyle: label(p.text),
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: const Radius.circular(8),
      thumbColor: WidgetStateProperty.resolveWith(
        (st) =>
            st.contains(WidgetState.hovered) || st.contains(WidgetState.dragged)
            ? p.muted
            : p.border,
      ),
      trackColor: WidgetStatePropertyAll(p.bar),
      trackBorderColor: WidgetStatePropertyAll(p.border),
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: card, side: plainBorder),
    ),
    chipTheme: ChipThemeData(
      shape: pill,
      backgroundColor: p.card,
      selectedColor: p.accent,
      checkmarkColor: p.onAccent,
      labelStyle: label(p.text, size: 14, weight: FontWeight.w500),
      secondaryLabelStyle: label(p.onAccent, size: 14, weight: FontWeight.w500),
      showCheckmark: false,
      side: WidgetStateBorderSide.resolveWith(
        (st) => st.contains(WidgetState.focused)
            ? ring
            : st.contains(WidgetState.selected)
            ? selectedBorder
            : plainBorder,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: p.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: plainBorder,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: plainBorder,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: selectedBorder,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(pill),
        side: side(null),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(pill),
        side: side(null),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(pill),
        side: side(plainBorder),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(pill),
        side: side(null),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(pill),
        side: side(plainBorder, pick: true),
        backgroundColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected)
              ? p.highlight
              : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? p.text : p.muted,
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (st) =>
            dim(st, st.contains(WidgetState.selected) ? p.onAccent : p.muted),
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (st) =>
            dim(st, st.contains(WidgetState.selected) ? p.accent : p.highlight),
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (st) => dim(
          st,
          st.contains(WidgetState.selected) ? Colors.transparent : p.muted,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: card),
      selectedColor: p.accent,
      iconColor: p.muted,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: plainBorder,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      constraints: const BoxConstraints(maxWidth: double.infinity),
      backgroundColor: p.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.highlight,
      contentTextStyle: TextStyle(color: p.text),
      shape: RoundedRectangleBorder(borderRadius: card),
    ),
    dividerTheme: DividerThemeData(color: p.border, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
  );
}
