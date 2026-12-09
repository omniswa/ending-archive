import 'dart:developer' as developer;

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../domain/book.dart';

/// Long-lived disk cache so covers survive extended offline periods.
class CoverCache {
  CoverCache()
      : manager = CacheManager(
          Config(
            'ending_archive_covers',
            stalePeriod: const Duration(days: 365),
            maxNrOfCacheObjects: 1000,
          ),
        );

  final CacheManager manager;

  /// A new book version also refreshes its cover.
  static String keyFor(Book book) => '${book.coverUrl}#v${book.version}';

  /// Fetches covers that have not scrolled into view yet.
  Future<void> prefetch(List<Book> books) async {
    for (final book in books) {
      try {
        final key = keyFor(book);
        if (await manager.getFileFromCache(key) == null) {
          await manager.downloadFile(book.coverUrl.toString(), key: key);
        }
      } on Exception catch (error) {
        developer.log('Cover prefetch failed', error: error);
      }
    }
  }

  Future<void> clear() => manager.emptyCache();
}
