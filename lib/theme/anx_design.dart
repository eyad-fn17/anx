/// The app's design system: the surfaces, lines and shapes of the Anx UI
/// component preview (examples/reader_ui), applied to the whole app.
library;

import 'package:flutter/material.dart';

abstract final class AnxRadius {
  static const cover = 10.0;
  static const control = 16.0;
  static const panel = 22.0;
  static const sheet = 30.0;
}

/// Neutral surfaces with the person's accent. The accent only marks what can be
/// pressed or is selected, so book covers stay the most colourful thing.
ColorScheme anxColorScheme(
  Color accent,
  Brightness brightness, {
  bool trueBlack = false,
}) {
  final dark = brightness == Brightness.dark;
  Color pick(int light, int night) => Color(dark ? night : light);
  final canvas = dark && trueBlack ? Colors.black : pick(0xFFF8F9FB, 0xFF121315);
  final panel = pick(0xFFFFFFFF, trueBlack ? 0xFF121214 : 0xFF1D1E23);
  return ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  ).copyWith(
    surface: canvas,
    onSurface: pick(0xFF181B24, 0xFFF5F6FB),
    onSurfaceVariant: pick(0xFF606574, 0xFFBEC1CC),
    surfaceContainerLowest: panel,
    surfaceContainerLow: panel,
    surfaceContainer: panel,
    surfaceContainerHigh: pick(0xFFF1F3F7, 0xFF25262C),
    surfaceContainerHighest: pick(0xFFE9ECF2, 0xFF30313A),
    outline: pick(0xFF9A9FAD, 0xFF777A88),
    outlineVariant: pick(0xFFE2E4EA, 0xFF34353D),
    surfaceTint: Colors.transparent,
  );
}

/// Component shapes and styles on top of [base] and its colour scheme.
ThemeData anxTheme(ThemeData base, {required bool eink}) {
  final c = base.colorScheme;
  // E-ink has no shades to separate surfaces, so lines are solid.
  final line = eink ? c.onSurface : c.outlineVariant;
  final side = BorderSide(color: line);
  RoundedRectangleBorder rounded(double radius, [BorderSide? border]) =>
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: border ?? BorderSide.none,
      );
  final button = ButtonStyle(
    shape: WidgetStatePropertyAll(rounded(AnxRadius.control)),
    minimumSize: const WidgetStatePropertyAll(Size(48, 44)),
  );
  final indicator = eink ? Colors.black12 : c.primary.withValues(alpha: .14);
  WidgetStateProperty<TextStyle?> navLabel() =>
      WidgetStateProperty.resolveWith((states) {
        final on = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11,
          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
          color: on ? c.onSurface : c.onSurfaceVariant,
        );
      });

  return base.copyWith(
    scaffoldBackgroundColor: c.surface,
    canvasColor: c.surfaceContainer,
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: c.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.surfaceContainer,
      elevation: 0,
      shape: rounded(AnxRadius.panel, side),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainer,
      shape: rounded(AnxRadius.sheet, side),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AnxRadius.sheet),
        ),
        side: eink ? side : BorderSide.none,
      ),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: c.surface),
    filledButtonTheme: FilledButtonThemeData(style: button),
    elevatedButtonTheme: ElevatedButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    textButtonTheme: TextButtonThemeData(style: button),
    // Only `border`, so fields that ask for no border still get none.
    inputDecorationTheme: InputDecorationThemeData(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AnxRadius.control),
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: rounded(AnxRadius.control),
      iconColor: c.onSurfaceVariant,
      selectedTileColor: indicator,
    ),
    chipTheme: base.chipTheme.copyWith(shape: StadiumBorder(side: side)),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceContainer,
      shape: rounded(AnxRadius.control, side),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: rounded(AnxRadius.control),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: eink ? 0 : 2,
      shape: rounded(AnxRadius.control, eink ? side : null),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      elevation: 0,
      backgroundColor: Colors.transparent,
      indicatorColor: indicator,
      labelTextStyle: navLabel(),
    ),
    navigationRailTheme: NavigationRailThemeData(indicatorColor: indicator),
    dividerTheme: DividerThemeData(color: line),
    tabBarTheme: base.tabBarTheme.copyWith(dividerColor: Colors.transparent),
  );
}
