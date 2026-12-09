import 'book.dart';

final class CatalogSnapshot {
  const CatalogSnapshot({
    required this.books,
    required this.fromCache,
    required this.syncedAt,
  });

  final List<Book> books;

  /// True when the network failed and the on-disk copy is being shown.
  final bool fromCache;
  final DateTime syncedAt;
}

abstract interface class CatalogRepository {
  /// Network first, falling back to the cached catalog.
  Future<CatalogSnapshot> load();

  Future<void> clearCache();
}
