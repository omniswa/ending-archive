import '../../catalog/domain/book.dart';
import 'reading_position.dart';

/// A book plus everything this device knows about it.
final class LibraryBook {
  const LibraryBook({
    required this.book,
    this.localFileName,
    this.downloadedVersion,
    this.downloadedUrl,
    this.position,
    this.lastReadAt,
  });

  final Book book;
  final String? localFileName;
  final String? downloadedVersion;
  final String? downloadedUrl;
  final ReadingPosition? position;
  final DateTime? lastReadAt;

  bool get isDownloaded => localFileName != null;

  bool get updateAvailable =>
      isDownloaded &&
      (downloadedVersion != book.version ||
          downloadedUrl != book.fileUrl.toString());

  bool get isUnread => lastReadAt == null;

  bool get isFinished => !isUnread && progress >= 1;

  bool get isInProgress => !isUnread && !isFinished;

  double get progress => position?.percent ?? 0;

  /// Format of the file on disk, which can differ from a newer remote one.
  BookFormat get localFormat => localFileName == null
      ? book.format
      : BookFormat.fromUri(Uri(path: localFileName));

  LibraryBook withBook(Book value) => LibraryBook(
        book: value,
        localFileName: localFileName,
        downloadedVersion: downloadedVersion,
        downloadedUrl: downloadedUrl,
        position: position,
        lastReadAt: lastReadAt,
      );
}
