import 'dart:developer' as developer;

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../domain/book.dart';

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

  static String keyFor(Book book) => '${book.coverUrl}#v${book.version}';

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
