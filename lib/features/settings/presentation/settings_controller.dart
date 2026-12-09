import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../data/prefs_settings_repository.dart';
import '../domain/reader_settings.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => PrefsSettingsRepository(ref.watch(preferencesProvider)),
);

final settingsProvider =
    NotifierProvider<SettingsController, ReaderSettings>(
  SettingsController.new,
);

class SettingsController extends Notifier<ReaderSettings> {
  @override
  ReaderSettings build() => ref.watch(settingsRepositoryProvider).load();

  void update(ReaderSettings Function(ReaderSettings current) change) {
    state = change(state);
    unawaited(ref.read(settingsRepositoryProvider).save(state));
  }

  void reset() {
    state = const ReaderSettings();
    unawaited(ref.read(settingsRepositoryProvider).reset());
  }
}
