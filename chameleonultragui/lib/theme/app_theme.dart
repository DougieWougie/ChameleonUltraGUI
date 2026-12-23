import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Corner radius of the large surfaces (cards, sheets and dialogs).
const double kCardRadius = 24;

/// The app theme: Material 3 Expressive where material_ui supports it, with
/// matching shapes for the components it does not cover yet.
ThemeData buildAppTheme(Color seed, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
  );
  final iconBrightness = brightness == Brightness.light
      ? Brightness.dark
      : Brightness.light;
  const expressive = StyleVariant.material3Expressive;
  const rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(kCardRadius)),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    typography: Typography.material2025(colorScheme: scheme),
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarThemeData(
      backgroundColor: scheme.surface,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: scheme.surface,
        statusBarBrightness: brightness,
        statusBarIconBrightness: iconBrightness,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      margin: EdgeInsets.zero,
      shape: rounded,
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: const DialogThemeData(shape: rounded),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    filledButtonTheme: const FilledButtonThemeData(variant: expressive),
    elevatedButtonTheme: const ElevatedButtonThemeData(variant: expressive),
    outlinedButtonTheme: const OutlinedButtonThemeData(variant: expressive),
    textButtonTheme: const TextButtonThemeData(variant: expressive),
    iconButtonTheme: const IconButtonThemeData(variant: expressive),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      variant: expressive,
    ),
    // ignore: deprecated_member_use
    progressIndicatorTheme: const ProgressIndicatorThemeData(year2023: false),
    // ignore: deprecated_member_use
    sliderTheme: const SliderThemeData(year2023: false),
  );
}
