import 'dart:io';

import '../../catalog/domain/book.dart';
import 'library_book.dart';
import 'reading_position.dart';

final class DownloadProgress {
  const DownloadProgress(this.received, this.total);

  final int received;

  /// Total size in bytes, or a value <= 0 when the server did not say.
  final int total;

  /// 0..1, or null when the size is unknown.
  double? get fraction =>
      total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : null;
}

abstract interface class LibraryRepository {
  Future<Map<int, LibraryBook>> loadAll();

  Future<void> syncMetadata(List<Book> books);

  /// Downloads [book]. Progress events are emitted while it downloads and the
  /// stream completes once the book is stored and recorded.
  ///
  /// Failures arrive as `Failure` errors. Cancelling the subscription cancels
  /// the request and keeps the partial file so a later call can resume it.
  Stream<DownloadProgress> download(Book book);

  Future<File?> fileFor(LibraryBook item);

  /// Forgets downloads whose file no longer exists on disk. Returns how many.
  Future<int> reconcileDownloads();

  Future<void> deleteDownload(int id);

  Future<void> deleteAllDownloads();

  Future<void> savePosition(int id, ReadingPosition position, DateTime at);

  Future<void> resetProgress({int? id});

  Future<int> downloadedBytes();
}
