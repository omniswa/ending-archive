import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/di/providers.dart';
import 'features/settings/data/prefs_settings_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();

  final documents = await getApplicationDocumentsDirectory();
  final database = await AppDatabase.open(documents);
  final preferences = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: {PrefsSettingsRepository.storageKey},
    ),
  );

  runApp(
    ProviderScope(
      // Failures are surfaced to the reader with explicit retry actions.
      retry: (retryCount, error) => null,
      overrides: [
        documentsDirectoryProvider.overrideWithValue(documents),
        databaseProvider.overrideWithValue(database),
        preferencesProvider.overrideWithValue(preferences),
      ],
      child: const EndingArchiveApp(),
    ),
  );
}
