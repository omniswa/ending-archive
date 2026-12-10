import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/reader_settings.dart';

class PrefsSettingsRepository implements SettingsRepository {
  const PrefsSettingsRepository(this._prefs);

  static const String storageKey = 'reader_settings';

  final SharedPreferencesWithCache _prefs;

  @override
  ReaderSettings load() {
    const defaults = ReaderSettings();
    final raw = _prefs.getString(storageKey);
    if (raw == null) return defaults;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return defaults;

      T pick<T extends Enum>(List<T> values, String key, T fallback) =>
          values.asNameMap()[json[key]] ?? fallback;
      double? number(String key) {
        final value = json[key];
        return value is num ? value.toDouble() : null;
      }

      return defaults.copyWith(
        readingMode: pick(
          ReadingMode.values,
          'readingMode',
          defaults.readingMode,
        ),
        scrollLayout: pick(
          ScrollLayout.values,
          'scrollLayout',
          defaults.scrollLayout,
        ),
        themeMode: pick(AppThemeMode.values, 'themeMode', defaults.themeMode),
        textAlignment: pick(
          TextAlignment.values,
          'textAlignment',
          defaults.textAlignment,
        ),
        pageGap: number('pageGap'),
        fontSize: number('fontSize'),
      );
    } on FormatException {
      return defaults;
    }
  }

  @override
  Future<void> save(ReaderSettings settings) {
    return _prefs.setString(
      storageKey,
      jsonEncode({
        'readingMode': settings.readingMode.name,
        'scrollLayout': settings.scrollLayout.name,
        'pageGap': settings.pageGap,
        'fontSize': settings.fontSize,
        'textAlignment': settings.textAlignment.name,
        'themeMode': settings.themeMode.name,
      }),
    );
  }

  @override
  Future<void> reset() => _prefs.remove(storageKey);
}
