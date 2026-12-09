enum BookFormat {
  pdf('pdf'),
  text('txt'),
  unsupported('bin');

  const BookFormat(this.extension);

  final String extension;

  /// Chosen from the URL path. A path with no extension is assumed to be a PDF.
  static BookFormat fromUri(Uri uri) {
    final name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    if (dot < 0) return BookFormat.pdf;
    return switch (name.substring(dot + 1).toLowerCase()) {
      'pdf' => BookFormat.pdf,
      'txt' => BookFormat.text,
      _ => BookFormat.unsupported,
    };
  }
}

/// One catalog entry with its URLs already resolved.
final class Book {
  const Book({
    required this.id,
    required this.version,
    required this.title,
    required this.author,
    required this.added,
    required this.coverUrl,
    required this.fileUrl,
  });

  final int id;
  final String version;
  final String title;
  final String author;
  final DateTime added;
  final Uri coverUrl;
  final Uri fileUrl;

  BookFormat get format => BookFormat.fromUri(fileUrl);
}
