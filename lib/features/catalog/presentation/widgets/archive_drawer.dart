import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../settings/presentation/about_screen.dart';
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
          child: Text(
            'Ending Archive',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontStyle: FontStyle.italic),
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
      ],
    );
  }
}
