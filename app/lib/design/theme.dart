import 'package:material_ui/material_ui.dart';

import 'tokens.g.dart';

/// The Material 3 theme. Every value comes from design/tokens/tokens.json.
ThemeData shadowTheme(Brightness brightness) {
  final light = brightness == Brightness.light;
  final scheme = light ? kLightScheme : kDarkScheme;
  const button = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(kSizeButton, kSizeButton)),
    shape: WidgetStatePropertyAll(StadiumBorder()),
  );
  return ThemeData(
    colorScheme: scheme,
    textTheme: kTextTheme,
    extensions: [light ? MapColors.light : MapColors.dark],
    // 48 to touch around a button of 40, on every platform.
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    filledButtonTheme: const FilledButtonThemeData(style: button),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: button),
    segmentedButtonTheme: const SegmentedButtonThemeData(style: button),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kRadiusSmall),
      ),
    ),
    // The current Material 3 slider: a thick track and an upright handle.
    // ignore: deprecated_member_use
    sliderTheme: const SliderThemeData(year2023: false),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

extension MapTheme on BuildContext {
  /// Colours Material 3 has no role for: the map and the light.
  MapColors get mapColors => Theme.of(this).extension<MapColors>()!;
}
