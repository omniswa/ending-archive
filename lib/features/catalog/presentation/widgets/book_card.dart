import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../library/domain/library_book.dart';
import '../../../library/presentation/library_controller.dart';
import '../../data/cover_cache.dart';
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
      label: '${book.title} by ${book.author}. $badge',
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LayoutBuilder(
                builder: (context, constraints) => CachedNetworkImage(
                  imageUrl: book.coverUrl.toString(),
                  cacheKey: CoverCache.keyFor(book),
                  cacheManager: ref.watch(coverCacheProvider).manager,
                  fit: BoxFit.cover,
                  // Decode at display size to keep memory low.
                  memCacheWidth: (constraints.maxWidth *
                          MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  placeholder: (context, url) => const _CoverFallback(),
                  errorWidget: (context, url, error) => const _CoverFallback(),
                ),
              ),
              // Ink splashes stay visible because these layers are translucent.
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
              Positioned(top: 8, left: 8, child: _Badge(label: badge)),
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
                      style: theme.textTheme.titleMedium
                          ?.copyWith(color: ArchivePalette.parchment),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      book.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: ArchivePalette.parchmentSoft),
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
    if (item.updateAvailable) return 'UPDATE';
    if (item.isFinished) return 'FINISHED';
    if (item.isInProgress) return '${(item.progress * 100).floor()}%';
    return item.isDownloaded ? 'SAVED' : 'NEW TO YOU';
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
          style: Theme.of(context)
              .textTheme
              .labelSmall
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
