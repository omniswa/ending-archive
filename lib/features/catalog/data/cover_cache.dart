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

  /// Downloads missing covers with up to [concurrency] requests at a time.
  Future<void> prefetch(List<Book> books, {int concurrency = 4}) async {
    var next = 0;
    Future<void> worker() async {
      // `next++` has no await in between, so workers never take the same book.
      while (next < books.length) {
        await _prefetchOne(books[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
  }

  Future<void> _prefetchOne(Book book) async {
    try {
      final key = keyFor(book);
      if (await manager.getFileFromCache(key) == null) {
        await manager.downloadFile(book.coverUrl.toString(), key: key);
      }
    } on Exception catch (error) {
      developer.log('Cover prefetch failed', error: error);
    }
  }

  Future<void> clear() => manager.emptyCache();
}
