import 'dart:io';

import '../../catalog/domain/book.dart';
import 'library_book.dart';
import 'reading_position.dart';

abstract interface class LibraryRepository {
  Future<Map<int, LibraryBook>> loadAll();

  /// Inserts or refreshes metadata without touching local state.
  Future<void> syncMetadata(List<Book> books);

  /// Downloads the book. Completing [cancelSignal] aborts the transfer.
  Future<void> download(
    Book book, {
    required void Function(int received, int total) onProgress,
    required Future<void> cancelSignal,
  });

  /// The local file, or null if it is missing.
  Future<File?> fileFor(LibraryBook item);

  Future<void> deleteDownload(int id);

  Future<void> deleteAllDownloads();

  Future<void> savePosition(int id, ReadingPosition position, DateTime at);

  Future<void> resetProgress({int? id});

  Future<int> downloadedBytes();
}
