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

/// The server ignored or mismatched a resume request; start from scratch.
final class _RestartDownload implements Exception {
  const _RestartDownload();
}

class LibraryRepositoryImpl implements LibraryRepository {
  LibraryRepositoryImpl({
    required Database database,
    required this._dio,
    required Directory documents,
  }) : _db = database,
       _booksDir = Directory(p.join(documents.path, 'books'));

  static const String _table = AppDatabase.booksTable;

  /// Text books are decoded into one in-memory string, so cap their size.
  static const int _maxTextBytes = 32 * 1024 * 1024;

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

  // ---- Downloads ------------------------------------------------------------

  @override
  Stream<DownloadProgress> download(Book book) {
    final cancelToken = CancelToken();
    late final StreamController<DownloadProgress> controller;
    controller = StreamController<DownloadProgress>(
      onListen: () => unawaited(_runDownload(book, cancelToken, controller)),
      onCancel: cancelToken.cancel,
    );
    return controller.stream;
  }

  Future<void> _runDownload(
    Book book,
    CancelToken cancelToken,
    StreamController<DownloadProgress> out,
  ) async {
    try {
      await _download(
        book,
        cancelToken,
        (received, total) => out.add(DownloadProgress(received, total)),
      );
    } on Object catch (error, stack) {
      // Ignored by the controller if the listener already cancelled.
      out.addError(error, stack);
    } finally {
      await out.close();
    }
  }

  Future<void> _download(
    Book book,
    CancelToken cancelToken,
    void Function(int received, int total) onProgress,
  ) async {
    if (book.format == BookFormat.unsupported) {
      throw const DownloadFailed('This file format is not supported.');
    }
    await _booksDir.create(recursive: true);

    // The partial file name depends on the book version and URL, so a partial
    // download is only ever resumed against the same edition.
    final partial = _partialFor(book);
    await _deletePartials(book.id, except: partial);

    final fileName =
        '${book.id}_${DateTime.now().millisecondsSinceEpoch}.${book.format.extension}';
    final target = File(p.join(_booksDir.path, fileName));

    try {
      for (var attempt = 0; ; attempt++) {
        try {
          await _fetchInto(partial, book, cancelToken, onProgress);
          break;
        } on _RestartDownload {
          if (attempt > 0) throw const DownloadFailed();
          await _deleteIfExists(partial);
        } on DioException catch (error) {
          // 416: our partial is longer than (or unrelated to) the server file.
          if (error.response?.statusCode == 416 && attempt == 0) {
            await _deleteIfExists(partial);
            continue;
          }
          rethrow;
        }
      }

      try {
        await _validate(partial, book.format);
      } on DownloadFailed {
        await _deleteIfExists(partial); // Corrupt: never resume from it.
        rethrow;
      }

      final previous = await _localFileName(book.id);
      await partial.rename(target.path);
      await _db.transaction((txn) async {
        await txn.delete(
          AppDatabase.textPaginationCacheTable,
          where: 'book_id = ?',
          whereArgs: [book.id],
        );
        await txn.update(
          _table,
          {
            'local_file': fileName,
            'download_status': 'downloaded',
            'downloaded_version': book.version,
            'downloaded_url': book.fileUrl.toString(),
            'page_count': null,
            'offset_x': null,
            'offset_y': null,
            'zoom': null,
            'char_offset': null,
          },
          where: 'id = ?',
          whereArgs: [book.id],
        );
      });
      if (previous != null && previous != fileName) {
        await _deleteFile(previous);
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) throw const DownloadCancelled();
      developer.log('Download failed', error: error);
      throw _failureFor(error);
    } on FileSystemException catch (error) {
      developer.log('Could not store download', error: error);
      // errno 28 (ENOSPC): no space left on device.
      throw DownloadFailed(
        error.osError?.errorCode == 28
            ? 'Not enough storage space to save this book.'
            : 'Could not save the book to this device.',
      );
    } on IOException catch (error) {
      // Connection dropped mid-stream. The partial file is kept for resuming.
      developer.log('Download interrupted', error: error);
      throw const DownloadFailed(
        'The connection was interrupted. Try again to resume.',
      );
    }
  }

  /// Streams the book into [partial], resuming from its current length when
  /// the server supports range requests.
  Future<void> _fetchInto(
    File partial,
    Book book,
    CancelToken cancelToken,
    void Function(int received, int total) onProgress,
  ) async {
    var existing = await partial.exists() ? await partial.length() : 0;
    final response = await _dio.getUri<ResponseBody>(
      book.fileUrl,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: existing > 0
            ? {HttpHeaders.rangeHeader: 'bytes=$existing-'}
            : null,
        validateStatus: (status) => status == 200 || status == 206,
      ),
    );
    final body = response.data!;

    final resumed = response.statusCode == 206;
    if (resumed && _rangeStart(response.headers) != existing) {
      unawaited(body.stream.listen((_) {}).cancel()); // Release the socket.
      throw const _RestartDownload();
    }
    if (!resumed) existing = 0; // 200: the server sent the whole file.

    final total = _totalLength(response.headers, existing, resumed);
    var received = existing;
    final sink = partial.openWrite(
      mode: resumed ? FileMode.append : FileMode.write,
    );
    try {
      // addStream applies back-pressure, so a slow disk slows the download.
      await sink.addStream(
        body.stream.map((chunk) {
          received += chunk.length;
          onProgress(received, total);
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
  }

  int? _rangeStart(Headers headers) {
    final value = headers.value(HttpHeaders.contentRangeHeader);
    final match = value == null
        ? null
        : RegExp(r'^bytes\s+(\d+)-').firstMatch(value);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// Full size of the book in bytes, or -1 when unknown.
  int _totalLength(Headers headers, int existing, bool resumed) {
    if (resumed) {
      final range = headers.value(HttpHeaders.contentRangeHeader);
      final slash = range?.lastIndexOf('/') ?? -1;
      final total = slash < 0
          ? null
          : int.tryParse(range!.substring(slash + 1));
      if (total != null) return total;
    }
    final length = int.tryParse(
      headers.value(Headers.contentLengthHeader) ?? '',
    );
    if (length == null) return -1;
    return resumed ? existing + length : length;
  }

  DownloadFailed _failureFor(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return const DownloadFailed(
          'Could not reach the archive. Check your connection and try again.',
        );
      case DioExceptionType.badCertificate:
        return const DownloadFailed(
          'A secure connection to the archive could not be made.',
        );
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        if (status == 404 || status == 410) {
          return const DownloadFailed(
            'This book is no longer available on the server.',
          );
        }
        if (status != null && status >= 500) {
          return const DownloadFailed(
            'The archive is having trouble right now. Try again later.',
          );
        }
        return DownloadFailed(
          'The archive refused the download (HTTP ${status ?? 'unknown'}).',
        );
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return const DownloadFailed();
      case DioExceptionType.transformTimeout:
        return const DownloadFailed(
          'The archive took too long to respond. Try again later.',
        );
    }
  }

  Future<void> _validate(File file, BookFormat format) async {
    final length = await file.length();
    if (length == 0) {
      throw const DownloadFailed('The server sent an empty file.');
    }
    if (format == BookFormat.unsupported) return;
    if (format == BookFormat.text && length > _maxTextBytes) {
      throw const DownloadFailed(
        'This text file is too large to open on this device.',
      );
    }
    final head = await file
        .openRead(0, length < 1024 ? length : 1024)
        .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
    switch (format) {
      case BookFormat.pdf:
        if (!latin1.decode(head).contains('%PDF-')) {
          throw const DownloadFailed('The downloaded file is not a valid PDF.');
        }
      case BookFormat.text:
        if (!_looksLikeText(head)) {
          throw const DownloadFailed(
            'The downloaded file is not a readable text file.',
          );
        }
      case BookFormat.unsupported:
        break;
    }
  }

  /// Text decoders handle UTF-8, Latin-1 and BOM-marked UTF-16. Anything else
  /// containing NUL bytes is binary data.
  bool _looksLikeText(List<int> head) {
    if (head.length >= 2 &&
        ((head[0] == 0xFF && head[1] == 0xFE) ||
            (head[0] == 0xFE && head[1] == 0xFF))) {
      return true;
    }
    return !head.contains(0);
  }

  File _partialFor(Book book) =>
      File(p.join(_booksDir.path, '${book.id}_${_fingerprint(book)}.part'));

  /// Stable 32-bit FNV-1a hash of the edition (version + URL).
  String _fingerprint(Book book) {
    var hash = 0x811c9dc5;
    for (final unit in '${book.version}|${book.fileUrl}'.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// Deletes partial downloads of book [id], except the file [except].
  Future<void> _deletePartials(int id, {File? except}) async {
    if (!await _booksDir.exists()) return;
    await for (final entity in _booksDir.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('${id}_') &&
          name.endsWith('.part') &&
          entity.path != except?.path) {
        await entity.delete();
      }
    }
  }

  Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) await file.delete();
  }

  // ---- Files and reconciliation ---------------------------------------------

  @override
  Future<File?> fileFor(LibraryBook item) async {
    final name = item.localFileName;
    if (name == null) return null;
    final file = File(p.join(_booksDir.path, name));
    return await file.exists() ? file : null;
  }

  @override
  Future<int> reconcileDownloads() async {
    final rows = await _db.query(
      _table,
      columns: ['id', 'local_file'],
      where: 'local_file IS NOT NULL',
    );
    final missing = <int>[];
    for (final row in rows) {
      final file = File(p.join(_booksDir.path, row['local_file']! as String));
      if (!await file.exists()) missing.add(row['id']! as int);
    }
    if (missing.isEmpty) return 0;

    developer.log('Forgetting ${missing.length} downloads with missing files');
    await _db.transaction((txn) async {
      for (final id in missing) {
        await txn.delete(
          AppDatabase.textPaginationCacheTable,
          where: 'book_id = ?',
          whereArgs: [id],
        );
        await txn.update(_table, _noDownload, where: 'id = ?', whereArgs: [id]);
      }
    });
    return missing.length;
  }

  @override
  Future<void> deleteDownload(int id) async {
    final name = await _localFileName(id);
    if (name != null) await _deleteFile(name);
    await _deletePartials(id);
    await _db.transaction((txn) async {
      await txn.delete(
        AppDatabase.textPaginationCacheTable,
        where: 'book_id = ?',
        whereArgs: [id],
      );
      await txn.update(_table, _noDownload, where: 'id = ?', whereArgs: [id]);
    });
  }

  @override
  Future<void> deleteAllDownloads() async {
    if (await _booksDir.exists()) await _booksDir.delete(recursive: true);
    await _db.transaction((txn) async {
      await txn.delete(AppDatabase.textPaginationCacheTable);
      await txn.update(_table, _noDownload);
    });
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
        'char_offset': position.charOffset,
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
        'char_offset': null,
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
        pageCount:
            pageCount ??
            (percent != null && percent > 0 ? (page / percent).round() : page),
        offsetX: (row['offset_x'] as num?)?.toDouble(),
        offsetY: (row['offset_y'] as num?)?.toDouble(),
        zoom: (row['zoom'] as num?)?.toDouble(),
        charOffset: row['char_offset'] as int?,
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
