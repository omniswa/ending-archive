import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/catalog_query.dart';
import '../catalog_controller.dart';

Future<void> showSortFilterSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const _SortFilterSheet(),
  );
}

class _SortFilterSheet extends ConsumerWidget {
  const _SortFilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(catalogQueryProvider);
    final controller = ref.read(catalogQueryProvider.notifier);
    final titleStyle = Theme.of(context).textTheme.titleMedium;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sort by', style: titleStyle),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final sort in BookSort.values)
                  ChoiceChip(
                    label: Text(sort.label),
                    selected: query.sort == sort,
                    onSelected: (_) => controller.sort(sort),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Show', style: titleStyle),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final filter in BookFilter.values)
                  ChoiceChip(
                    label: Text(switch (filter) {
                      BookFilter.all => 'All',
                      BookFilter.downloaded => 'Downloaded',
                      _ => filter.label,
                    }),
                    selected: query.filter == filter,
                    onSelected: (_) => controller.filter(filter),
                  ),
              ],
            ),
            if (query.filter == BookFilter.lastRead)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Last Read is ordered by when you last opened it.'),
              ),
          ],
        ),
      ),
    );
  }
}
