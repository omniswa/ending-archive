import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

abstract final class AppDatabase {
  static const String booksTable = 'books';
  static const String textPaginationCacheTable = 'text_pagination_cache';
  static const int _schemaVersion = 1;

  static Future<Database> open(Directory directory) {
    return openDatabase(
      p.join(directory.path, 'ending_archive.db'),
      version: _schemaVersion,
      onCreate: (db, version) async {
        await _createBooksTable(db);
        await _createTextPaginationCacheTable(db);
      },
    );
  }

  static Future<void> _createBooksTable(Database db) {
    return db.execute('''
      CREATE TABLE $booksTable (
        id INTEGER PRIMARY KEY,
        title TEXT NOT NULL,
        author TEXT NOT NULL,
        added TEXT NOT NULL,
        cover_url TEXT NOT NULL,
        file_url TEXT NOT NULL,
        version TEXT NOT NULL,
        local_file TEXT,
        download_status TEXT NOT NULL DEFAULT 'none',
        downloaded_version TEXT,
        downloaded_url TEXT,
        page_count INTEGER,
        current_page INTEGER,
        percent REAL,
        offset_x REAL,
        offset_y REAL,
        zoom REAL,
        last_read_at INTEGER,
        char_offset INTEGER
      )
    ''');
  }

  static Future<void> _createTextPaginationCacheTable(Database db) {
    return db.execute('''
      CREATE TABLE IF NOT EXISTS $textPaginationCacheTable (
        book_id INTEGER NOT NULL,
        cache_key TEXT NOT NULL,
        page_ranges TEXT NOT NULL,
        last_used INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (book_id, cache_key)
      )
    ''');
  }
}
