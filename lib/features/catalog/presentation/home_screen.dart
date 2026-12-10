import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/archive_message.dart';
import '../../library/domain/library_book.dart';
import '../../library/presentation/library_controller.dart';
import '../../library/presentation/open_book.dart';
import '../domain/catalog_query.dart';
import '../domain/catalog_repository.dart';
import 'catalog_controller.dart';
import 'widgets/archive_drawer.dart';
import 'widgets/book_card.dart';
import 'widgets/sort_filter_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _search = TextEditingController();
  bool _searching = false;
  bool _opening = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching) {
      _search.clear();
      ref.read(catalogQueryProvider.notifier).search('');
    }
  }

  IconData _filterIcon(BookFilter filter) {
    return switch (filter) {
      BookFilter.all => Icons.auto_stories_outlined,
      BookFilter.downloaded => Icons.download_done_outlined,
      BookFilter.unread => Icons.mark_email_unread_outlined,
      BookFilter.inProgress => Icons.play_lesson_outlined,
      BookFilter.lastRead => Icons.history_outlined,
    };
  }

  Future<void> _open(LibraryBook item) async {
    if (_opening) return;
    _opening = true;
    try {
      await openBook(context, ref, item);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final books = ref.watch(visibleBooksProvider);
    final query = ref.watch(catalogQueryProvider);
    final problem = ref.watch(
      catalogProvider.select(
        (c) => c.value?.problem ?? (c.hasError ? CatalogProblem.offline : null),
      ),
    );

    return Scaffold(
      drawer: const ArchiveDrawer(),
      appBar: AppBar(
        titleSpacing: 0,
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Title or author',
                  border: InputBorder.none,
                ),
                onChanged: ref.read(catalogQueryProvider.notifier).search,
              )
            : Row(
                children: [
                  Icon(_filterIcon(query.filter)),
                  const SizedBox(width: 8),
                  Text(
                    query.filter == BookFilter.all
                        ? 'Ending Archive'
                        : query.filter.label,
                  ),
                ],
              ),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          IconButton(
            tooltip: 'Sort and filter',
            icon: const Icon(Icons.tune),
            onPressed: () => showSortFilterSheet(context),
          ),
        ],
      ),
      body: Column(
        children: [
          if (problem != null && books.hasValue)
            _OfflineBanner(message: problem.bannerText),
          Expanded(
            child: RefreshIndicator(
              onRefresh: ref.read(catalogProvider.notifier).refresh,
              child: books.when(
                skipLoadingOnReload: true,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => _Scrollable(
                  child: ArchiveMessage(
                    icon: Icons.cloud_off_outlined,
                    title: 'The archive is closed',
                    message: '$error',
                    actionLabel: 'Try again',
                    onAction: ref.read(catalogProvider.notifier).refresh,
                  ),
                ),
                data: (items) => _buildGrid(items, query),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<LibraryBook> items, CatalogQuery query) {
    if (items.isEmpty) {
      return _Scrollable(
        child: ArchiveMessage(
          icon: Icons.auto_stories_outlined,
          title: 'Nothing on this shelf',
          message: query.search.isNotEmpty
              ? 'No title or author matches "${query.search}".'
              : 'No books match this view. Pull down to sync.',
        ),
      );
    }
    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        childAspectRatio: 0.66,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return BookCard(
          key: ValueKey(item.book.id),
          item: item,
          onTap: () => _open(item),
          onLongPress: () => _showActions(item),
        );
      },
    );
  }

  Future<void> _showActions(LibraryBook item) {
    final library = ref.read(libraryProvider.notifier);
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(item.book.title),
              subtitle: Text(item.book.author),
            ),
            const Divider(),
            if (!item.isDownloaded || item.updateAvailable)
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: Text(item.isDownloaded ? 'Update copy' : 'Download'),
                onTap: () {
                  Navigator.pop(sheet);
                  unawaited(showDownloadSheet(context, item.book));
                },
              ),
            if (item.isDownloaded)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove download'),
                onTap: () {
                  Navigator.pop(sheet);
                  unawaited(library.deleteDownload(item.book.id));
                },
              ),
            if (!item.isUnread)
              ListTile(
                leading: const Icon(Icons.restart_alt),
                title: const Text('Reset reading progress'),
                onTap: () {
                  Navigator.pop(sheet);
                  unawaited(library.resetProgress(id: item.book.id));
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _Scrollable extends StatelessWidget {
  const _Scrollable({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(message),
    );
  }
}
