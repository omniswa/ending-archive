import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

abstract final class AppDatabase {
  static const String booksTable = 'books';
  static const String textPaginationCacheTable = 'text_pagination_cache';
  static const int _schemaVersion = 1;
  static const String _databaseName = 'ending_archive.db';

  static Future<Database> open(Directory directory) async {
    await directory.create(recursive: true);

    final databasePath = p.join(directory.path, _databaseName);

    return openDatabase(
      databasePath,
      version: _schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
    await _createBooksTable(db);
    await _createTextPaginationCacheTable(db);
  }

  static Future<void> _createBooksTable(Database db) async {
    await db.execute('''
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
        char_offset INTEGER,
        is_imported INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  static Future<void> _createTextPaginationCacheTable(Database db) async {
    await db.execute('''
      CREATE TABLE $textPaginationCacheTable (
        book_id INTEGER NOT NULL,
        cache_key TEXT NOT NULL,
        page_ranges TEXT NOT NULL,
        last_used INTEGER NOT NULL DEFAULT 0,

        PRIMARY KEY (book_id, cache_key),

        FOREIGN KEY (book_id)
          REFERENCES $booksTable (id)
          ON DELETE CASCADE
      )
    ''');
  }
}
