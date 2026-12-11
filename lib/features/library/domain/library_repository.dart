import 'dart:io';

import '../../catalog/domain/book.dart';
import 'library_book.dart';
import 'reading_position.dart';

final class DownloadProgress {
  const DownloadProgress(this.received, this.total);

  final int received;

  final int total;

  double? get fraction =>
      total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : null;
}

abstract interface class LibraryRepository {
  Future<Map<int, LibraryBook>> loadAll();

  Future<void> syncMetadata(List<Book> books);

  Future<bool> importBook(File source);

  Stream<DownloadProgress> download(Book book);

  Future<File?> fileFor(LibraryBook item);
  Future<int> reconcileDownloads();

  Future<void> deleteDownload(int id);

  Future<void> deleteAllDownloads();

  Future<void> savePosition(int id, ReadingPosition position, DateTime at);

  Future<void> resetProgress({int? id});

  Future<int> downloadedBytes();
}
