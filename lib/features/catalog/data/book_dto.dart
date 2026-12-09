import '../../../core/utils/url_resolver.dart';
import '../domain/book.dart';

/// Parses one `books.json` entry.
abstract final class BookDto {
  static Book fromJson(Map<String, Object?> json, UrlResolver resolver) {
    final id = json['id'];
    if (id is! int) throw const FormatException('"id" must be an integer');

    String read(String key) {
      final value = json[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      throw FormatException('"$key" must be a non-empty string (book $id)');
    }

    return Book(
      id: id,
      version: read('version'),
      title: read('title'),
      author: read('author'),
      added: DateTime.parse(read('added')),
      coverUrl: resolver.resolve(read('cover')),
      fileUrl: resolver.resolve(read('file')),
    );
  }
}
