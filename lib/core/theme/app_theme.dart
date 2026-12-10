import 'package:material_ui/material_ui.dart';

abstract final class ArchivePalette {
  static const Color paper = Color(0xFFF3EBDD);
  static const Color paperRaised = Color(0xFFFBF6EC);
  static const Color ink = Color(0xFF241C15);
  static const Color inkSoft = Color(0xFF6B5D4F);
  static const Color rule = Color(0xFFCDBEA5);
  static const Color oxblood = Color(0xFF7A2E22);

  static const Color night = Color(0xFF14100D);
  static const Color nightRaised = Color(0xFF201A15);
  static const Color parchment = Color(0xFFE8DDC8);
  static const Color parchmentSoft = Color(0xFFA8997F);
  static const Color nightRule = Color(0xFF3B3128);
  static const Color brass = Color(0xFFC9A25D);
}

abstract final class AppTheme {
  static const String serif = 'serif';
  static const String sans = 'sans-serif';

  // Static finals are initialised lazily, once. Building a ThemeData runs
  // ColorScheme.fromSeed, which is too expensive to repeat on every rebuild.
  static final ThemeData _light = _build(
    brightness: Brightness.light,
    surface: ArchivePalette.paper,
    raised: ArchivePalette.paperRaised,
    onSurface: ArchivePalette.ink,
    muted: ArchivePalette.inkSoft,
    rule: ArchivePalette.rule,
    accent: ArchivePalette.oxblood,
    onAccent: ArchivePalette.paperRaised,
  );

  static final ThemeData _dark = _build(
    brightness: Brightness.dark,
    surface: ArchivePalette.night,
    raised: ArchivePalette.nightRaised,
    onSurface: ArchivePalette.parchment,
    muted: ArchivePalette.parchmentSoft,
    rule: ArchivePalette.nightRule,
    accent: ArchivePalette.brass,
    onAccent: ArchivePalette.night,
  );

  static ThemeData light() => _light;

  static ThemeData dark() => _dark;

  static ThemeData _build({
    required Brightness brightness,
    required Color surface,
    required Color raised,
    required Color onSurface,
    required Color muted,
    required Color rule,
    required Color accent,
    required Color onAccent,
  }) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
          secondary: accent,
          onSecondary: onAccent,
          secondaryContainer: accent.withValues(alpha: 0.18),
          onSecondaryContainer: onSurface,
          surface: surface,
          onSurface: onSurface,
          onSurfaceVariant: muted,
          surfaceContainerLow: raised,
          surfaceContainer: raised,
          surfaceContainerHigh: raised,
          surfaceContainerHighest: raised,
          outline: muted,
          outlineVariant: rule,
        );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      fontFamily: sans,
    );

    TextStyle? serifStyle(TextStyle? style) => style?.copyWith(
      fontFamily: serif,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    );

    final text = base.textTheme;
    return base.copyWith(
      textTheme: text.copyWith(
        headlineSmall: serifStyle(text.headlineSmall),
        titleLarge: serifStyle(text.titleLarge),
        titleMedium: serifStyle(text.titleMedium),
        labelSmall: text.labelSmall?.copyWith(letterSpacing: 1.4),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: surface,
        foregroundColor: onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shadowColor: Colors.black26,
        scrolledUnderElevation: 1,
        titleTextStyle: TextStyle(
          fontFamily: serif,
          fontSize: 20,
          color: onSurface,
        ),
      ),
      dividerTheme: DividerThemeData(color: rule, thickness: 1, space: 1),
    );
  }
}
