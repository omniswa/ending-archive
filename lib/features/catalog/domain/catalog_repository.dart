import 'book.dart';

enum CatalogProblem {
  offline('Offline: showing the saved catalog.'),

  serverError('The archive is having trouble: showing the saved catalog.'),

  invalidContent(
    'The archive sent an unreadable catalog: showing the saved copy.',
  );

  const CatalogProblem(this.bannerText);
  final String bannerText;
}

final class CatalogSnapshot {
  const CatalogSnapshot({
    required this.books,
    required this.fromCache,
    required this.syncedAt,
    this.problem,
  });

  final List<Book> books;
  final bool fromCache;
  final DateTime syncedAt;
  final CatalogProblem? problem;
}

abstract interface class CatalogRepository {
  Future<CatalogSnapshot> load();

  Future<void> clearCache();
}
