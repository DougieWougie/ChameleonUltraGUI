import 'package:flutter/material.dart' as legacy;
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:material_ui/material_ui.dart';

/// [ColorPicker] is still built on the Material library inside Flutter, whose
/// widgets insist on that library's theme, strings and Material surface.
class AppColorPicker extends StatelessWidget {
  const AppColorPicker({
    super.key,
    required this.pickerColor,
    required this.onColorChanged,
    this.pickerAreaHeightPercent = 1,
  });

  final Color pickerColor;
  final ValueChanged<Color> onColorChanged;
  final double pickerAreaHeightPercent;

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return MaterialUiCompatibilityBridge(
      child: legacy.Material(
        type: legacy.MaterialType.transparency,
        child: ColorPicker(
          pickerColor: pickerColor,
          onColorChanged: onColorChanged,
          pickerAreaHeightPercent: pickerAreaHeightPercent,
        ),
      ),
    );
  }
}
