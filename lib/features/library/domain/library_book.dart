import '../../catalog/domain/book.dart';
import 'reading_position.dart';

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

  BookFormat get localFormat => localFileName == null
      ? book.format
      : BookFormat.fromUri(Uri(path: localFileName));

  /// Returns a copy with the given fields replaced. Fields can be replaced but
  /// not cleared; clearing local state goes through the repository, which
  /// reloads from the database.
  LibraryBook copyWith({
    Book? book,
    String? localFileName,
    String? downloadedVersion,
    String? downloadedUrl,
    ReadingPosition? position,
    DateTime? lastReadAt,
  }) => LibraryBook(
    book: book ?? this.book,
    localFileName: localFileName ?? this.localFileName,
    downloadedVersion: downloadedVersion ?? this.downloadedVersion,
    downloadedUrl: downloadedUrl ?? this.downloadedUrl,
    position: position ?? this.position,
    lastReadAt: lastReadAt ?? this.lastReadAt,
  );
}
