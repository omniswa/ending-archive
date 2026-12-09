import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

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
  }) : _cacheFile = File(p.join(directory.path, 'books.json'));

  final Dio _dio;
  final UrlResolver _resolver;
  final File _cacheFile;

  @override
  Future<CatalogSnapshot> load() async {
    try {
      final response = await _dio.getUri<String>(
        AppConfig.catalogUri,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Cache-Control': 'no-cache'},
        ),
      );
      final body = response.data ?? '';
      // Parse before caching so a bad response never replaces a good copy.
      final books = _parse(body);
      await _writeCache(body);
      return CatalogSnapshot(
        books: books,
        fromCache: false,
        syncedAt: DateTime.now(),
      );
    } on Exception catch (error, stack) {
      developer.log('Catalog sync failed', error: error, stackTrace: stack);
      return _loadCached();
    }
  }

  @override
  Future<void> clearCache() async {
    if (await _cacheFile.exists()) await _cacheFile.delete();
  }

  Future<CatalogSnapshot> _loadCached() async {
    try {
      if (await _cacheFile.exists()) {
        return CatalogSnapshot(
          books: _parse(await _cacheFile.readAsString()),
          fromCache: true,
          syncedAt: await _cacheFile.lastModified(),
        );
      }
    } on Exception catch (error, stack) {
      developer.log(
        'Cached catalog unreadable',
        error: error,
        stackTrace: stack,
      );
    }
    throw const CatalogUnavailable();
  }

  Future<void> _writeCache(String body) async {
    try {
      final temp = File('${_cacheFile.path}.tmp');
      await temp.writeAsString(body, flush: true);
      await temp.rename(_cacheFile.path);
    } on FileSystemException catch (error) {
      developer.log('Could not cache catalog', error: error);
    }
  }

  /// Skips malformed entries, but rejects a catalog with no valid entry at all.
  List<Book> _parse(String body) {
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
        final book = BookDto.fromJson(entry, _resolver);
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
}
