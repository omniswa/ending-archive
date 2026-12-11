import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/presentation/my_book.dart';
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
        ?.copyWith(fontStyle: FontStyle.normal, fontWeight: FontWeight.w600);

    return NavigationDrawer(
      selectedIndex: index < 0 ? null : index,
      onDestinationSelected: (selected) {
        final navigator = Navigator.of(context)..pop();
        if (selected < _views.length) {
          ref.read(catalogQueryProvider.notifier).filter(_views[selected]);
        } else if (selected == _views.length) {
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const MyBooksScreen()),
          );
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
        const NavigationDrawerDestination(
          icon: Icon(Icons.bookmarks_outlined),
          label: Text('My Books'),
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
    final isDark = switch (themeMode) {
      AppThemeMode.system => Theme.of(context).brightness == Brightness.dark,
      AppThemeMode.light => false,
      AppThemeMode.dark => true,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('APP THEME', style: Theme.of(context).textTheme.titleSmall),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Dark mode'),
            value: isDark,
            onChanged: (value) => controller.update(
              (settings) => settings.copyWith(
                themeMode: value ? AppThemeMode.dark : AppThemeMode.light,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
