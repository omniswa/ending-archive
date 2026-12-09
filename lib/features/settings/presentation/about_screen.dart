import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../catalog/presentation/catalog_controller.dart';
import '../../library/presentation/library_controller.dart';

final _downloadedBytesProvider = FutureProvider.autoDispose<int>((ref) {
  ref.watch(libraryProvider);
  return ref.watch(libraryRepositoryProvider).downloadedBytes();
});

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(_downloadedBytesProvider).value;
    final snapshot = ref.watch(catalogProvider).value;
    final library = ref.read(libraryProvider.notifier);
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('About & Storage')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Ending Archive keeps its catalog and your books on this device, '
              'so they remain readable offline.\n\n'
              'Source: ${AppConfig.baseUri.host}',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          ListTile(
            title: const Text('Downloaded books'),
            subtitle: Text(bytes == null ? 'Measuring…' : _formatBytes(bytes)),
          ),
          ListTile(
            title: const Text('Catalog last synced'),
            subtitle: Text(
              snapshot == null
                  ? 'Not yet'
                  : localizations.formatMediumDate(snapshot.syncedAt),
            ),
          ),
          const Divider(),
          _Action(
            icon: Icons.file_download_off_outlined,
            label: 'Remove all downloads',
            run: library.deleteAllDownloads,
          ),
          _Action(
            icon: Icons.image_not_supported_outlined,
            label: 'Clear cover cache',
            run: () async {
              await ref.read(coverCacheProvider).clear();
              PaintingBinding.instance.imageCache.clear();
            },
          ),
          _Action(
            icon: Icons.cached,
            label: 'Clear cached catalog',
            run: () => ref.read(catalogRepositoryProvider).clearCache(),
          ),
          _Action(
            icon: Icons.restart_alt,
            label: 'Reset all reading progress',
            run: library.resetProgress,
          ),
        ],
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// A destructive action behind a confirmation.
class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.run});

  final IconData icon;
  final String label;
  final Future<void> Function() run;

  Future<void> _confirm(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$label?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await run();
      messenger.showSnackBar(const SnackBar(content: Text('Done.')));
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('That did not work. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      onTap: () => _confirm(context),
    );
  }
}
