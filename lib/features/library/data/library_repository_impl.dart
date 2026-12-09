import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/error/failures.dart';
import '../../catalog/domain/book.dart';
import '../domain/library_book.dart';
import '../domain/library_repository.dart';
import '../domain/reading_position.dart';

class LibraryRepositoryImpl implements LibraryRepository {
  LibraryRepositoryImpl({
    required Database database,
    required this._dio,
    required Directory documents,
  }) : _db = database,
       _booksDir = Directory(p.join(documents.path, 'books'));

  static const String _table = AppDatabase.booksTable;

  final Database _db;
  final Dio _dio;
  final Directory _booksDir;

  @override
  Future<Map<int, LibraryBook>> loadAll() async {
    final rows = await _db.query(_table);
    return {for (final row in rows) row['id']! as int: _fromRow(row)};
  }

  @override
  Future<void> syncMetadata(List<Book> books) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final book in books) {
        final values = <String, Object?>{
          'title': book.title,
          'author': book.author,
          'added': book.added.toIso8601String(),
          'cover_url': book.coverUrl.toString(),
          'file_url': book.fileUrl.toString(),
          'version': book.version,
        };
        batch
          ..insert(_table, {
            'id': book.id,
            ...values,
          }, conflictAlgorithm: ConflictAlgorithm.ignore)
          ..update(_table, values, where: 'id = ?', whereArgs: [book.id]);
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> download(
    Book book, {
    required void Function(int received, int total) onProgress,
    required Future<void> cancelSignal,
  }) async {
    if (book.format == BookFormat.unsupported) {
      throw const DownloadFailed('This file format is not supported.');
    }
    await _booksDir.create(recursive: true);
    final safeVersion = base64Url.encode(utf8.encode(book.version));
    final fileName = '${book.id}_$safeVersion.${book.format.extension}';
    final target = File(p.join(_booksDir.path, fileName));
    final partial = File('${target.path}.part');
    final cancelToken = CancelToken();
    unawaited(cancelSignal.then((_) => cancelToken.cancel()));

    try {
      await _dio.downloadUri(
        book.fileUrl,
        partial.path,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
      );
      await _validate(partial, book.format);
      final previous = await _localFileName(book.id);
      await partial.rename(target.path);
      await _db.update(
        _table,
        {
          'local_file': fileName,
          'download_status': 'downloaded',
          'downloaded_version': book.version,
          'downloaded_url': book.fileUrl.toString(),
          // A new edition may paginate differently.
          'page_count': null,
          'offset_x': null,
          'offset_y': null,
          'zoom': null,
        },
        where: 'id = ?',
        whereArgs: [book.id],
      );
      if (previous != null && previous != fileName) {
        await _deleteFile(previous);
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) throw const DownloadCancelled();
      developer.log('Download failed', error: error);
      throw const DownloadFailed();
    } on FileSystemException catch (error) {
      developer.log('Could not store download', error: error);
      throw const DownloadFailed('Could not save the book. Is storage full?');
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }

  /// Rejects truncated or wrong content, such as a captive-portal HTML page.
  Future<void> _validate(File file, BookFormat format) async {
    final length = await file.length();
    if (length == 0) {
      throw const DownloadFailed('The server sent an empty file.');
    }
    if (format != BookFormat.pdf) return;
    final head = await file
        .openRead(0, length < 1024 ? length : 1024)
        .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
    if (!latin1.decode(head).contains('%PDF-')) {
      throw const DownloadFailed('The downloaded file is not a valid PDF.');
    }
  }

  @override
  Future<File?> fileFor(LibraryBook item) async {
    final name = item.localFileName;
    if (name == null) return null;
    final file = File(p.join(_booksDir.path, name));
    return await file.exists() ? file : null;
  }

  @override
  Future<void> deleteDownload(int id) async {
    final name = await _localFileName(id);
    if (name != null) await _deleteFile(name);
    await _db.update(_table, _noDownload, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> deleteAllDownloads() async {
    if (await _booksDir.exists()) await _booksDir.delete(recursive: true);
    await _db.update(_table, _noDownload);
  }

  @override
  Future<void> savePosition(
    int id,
    ReadingPosition position,
    DateTime at,
  ) async {
    await _db.update(
      _table,
      {
        'page_count': position.pageCount,
        'current_page': position.page,
        'percent': position.percent,
        'offset_x': position.offsetX,
        'offset_y': position.offsetY,
        'zoom': position.zoom,
        'last_read_at': at.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> resetProgress({int? id}) async {
    await _db.update(
      _table,
      const {
        'current_page': null,
        'percent': null,
        'offset_x': null,
        'offset_y': null,
        'zoom': null,
        'last_read_at': null,
      },
      where: id == null ? null : 'id = ?',
      whereArgs: id == null ? null : [id],
    );
  }

  @override
  Future<int> downloadedBytes() async {
    if (!await _booksDir.exists()) return 0;
    var total = 0;
    await for (final entity in _booksDir.list()) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  static const Map<String, Object?> _noDownload = {
    'local_file': null,
    'download_status': 'none',
    'downloaded_version': null,
    'downloaded_url': null,
  };

  Future<String?> _localFileName(int id) async {
    final rows = await _db.query(
      _table,
      columns: ['local_file'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first['local_file'] as String?;
  }

  Future<void> _deleteFile(String name) async {
    final file = File(p.join(_booksDir.path, name));
    if (await file.exists()) await file.delete();
  }

  LibraryBook _fromRow(Map<String, Object?> row) {
    final page = row['current_page'] as int?;
    final pageCount = row['page_count'] as int?;
    final lastRead = row['last_read_at'] as int?;
    final percent = (row['percent'] as num?)?.toDouble();

    ReadingPosition? position;
    if (page != null) {
      position = ReadingPosition(
        page: page,
        // After an update the count is unknown until the book is reopened.
        pageCount:
            pageCount ??
            (percent != null && percent > 0 ? (page / percent).round() : page),
        offsetX: (row['offset_x'] as num?)?.toDouble(),
        offsetY: (row['offset_y'] as num?)?.toDouble(),
        zoom: (row['zoom'] as num?)?.toDouble(),
      );
    }

    return LibraryBook(
      book: Book(
        id: row['id']! as int,
        version: row['version']! as String,
        title: row['title']! as String,
        author: row['author']! as String,
        added: DateTime.parse(row['added']! as String),
        coverUrl: Uri.parse(row['cover_url']! as String),
        fileUrl: Uri.parse(row['file_url']! as String),
      ),
      localFileName: row['local_file'] as String?,
      downloadedVersion: row['downloaded_version'] as String?,
      downloadedUrl: row['downloaded_url'] as String?,
      position: position,
      lastReadAt: lastRead == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastRead),
    );
  }
}
