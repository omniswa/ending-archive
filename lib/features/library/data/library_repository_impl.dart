import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/error/failures.dart';
import '../../catalog/domain/book.dart';
import '../domain/library_book.dart';
import '../domain/library_repository.dart';
import '../domain/reading_position.dart';

final class _RestartDownload implements Exception {
  const _RestartDownload();
}

class LibraryRepositoryImpl implements LibraryRepository {
  LibraryRepositoryImpl({
    required Database database,
    required this._dio,
    required Directory documents,
  }) : _db = database,
       _booksDir = Directory(p.join(documents.path, 'books')),
       _importsDir = Directory(p.join(documents.path, 'my_books'));

  static const String _table = AppDatabase.booksTable;

  static const int _maxTextBytes = 32 * 1024 * 1024;

  final Database _db;
  final Dio _dio;
  final Directory _booksDir;
  final Directory _importsDir;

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
  Future<bool> importBook(File source) async {
    final format = switch (p.extension(source.path).toLowerCase()) {
      '.pdf' => BookFormat.pdf,
      '.txt' => BookFormat.text,
      _ => BookFormat.unsupported,
    };
    if (format == BookFormat.unsupported) {
      throw const DownloadFailed('Choose a .txt or .pdf file.');
    }

    try {
      await _validate(source, format);
    } on FileSystemException catch (error) {
      developer.log('Could not read imported book', error: error);
      throw const DownloadFailed('Could not read that file.');
    }
    if (await _isAlreadyImported(source)) return false;

    await _importsDir.create(recursive: true);
    final rows = await _db.rawQuery('SELECT MIN(id) AS min_id FROM $_table');
    final minimumId = rows.first['min_id'] as int?;
    final id = minimumId != null && minimumId < 0 ? minimumId - 1 : -1;
    final fileName =
        '${id}_${DateTime.now().microsecondsSinceEpoch}.${format.extension}';
    final target = File(p.join(_importsDir.path, fileName));
    final uri = target.uri;
    final title = p.basenameWithoutExtension(source.path).trim();
    final now = DateTime.now();
    const author = 'Personal collection';
    File? cover;

    try {
      await source.copy(target.path);
      if (format == BookFormat.pdf) {
        try {
          cover = await _createPdfCover(target, fileName);
        } on Exception catch (error, stack) {
          developer.log(
            'Could not render a cover for ${p.basename(source.path)}',
            error: error,
            stackTrace: stack,
          );
          await _deleteIfExists(_coverFileFor(fileName));
        }
      }
      await _db.insert(_table, {
        'id': id,
        'title': title.isEmpty ? 'Untitled book' : title,
        'author': author,
        'added': now.toIso8601String(),
        'cover_url': cover?.uri.toString() ?? '',
        'file_url': uri.toString(),
        'version': 'local',
        'local_file': fileName,
        'download_status': 'downloaded',
        'downloaded_version': 'local',
        'downloaded_url': uri.toString(),
        'is_imported': 1,
      });
    } on FileSystemException catch (error) {
      await _deleteIfExists(target);
      await _deleteIfExists(_coverFileFor(fileName));
      developer.log('Could not save imported book', error: error);
      throw const DownloadFailed('Could not save that book to this device.');
    } on Object {
      await _deleteIfExists(target);
      await _deleteIfExists(_coverFileFor(fileName));
      rethrow;
    }

    return true;
  }

  Future<bool> _isAlreadyImported(File source) async {
    final sourceLength = await source.length();
    final rows = await _db.query(
      _table,
      columns: ['local_file'],
      where: 'is_imported = 1 AND local_file IS NOT NULL',
    );
    for (final row in rows) {
      final file = File(p.join(_importsDir.path, row['local_file']! as String));
      if (await file.exists() &&
          await file.length() == sourceLength &&
          await _sameContents(source, file)) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _sameContents(File first, File second) async {
    final firstFile = await first.open();
    final secondFile = await second.open();
    try {
      final length = await first.length();
      var remaining = length;
      while (remaining > 0) {
        final size = remaining < 64 * 1024 ? remaining : 64 * 1024;
        final firstChunk = await firstFile.read(size);
        final secondChunk = await secondFile.read(size);
        if (firstChunk.length != size || secondChunk.length != size) {
          return false;
        }
        for (var index = 0; index < size; index++) {
          if (firstChunk[index] != secondChunk[index]) return false;
        }
        remaining -= size;
      }
      return true;
    } finally {
      await firstFile.close();
      await secondFile.close();
    }
  }

  Future<File?> _createPdfCover(File pdf, String fileName) async {
    final document = await PdfDocument.openFile(pdf.path);
    try {
      if (document.pages.isEmpty) return null;
      final page = document.pages.first;
      final longestSide = math.max(page.width, page.height);
      if (!longestSide.isFinite || longestSide <= 0) return null;
      final scale = 480 / longestSide;
      final width = (page.width * scale).round().clamp(1, 480);
      final height = (page.height * scale).round().clamp(1, 480);
      final rendered = await page.render(
        width: width,
        height: height,
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
      );
      if (rendered == null) return null;
      try {
        final image = await rendered.createImage();
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) return null;
          final cover = _coverFileFor(fileName);
          await cover.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            flush: true,
          );
          return cover;
        } finally {
          image.dispose();
        }
      } finally {
        rendered.dispose();
      }
    } finally {
      await document.dispose();
    }
  }

  File _coverFileFor(String fileName) => File(
    p.join(
      _importsDir.path,
      '${p.basenameWithoutExtension(fileName)}.cover.png',
    ),
  );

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
        await _deleteIfExists(partial);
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
      throw DownloadFailed(
        error.osError?.errorCode == 28
            ? 'Not enough storage space to save this book.'
            : 'Could not save the book to this device.',
      );
    } on IOException catch (error) {
      developer.log('Download interrupted', error: error);
      throw const DownloadFailed(
        'The connection was interrupted. Try again to resume.',
      );
    }
  }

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
      unawaited(body.stream.listen((_) {}).cancel());
      throw const _RestartDownload();
    }
    if (!resumed) existing = 0;

    final total = _totalLength(response.headers, existing, resumed);
    var received = existing;
    final sink = partial.openWrite(
      mode: resumed ? FileMode.append : FileMode.write,
    );
    try {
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

  String _fingerprint(Book book) {
    var hash = 0x811c9dc5;
    for (final unit in '${book.version}|${book.fileUrl}'.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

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
    final directory = item.isImported ? _importsDir : _booksDir;
    final file = File(p.join(directory.path, name));
    return await file.exists() ? file : null;
  }

  @override
  Future<int> reconcileDownloads() async {
    final rows = await _db.query(
      _table,
      columns: ['id', 'local_file', 'is_imported'],
      where: 'local_file IS NOT NULL',
    );
    final missingDownloads = <int>[];
    final missingImports = <int>[];
    for (final row in rows) {
      final isImported = row['is_imported'] == 1;
      final directory = isImported ? _importsDir : _booksDir;
      final file = File(p.join(directory.path, row['local_file']! as String));
      if (!await file.exists()) {
        final id = row['id']! as int;
        if (isImported) {
          missingImports.add(id);
          await _deleteIfExists(_coverFileFor(row['local_file']! as String));
        } else {
          missingDownloads.add(id);
        }
      }
    }
    if (missingDownloads.isEmpty && missingImports.isEmpty) return 0;

    developer.log(
      'Forgetting ${missingDownloads.length} downloads and '
      '${missingImports.length} imported books with missing files',
    );
    await _db.transaction((txn) async {
      for (final id in [...missingDownloads, ...missingImports]) {
        await txn.delete(
          AppDatabase.textPaginationCacheTable,
          where: 'book_id = ?',
          whereArgs: [id],
        );
      }
      for (final id in missingImports) {
        await txn.delete(_table, where: 'id = ?', whereArgs: [id]);
      }
      for (final id in missingDownloads) {
        await txn.update(_table, _noDownload, where: 'id = ?', whereArgs: [id]);
      }
    });
    return missingDownloads.length + missingImports.length;
  }

  @override
  Future<void> deleteDownload(int id) async {
    final rows = await _db.query(
      _table,
      columns: ['local_file', 'is_imported'],
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return;
    final name = rows.first['local_file'] as String?;
    final isImported = rows.first['is_imported'] == 1;
    if (name != null) {
      if (isImported) {
        await _deleteIfExists(File(p.join(_importsDir.path, name)));
        await _deleteIfExists(_coverFileFor(name));
      } else {
        await _deleteFile(name);
      }
    }
    await _deletePartials(id);
    await _db.transaction((txn) async {
      await txn.delete(
        AppDatabase.textPaginationCacheTable,
        where: 'book_id = ?',
        whereArgs: [id],
      );
      if (isImported) {
        await txn.delete(_table, where: 'id = ?', whereArgs: [id]);
      } else {
        await txn.update(_table, _noDownload, where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  @override
  Future<void> deleteAllDownloads() async {
    if (await _booksDir.exists()) await _booksDir.delete(recursive: true);
    await _db.transaction((txn) async {
      await txn.delete(
        AppDatabase.textPaginationCacheTable,
        where: 'book_id IN (SELECT id FROM $_table WHERE is_imported = 0)',
      );
      await txn.update(_table, _noDownload, where: 'is_imported = 0');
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
      isImported: row['is_imported'] == 1,
    );
  }
}
