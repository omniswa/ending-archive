import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../settings/domain/reader_settings.dart';

/// Page filter and matching chrome colours for a reading mode.
final class ReaderStyle {
  const ReaderStyle({
    required this.background,
    required this.paper,
    required this.chrome,
    required this.foreground,
    required this.accent,
    required this.brightness,
    this.pageFilter,
  });

  factory ReaderStyle.of(ReadingMode mode) => switch (mode) {
    ReadingMode.original => const ReaderStyle(
      background: Color(0xFFDDD5C7),
      paper: Color(0xFFFFFFFF),
      chrome: ArchivePalette.paperRaised,
      foreground: ArchivePalette.ink,
      accent: ArchivePalette.oxblood,
      brightness: Brightness.light,
    ),
    ReadingMode.sepia => const ReaderStyle(
      background: Color(0xFFD9C7A5),
      paper: Color(0xFFF8EEDB),
      chrome: Color(0xFFEBDCBD),
      foreground: Color(0xFF24170E),
      accent: Color(0xFF8A4B25),
      brightness: Brightness.light,
      pageFilter: ColorFilter.matrix(_sepia),
    ),
    ReadingMode.night => const ReaderStyle(
      background: Color(0xFF0C0A08),
      paper: Color(0xFF15110E),
      chrome: ArchivePalette.nightRaised,
      foreground: Color(0xFFFFF4DC),
      accent: ArchivePalette.brass,
      brightness: Brightness.dark,
      pageFilter: ColorFilter.matrix(_night),
    ),
  };

  /// Maps white to warm paper (248,238,219) and black to dark ink (36,23,14).
  static const List<double> _sepia = [
    0.8314, 0, 0, 0, 36, //
    0, 0.8431, 0, 0, 23, //
    0, 0, 0.8039, 0, 14, //
    0, 0, 0, 1, 0,
  ];

  /// Hue-preserving inversion: v = c - 2·luma + 1, then scaled so white becomes
  /// (21,17,14) and black becomes (255,244,220). Colour pictures keep their hue
  /// instead of turning into photographic negatives.
  static const List<double> _night = [
    0.5274, -1.3126, -0.1326, 0, 255, //
    -0.3784, -0.3832, -0.1285, 0, 244, //
    -0.3436, -1.1556, 0.6912, 0, 220, //
    0, 0, 0, 1, 0,
  ];

  final Color background;
  final Color paper;
  final Color chrome;
  final Color foreground;
  final Color accent;
  final Brightness brightness;
  final ColorFilter? pageFilter;

  ThemeData toTheme() {
    final base = brightness == Brightness.dark
        ? AppTheme.dark()
        : AppTheme.light();
    return base.copyWith(
      scaffoldBackgroundColor: background,
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        surface: chrome,
        onSurface: foreground,
        surfaceContainerLow: chrome,
        surfaceContainerHigh: chrome,
      ),
    );
  }
}
