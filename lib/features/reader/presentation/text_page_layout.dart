import 'package:material_ui/material_ui.dart';

/// Single source of truth for the text page geometry. Pagination measures the
/// content box derived from [padding]; the reader draws pages with the same
/// [padding], so the two cannot drift apart.
abstract final class TextPageLayout {
  static const double sideInset = 20;
  static const double verticalInset = 72;

  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: sideInset,
    vertical: verticalInset,
  );

  /// Width available to text on a page of [viewportWidth].
  static double contentWidth(double viewportWidth) =>
      (viewportWidth - padding.horizontal)
          .clamp(1.0, double.infinity)
          .toDouble();

  /// Height available to text on a page of [viewportHeight].
  static double contentHeight(double viewportHeight) =>
      (viewportHeight - padding.vertical)
          .clamp(1.0, double.infinity)
          .toDouble();
}
