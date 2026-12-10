import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../core/config/app_config.dart';
import '../../../core/error/failures.dart';
import '../../../core/utils/url_resolver.dart';
import '../domain/book.dart';
import '../domain/catalog_repository.dart';
import 'book_dto.dart';

class CatalogRepositoryImpl implements CatalogRepository {
  CatalogRepositoryImpl({
    required this._dio,
    required Directory directory,
    required this._resolver,
  }) : _cacheFile = File(p.join(directory.path, 'books.json')),
       _validatorFile = File(p.join(directory.path, 'books.json.validators'));

  final Dio _dio;
  final UrlResolver _resolver;
  final File _cacheFile;

  /// Remembers the ETag / Last-Modified of the cached copy, for revalidation.
  final File _validatorFile;

  @override
  Future<CatalogSnapshot> load() async {
    try {
      final response = await _dio.getUri<String>(
        AppConfig.catalogUri,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Cache-Control': 'no-cache', ...await _validators()},
          // 304 is a success here, not an error.
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 300) || status == 304),
        ),
      );

      if (response.statusCode == 304) {
        final snapshot = await _readCache(problem: null);
        if (snapshot != null) {
          await _touchCache();
          return CatalogSnapshot(
            books: snapshot.books,
            fromCache: true,
            syncedAt: DateTime.now(),
          );
        }
        // The cache vanished after we sent its validators; fall through to a
        // plain re-download on the next refresh.
        throw const CatalogUnavailable();
      }

      final body = response.data ?? '';
      final books = await _parse(body);
      await _writeCache(body, response.headers);
      return CatalogSnapshot(
        books: books,
        fromCache: false,
        syncedAt: DateTime.now(),
      );
    } on DioException catch (error, stack) {
      developer.log('Catalog sync failed', error: error, stackTrace: stack);
      return _fallback(
        error.type == DioExceptionType.badResponse
            ? CatalogProblem.serverError
            : CatalogProblem.offline,
      );
    } on FormatException catch (error, stack) {
      developer.log('Catalog is malformed', error: error, stackTrace: stack);
      return _fallback(CatalogProblem.invalidContent);
    } on Failure {
      rethrow;
    } on Exception catch (error, stack) {
      developer.log('Catalog sync failed', error: error, stackTrace: stack);
      return _fallback(CatalogProblem.offline);
    }
  }

  @override
  Future<void> clearCache() async {
    if (await _cacheFile.exists()) await _cacheFile.delete();
    if (await _validatorFile.exists()) await _validatorFile.delete();
  }

  Future<CatalogSnapshot> _fallback(CatalogProblem problem) async {
    final snapshot = await _readCache(problem: problem);
    if (snapshot != null) return snapshot;
    throw CatalogUnavailable(switch (problem) {
      CatalogProblem.offline => 'The archive could not be reached.',
      CatalogProblem.serverError =>
        'The archive returned an error. Try again later.',
      CatalogProblem.invalidContent =>
        'The archive sent a catalog this app cannot read.',
    });
  }

  Future<CatalogSnapshot?> _readCache({
    required CatalogProblem? problem,
  }) async {
    try {
      if (await _cacheFile.exists()) {
        return CatalogSnapshot(
          books: await _parse(await _cacheFile.readAsString()),
          fromCache: true,
          syncedAt: await _cacheFile.lastModified(),
          problem: problem,
        );
      }
    } on Exception catch (error, stack) {
      developer.log(
        'Cached catalog unreadable',
        error: error,
        stackTrace: stack,
      );
    }
    return null;
  }

  /// Conditional-request headers, only if there is a cache to fall back on.
  Future<Map<String, String>> _validators() async {
    try {
      if (!await _cacheFile.exists() || !await _validatorFile.exists()) {
        return const {};
      }
      final json = jsonDecode(await _validatorFile.readAsString());
      if (json is! Map<String, Object?>) return const {};
      final etag = json['etag'];
      final modified = json['lastModified'];
      return {
        if (etag is String && etag.isNotEmpty) 'If-None-Match': etag,
        if (modified is String && modified.isNotEmpty)
          'If-Modified-Since': modified,
      };
    } on Exception catch (error) {
      developer.log('Could not read catalog validators', error: error);
      return const {};
    }
  }

  Future<void> _writeCache(String body, Headers headers) async {
    try {
      final temp = File('${_cacheFile.path}.tmp');
      await temp.writeAsString(body, flush: true);
      await temp.rename(_cacheFile.path);
      await _validatorFile.writeAsString(
        jsonEncode({
          'etag': headers.value(HttpHeaders.etagHeader),
          'lastModified': headers.value(HttpHeaders.lastModifiedHeader),
        }),
        flush: true,
      );
    } on FileSystemException catch (error) {
      developer.log('Could not cache catalog', error: error);
    }
  }

  /// Records "validated just now" in the cache file's modification time.
  Future<void> _touchCache() async {
    try {
      await _cacheFile.setLastModified(DateTime.now());
    } on FileSystemException catch (error) {
      developer.log('Could not touch catalog cache', error: error);
    }
  }

  static const int _isolateThreshold = 64 * 1024;

  Future<List<Book>> _parse(String body) async {
    if (body.length < _isolateThreshold) {
      return _parseCatalog(body, _resolver.base);
    }
    return _parseInBackground(body, _resolver.base);
  }
}

Future<List<Book>> _parseInBackground(String body, Uri base) =>
    Isolate.run(() => _parseCatalog(body, base));

List<Book> _parseCatalog(String body, Uri base) {
  final resolver = UrlResolver(base);
  final decoded = jsonDecode(body);
  if (decoded is! List<Object?>) {
    throw const FormatException('Catalog root must be a list');
  }
  final books = <int, Book>{};
  for (final entry in decoded) {
    try {
      if (entry is! Map<String, Object?>) {
        throw const FormatException('Entry is not an object');
      }
      final book = BookDto.fromJson(entry, resolver);
      books[book.id] = book;
    } on FormatException catch (error) {
      developer.log('Skipping catalog entry', error: error);
    }
  }
  if (books.isEmpty && decoded.isNotEmpty) {
    throw const FormatException('No readable entries in catalog');
  }
  return books.values.toList(growable: false);
}
