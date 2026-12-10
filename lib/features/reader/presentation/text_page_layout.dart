import 'package:material_ui/material_ui.dart';

abstract final class TextPageLayout {
  static const double sideInset = 20;
  static const double verticalInset = 72;

  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: sideInset,
    vertical: verticalInset,
  );

  static double contentWidth(double viewportWidth) =>
      (viewportWidth - padding.horizontal)
          .clamp(1.0, double.infinity)
          .toDouble();

  static double contentHeight(double viewportHeight) =>
      (viewportHeight - padding.vertical)
          .clamp(1.0, double.infinity)
          .toDouble();
}
