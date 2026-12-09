import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Opens the SQLite store. Table access lives in the feature data layers.
abstract final class AppDatabase {
  static const String booksTable = 'books';
  static const int _schemaVersion = 1;

  static Future<Database> open(Directory directory) {
    return openDatabase(
      p.join(directory.path, 'ending_archive.db'),
      version: _schemaVersion,
      onCreate: (db, version) => db.execute('''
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
          last_read_at INTEGER
        )
      '''),
    );
  }
}
