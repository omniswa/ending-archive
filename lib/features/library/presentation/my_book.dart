import 'dart:developer' as developer;
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/error/failures.dart';
import '../../../core/widgets/archive_message.dart';
import '../../catalog/domain/book.dart';
import '../../catalog/domain/catalog_query.dart';
import '../../catalog/presentation/widgets/book_card.dart';
import '../domain/library_book.dart';
import 'library_controller.dart';
import 'open_book.dart';

class MyBooksScreen extends ConsumerStatefulWidget {
  const MyBooksScreen({super.key});

  @override
  ConsumerState<MyBooksScreen> createState() => _MyBooksScreenState();
}

class _MyBooksScreenState extends ConsumerState<MyBooksScreen> {
  late final TextEditingController _search;
  BookFormat? _format;
  bool _searching = false;
  bool _importing = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() => _searching = !_searching);
    if (!_searching) _search.clear();
  }

  Future<void> _importBooks() async {
    if (_importing) return;
    setState(() => _importing = true);
    List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['txt', 'pdf'],
      );
    } on Exception catch (error, stack) {
      developer.log(
        'Could not open the file picker',
        error: error,
        stackTrace: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the file picker.')),
        );
        setState(() => _importing = false);
      }
      return;
    }

    try {
      if (files.isEmpty || !mounted) return;

      var imported = 0;
      var skipped = 0;
      final failures = <String>[];
      final repository = ref.read(libraryRepositoryProvider);
      for (final picked in files) {
        final path = picked.path;
        if (path == null) {
          failures.add('${picked.name}: file access was unavailable.');
          continue;
        }
        try {
          if (await repository.importBook(File(path))) {
            imported++;
          } else {
            skipped++;
          }
        } on Failure catch (error) {
          failures.add('${p.basename(picked.name)}: ${error.message}');
        } on Object catch (error, stack) {
          developer.log(
            'Could not import ${picked.name}',
            error: error,
            stackTrace: stack,
          );
          failures.add('${p.basename(picked.name)}: import failed.');
        }
      }

      await ref.read(libraryProvider.notifier).reload();
      if (!mounted) return;
      final summary = <String>[
        if (imported > 0) 'Added $imported ${imported == 1 ? 'book' : 'books'}',
        if (skipped > 0)
          'Skipped $skipped duplicate ${skipped == 1 ? 'file' : 'files'}',
        if (failures.isNotEmpty)
          '${failures.length} ${failures.length == 1 ? 'file' : 'files'} failed',
      ];
      final message = imported == 0 && skipped == 0 && failures.isNotEmpty
          ? failures.first
          : '${summary.join('; ')}.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
      );
    } on Exception catch (error, stack) {
      developer.log(
        'Could not finish importing books',
        error: error,
        stackTrace: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not refresh your books.')),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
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

  Future<void> _remove(LibraryBook item) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove book?'),
        content: Text('"${item.book.title}" will be removed from this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) return;
    await ref.read(libraryProvider.notifier).deleteDownload(item.book.id);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final query = CatalogQuery(search: _search.text);

    return Scaffold(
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
                onChanged: (_) => setState(() {}),
              )
            : const Text('My Books'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          IconButton(
            tooltip: 'Import books',
            onPressed: _importing ? null : _importBooks,
            icon: _importing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(child: _formatButton('All', null)),
                const SizedBox(width: 8),
                Expanded(child: _formatButton('PDF', BookFormat.pdf)),
                const SizedBox(width: 8),
                Expanded(child: _formatButton('TXT', BookFormat.text)),
              ],
            ),
          ),
          Expanded(
            child: library.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => ArchiveMessage(
                icon: Icons.error_outline,
                title: 'Your books could not be loaded',
                message: '$error',
                actionLabel: 'Try again',
                onAction: () => ref.read(libraryProvider.notifier).reload(),
              ),
              data: (records) => _buildGrid(
                records.values.where((item) => item.isImported).toList(),
                query,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _formatButton(String label, BookFormat? format) {
    final selected = _format == format;

    void onPressed() => setState(() => _format = format);

    return SizedBox(
      height: 36,
      child: selected
          ? FilledButton(onPressed: onPressed, child: Text(label))
          : OutlinedButton(onPressed: onPressed, child: Text(label)),
    );
  }

  Widget _buildGrid(List<LibraryBook> imported, CatalogQuery query) {
    final filtered = query
        .apply(imported)
        .where((item) => _format == null || item.localFormat == _format)
        .toList();
    if (filtered.isEmpty) {
      final isEmpty = imported.isEmpty;
      return CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: ArchiveMessage(
              icon: isEmpty
                  ? Icons.library_add_outlined
                  : Icons.search_off_outlined,
              title: isEmpty ? 'Your shelf is waiting' : 'No matching books',
              message: isEmpty
                  ? 'Import TXT or PDF files from your device to read them here.'
                  : 'Try a different search or file type.',
              actionLabel: 'Import books',
              onAction: _importing ? null : _importBooks,
            ),
          ),
        ],
      );
    }

    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        childAspectRatio: 0.66,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
      ),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final item = filtered[index];
        return BookCard(
          key: ValueKey(item.book.id),
          item: item,
          onTap: () => _open(item),
          onLongPress: () => _remove(item),
        );
      },
    );
  }
}
