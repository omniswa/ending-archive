import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../library/domain/library_book.dart';
import '../../../library/presentation/library_controller.dart';
import '../../data/cover_cache.dart';
import '../../domain/book.dart';
import '../catalog_controller.dart';

class BookCard extends ConsumerWidget {
  const BookCard({
    required this.item,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  final LibraryBook item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final book = item.book;
    final download = ref.watch(downloadsProvider.select((m) => m[book.id]));
    final badge = _badge();

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '${book.title} by ${book.author}. $badge',
      onTap: onTap,
      onLongPress: onLongPress,
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.isImported)
                book.coverUrl.scheme == 'file'
                    ? Image.file(
                        File(book.coverUrl.toFilePath()),
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            _PersonalCover(item: item),
                      )
                    : _PersonalCover(item: item)
              else
                LayoutBuilder(
                  builder: (context, constraints) => CachedNetworkImage(
                    imageUrl: book.coverUrl.toString(),
                    cacheKey: CoverCache.keyFor(book),
                    cacheManager: ref.watch(coverCacheProvider).manager,
                    fit: BoxFit.cover,
                    memCacheWidth:
                        (constraints.maxWidth *
                                MediaQuery.devicePixelRatioOf(context))
                            .round(),
                    placeholder: (context, url) => const _CoverFallback(),
                    errorWidget: (context, url, error) =>
                        const _CoverFallback(),
                  ),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 0.65, 1],
                    colors: [
                      Color(0x00000000),
                      Color(0x99100C09),
                      Color(0xF2100C09),
                    ],
                  ),
                ),
              ),
              Positioned(top: 8, right: 8, child: _Badge(label: badge)),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: ArchivePalette.parchment,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      book.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ArchivePalette.parchmentSoft,
                      ),
                    ),
                    if (download is DownloadRunning || item.isInProgress) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: download is DownloadRunning
                            ? download.fraction
                            : item.progress,
                        minHeight: 2,
                        color: ArchivePalette.brass,
                        backgroundColor: Colors.white24,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _badge() {
    if (item.isImported) {
      return item.localFormat == BookFormat.pdf ? 'PDF' : 'TXT';
    }
    if (item.updateAvailable) return 'UPDATE';
    if (item.isFinished) return 'FINISHED';
    if (item.isInProgress) return '${(item.progress * 100).floor()}%';
    return item.isDownloaded ? 'SAVED' : 'UNREAD';
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xCC14100D),
        border: Border.all(color: ArchivePalette.brass, width: 0.8),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: ArchivePalette.parchment),
        ),
      ),
    );
  }
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF3A2C22),
      child: Center(
        child: Icon(
          Icons.auto_stories_outlined,
          color: ArchivePalette.brass,
          size: 40,
        ),
      ),
    );
  }
}

class _PersonalCover extends StatelessWidget {
  const _PersonalCover({required this.item});

  final LibraryBook item;

  static const List<Color> _palettes = [
    Color(0xFF49352A),
    Color(0xFF34413D),
    Color(0xFF40364A),
    Color(0xFF55413A),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final book = item.book;
    final palette = _palettes[book.id.abs() % _palettes.length];

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette, const Color(0xFF201A17)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              item.localFormat == BookFormat.pdf
                  ? Icons.picture_as_pdf_outlined
                  : Icons.notes_outlined,
              color: ArchivePalette.brass,
              size: 28,
            ),
            const SizedBox(height: 8),
            Text(
              book.title,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                color: ArchivePalette.parchment,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 12),
            Container(width: 36, height: 2, color: ArchivePalette.brass),
            const SizedBox(height: 8),
            Text(
              item.localFormat.extension.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: ArchivePalette.parchmentSoft,
                letterSpacing: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
