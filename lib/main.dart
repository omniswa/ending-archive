import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/di/providers.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/archive_message.dart';
import 'features/settings/data/prefs_settings_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    developer.log(
      'Flutter framework error',
      error: details.exception,
      stackTrace: details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    developer.log('Uncaught error', error: error, stackTrace: stack);
    return true;
  };

  await _start();
}

Future<void> _start() async {
  try {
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
        retry: (retryCount, error) => null,
        overrides: [
          documentsDirectoryProvider.overrideWithValue(documents),
          databaseProvider.overrideWithValue(database),
          preferencesProvider.overrideWithValue(preferences),
        ],
        child: const EndingArchiveApp(),
      ),
    );
  } on Object catch (error, stack) {
    developer.log('Startup failed', error: error, stackTrace: stack);
    runApp(_StartupFailure(onRetry: _start));
  }
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: Scaffold(
        body: ArchiveMessage(
          icon: Icons.error_outline,
          title: 'Ending Archive could not start',
          message:
              'Its local storage could not be opened. Try again, and if it '
              'keeps happening, restart the app.',
          actionLabel: 'Try again',
          onAction: () => unawaited(onRetry()),
        ),
      ),
    );
  }
}
