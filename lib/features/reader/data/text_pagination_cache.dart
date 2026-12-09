import 'dart:convert';
import 'dart:developer' as developer;

import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../domain/text_paginator.dart';

final class TextPaginationCache {
  const TextPaginationCache(this._database);

  final Database _database;

  Future<List<TextPageRange>?> read({
    required int bookId,
    required String cacheKey,
    required int sourceLength,
  }) async {
    final rows = await _database.query(
      AppDatabase.textPaginationCacheTable,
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
    return List<TextPageRange>.unmodifiable(pages);
  }

  Future<List<TextPageRange>?> _discard(int bookId, String cacheKey) async {
    developer.log('Discarding invalid cached pagination for book $bookId');
    await _database.delete(
      AppDatabase.textPaginationCacheTable,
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
    await _database.insert(AppDatabase.textPaginationCacheTable, {
      'book_id': bookId,
      'cache_key': cacheKey,
      'page_ranges': jsonEncode([
        for (final page in pages) [page.start, page.end],
      ]),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
