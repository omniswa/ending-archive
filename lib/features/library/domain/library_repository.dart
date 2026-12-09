import 'dart:io';

import '../../catalog/domain/book.dart';
import 'library_book.dart';
import 'reading_position.dart';

abstract interface class LibraryRepository {
  Future<Map<int, LibraryBook>> loadAll();

  Future<void> syncMetadata(List<Book> books);

  Future<void> download(
    Book book, {
    required void Function(int received, int total) onProgress,
    required Future<void> cancelSignal,
  });

  Future<File?> fileFor(LibraryBook item);

  Future<void> deleteDownload(int id);

  Future<void> deleteAllDownloads();

  Future<void> savePosition(int id, ReadingPosition position, DateTime at);

  Future<void> resetProgress({int? id});

  Future<int> downloadedBytes();
}
