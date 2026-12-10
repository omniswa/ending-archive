import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../settings/domain/reader_settings.dart';
import '../../../settings/presentation/about_screen.dart';
import '../../../settings/presentation/settings_controller.dart';
import '../../domain/catalog_query.dart';
import '../catalog_controller.dart';

class ArchiveDrawer extends ConsumerWidget {
  const ArchiveDrawer({super.key});

  static const List<BookFilter> _views = [
    BookFilter.all,
    BookFilter.downloaded,
    BookFilter.inProgress,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(catalogQueryProvider.select((q) => q.filter));
    final index = _views.indexOf(filter);
    final titleStyle = Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontStyle: FontStyle.italic);

    return NavigationDrawer(
      selectedIndex: index < 0 ? null : index,
      onDestinationSelected: (selected) {
        final navigator = Navigator.of(context)..pop();
        if (selected < _views.length) {
          ref.read(catalogQueryProvider.notifier).filter(_views[selected]);
        } else {
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
          );
        }
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 16, 16),
          child: Row(
            children: [
              Icon(Icons.auto_stories_outlined, color: titleStyle?.color),
              const SizedBox(width: 8),
              Text('Ending Archive', style: titleStyle),
            ],
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.menu_book_outlined),
          label: Text('All Books'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.download_done_outlined),
          label: Text('Downloaded'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.play_lesson_outlined),
          label: Text('In Progress'),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 28, vertical: 8),
          child: Divider(),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.inventory_2_outlined),
          label: Text('About & Storage'),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 28, vertical: 8),
          child: Divider(),
        ),
        const _ThemeControl(),
      ],
    );
  }
}

class _ThemeControl extends ConsumerWidget {
  const _ThemeControl();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      settingsProvider.select((settings) => settings.themeMode),
    );
    final controller = ref.read(settingsProvider.notifier);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('APP THEME', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final mode in AppThemeMode.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: mode == themeMode
                      ? FilledButton.icon(
                          onPressed: () => controller.update(
                            (settings) => settings.copyWith(themeMode: mode),
                          ),
                          icon: Icon(_themeIcon(mode)),
                          label: Text(mode.label),
                        )
                      : OutlinedButton.icon(
                          onPressed: () => controller.update(
                            (settings) => settings.copyWith(themeMode: mode),
                          ),
                          icon: Icon(_themeIcon(mode)),
                          label: Text(mode.label),
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static IconData _themeIcon(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.system => Icons.brightness_auto_outlined,
      AppThemeMode.light => Icons.light_mode_outlined,
      AppThemeMode.dark => Icons.dark_mode_outlined,
    };
  }
}
