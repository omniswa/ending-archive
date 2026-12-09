import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/domain/book.dart';
import '../../reader/presentation/reader_screen.dart';
import '../domain/library_book.dart';
import 'library_controller.dart';

/// Downloads or updates if needed, then opens the reader.
Future<void> openBook(
  BuildContext context,
  WidgetRef ref,
  LibraryBook item,
) async {
  final repository = ref.read(libraryRepositoryProvider);
  final hasFile = await repository.fileFor(item) != null;
  if (!context.mounted) return;

  var needsDownload = !hasFile;
  if (hasFile && item.updateAvailable) {
    final update = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('A new edition is available'),
        content: Text(
          '"${item.book.title}" changed in the archive. Update your copy?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Read current copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (update == null || !context.mounted) return;
    needsDownload = update;
  }

  if (!needsDownload && item.localFormat == BookFormat.unsupported ||
      needsDownload && item.book.format == BookFormat.unsupported) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('This file format is not supported.')),
    );
    return;
  }

  if (needsDownload) {
    final downloaded = await showDownloadSheet(context, item.book);
    if (!downloaded || !context.mounted) return;
  }

  // Re-read: a download changes the file name and resets the viewport.
  final records = await ref.read(libraryProvider.future);
  final fresh = records[item.book.id];
  if (fresh == null) return;
  final file = await repository.fileFor(fresh);
  if (file == null || !context.mounted) return;

  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReaderScreen(item: fresh, file: file),
    ),
  );
}

Future<bool> showDownloadSheet(BuildContext context, Book book) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _DownloadSheet(book: book),
  );
  return result ?? false;
}

class _DownloadSheet extends ConsumerStatefulWidget {
  const _DownloadSheet({required this.book});

  final Book book;

  @override
  ConsumerState<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends ConsumerState<_DownloadSheet> {
  @override
  void initState() {
    super.initState();
    // Providers must not be modified while the tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted) return;
    final ok = await ref.read(downloadsProvider.notifier).start(widget.book);
    if (ok && mounted) Navigator.pop(context, true);
  }

  void _close() {
    ref.read(downloadsProvider.notifier).cancel(widget.book.id);
    Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(
      downloadsProvider.select((m) => m[widget.book.id]),
    );
    final theme = Theme.of(context);
    final error = status is DownloadError ? status.message : null;
    final fraction = status is DownloadRunning ? status.fraction : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _close();
      },
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.book.title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              if (error == null) ...[
                LinearProgressIndicator(value: fraction),
                const SizedBox(height: 8),
                Text(
                  fraction == null
                      ? 'Fetching from the archive…'
                      : 'Downloading... ${(fraction * 100).floor()}%',
                ),
              ] else
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: _close, child: const Text('Cancel')),
                  if (error != null) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => unawaited(_start()),
                      child: const Text('Retry'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
