import 'book.dart';

final class CatalogSnapshot {
  const CatalogSnapshot({
    required this.books,
    required this.fromCache,
    required this.syncedAt,
  });

  final List<Book> books;
  final bool fromCache;
  final DateTime syncedAt;
}

abstract interface class CatalogRepository {
  Future<CatalogSnapshot> load();

  Future<void> clearCache();
}
