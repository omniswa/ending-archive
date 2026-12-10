import 'book.dart';

/// Why the catalog came from the local cache instead of a fresh download.
enum CatalogProblem {
  /// The archive could not be reached (no network, timeout, TLS failure).
  offline('Offline: showing the saved catalog.'),

  /// The archive answered with an HTTP error.
  serverError('The archive is having trouble: showing the saved catalog.'),

  /// The archive answered, but the catalog could not be understood.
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

  /// True when [books] were read from disk. This is also the case after a
  /// successful revalidation (HTTP 304), in which case [problem] is null.
  final bool fromCache;
  final DateTime syncedAt;

  /// Set only when a fresh copy was needed but could not be obtained.
  final CatalogProblem? problem;
}

abstract interface class CatalogRepository {
  Future<CatalogSnapshot> load();

  Future<void> clearCache();
}
