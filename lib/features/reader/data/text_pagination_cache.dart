import 'dart:convert';
import 'dart:developer' as developer;

import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../domain/text_page_range.dart';

/// Persists computed pages so reopening a book skips pagination.
///
/// Each (font size, orientation, text scale, ...) combination adds an entry,
/// so only the [maxEntriesPerBook] most recently used ones are kept per book.
final class TextPaginationCache {
  const TextPaginationCache(this._database, {this.maxEntriesPerBook = 6});

  final Database _database;
  final int maxEntriesPerBook;

  static const String _table = AppDatabase.textPaginationCacheTable;

  Future<List<TextPageRange>?> read({
    required int bookId,
    required String cacheKey,
    required int sourceLength,
  }) async {
    final rows = await _database.query(
      _table,
      columns: ['page_ranges'],
      where: 'book_id = ? AND cache_key = ?',
      whereArgs: [bookId, cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    final Object? rawRanges;
    try {
      rawRanges = jsonDecode(rows.single['page_ranges']! as String);
    } on FormatException catch (error, stackTrace) {
      developer.log(
        'Could not decode cached pagination for book $bookId',
        error: error,
        stackTrace: stackTrace,
      );
      return _discard(bookId, cacheKey);
    }
    final pages = <TextPageRange>[];
    var previousEnd = 0;
    if (rawRanges is List) {
      for (final rawRange in rawRanges) {
        if (rawRange is! List ||
            rawRange.length != 2 ||
            rawRange[0] is! int ||
            rawRange[1] is! int) {
          return _discard(bookId, cacheKey);
        }
        final start = rawRange[0] as int;
        final end = rawRange[1] as int;
        if (start < previousEnd || end < start || end > sourceLength) {
          return _discard(bookId, cacheKey);
        }
        pages.add(TextPageRange(start, end));
        previousEnd = end;
      }
    } else {
      return _discard(bookId, cacheKey);
    }

    if (pages.isEmpty) return _discard(bookId, cacheKey);

    // Mark as recently used so it survives eviction.
    await _database.update(
      _table,
      {'last_used': DateTime.now().millisecondsSinceEpoch},
      where: 'book_id = ? AND cache_key = ?',
      whereArgs: [bookId, cacheKey],
    );
    return List<TextPageRange>.unmodifiable(pages);
  }

  Future<List<TextPageRange>?> _discard(int bookId, String cacheKey) async {
    developer.log('Discarding invalid cached pagination for book $bookId');
    await _database.delete(
      _table,
      where: 'book_id = ? AND cache_key = ?',
      whereArgs: [bookId, cacheKey],
    );
    return null;
  }

  Future<void> write({
    required int bookId,
    required String cacheKey,
    required List<TextPageRange> pages,
  }) async {
    await _database.transaction((txn) async {
      await txn.insert(_table, {
        'book_id': bookId,
        'cache_key': cacheKey,
        'page_ranges': jsonEncode([
          for (final page in pages) [page.start, page.end],
        ]),
        'last_used': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      // Evict everything but the most recently used entries for this book.
      await txn.rawDelete(
        'DELETE FROM $_table WHERE book_id = ? AND cache_key NOT IN ('
        'SELECT cache_key FROM $_table WHERE book_id = ? '
        'ORDER BY last_used DESC LIMIT ?)',
        [bookId, bookId, maxEntriesPerBook],
      );
    });
  }
}
