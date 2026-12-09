enum ReadingMode {
  original('Original'),
  sepia('Sepia'),
  night('Night');

  const ReadingMode(this.label);

  final String label;
}

enum ScrollLayout {
  vertical('Continuous'),
  horizontal('Page swipe');

  const ScrollLayout(this.label);

  final String label;
}

enum AppThemeMode {
  system('System'),
  light('Light'),
  dark('Dark');

  const AppThemeMode(this.label);

  final String label;
}

/// Global display settings. The default constructor is the factory default.
final class ReaderSettings {
  const ReaderSettings({
    this.readingMode = ReadingMode.original,
    this.scrollLayout = ScrollLayout.vertical,
    this.pageGap = 8,
    this.fontSize = 18,
    this.themeMode = AppThemeMode.system,
  });

  static const double spacingStep = 4;
  static const double maxSpacing = 48;
  static const double minFontSize = 12;
  static const double maxFontSize = 32;

  final ReadingMode readingMode;
  final ScrollLayout scrollLayout;

  /// Gap between pages, in logical pixels.
  final double pageGap;

  /// Used by the plain-text reader only.
  final double fontSize;
  final AppThemeMode themeMode;

  ReaderSettings copyWith({
    ReadingMode? readingMode,
    ScrollLayout? scrollLayout,
    double? pageGap,
    double? fontSize,
    AppThemeMode? themeMode,
  }) {
    return ReaderSettings(
      readingMode: readingMode ?? this.readingMode,
      scrollLayout: scrollLayout ?? this.scrollLayout,
      pageGap: (pageGap ?? this.pageGap).clamp(0, maxSpacing).toDouble(),
      fontSize: (fontSize ?? this.fontSize)
          .clamp(minFontSize, maxFontSize)
          .toDouble(),
      themeMode: themeMode ?? this.themeMode,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReaderSettings &&
      other.readingMode == readingMode &&
      other.scrollLayout == scrollLayout &&
      other.pageGap == pageGap &&
      other.fontSize == fontSize &&
      other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(
        readingMode,
        scrollLayout,
        pageGap,
        fontSize,
        themeMode,
      );
}

abstract interface class SettingsRepository {
  ReaderSettings load();

  Future<void> save(ReaderSettings settings);

  Future<void> reset();
}
