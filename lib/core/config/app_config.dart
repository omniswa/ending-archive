/// Static configuration for the remote archive.
abstract final class AppConfig {
  static final Uri baseUri = Uri.parse('https://ending-archive.github.io/');
  static final Uri catalogUri = baseUri.resolve('books.json');

  static const Duration connectTimeout = Duration(seconds: 10);

  /// Maximum silence between two chunks, not the total transfer time.
  static const Duration receiveTimeout = Duration(seconds: 30);
}
