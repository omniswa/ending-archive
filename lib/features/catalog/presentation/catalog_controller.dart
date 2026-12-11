import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../library/domain/library_book.dart';
import '../../library/presentation/library_controller.dart';
import '../data/catalog_repository_impl.dart';
import '../data/cover_cache.dart';
import '../domain/book.dart';
import '../domain/catalog_query.dart';
import '../domain/catalog_repository.dart';

final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => CatalogRepositoryImpl(
    dio: ref.watch(dioProvider),
    directory: ref.watch(documentsDirectoryProvider),
    resolver: ref.watch(urlResolverProvider),
  ),
);

final coverCacheProvider = Provider<CoverCache>((ref) => CoverCache());

final catalogProvider =
    AsyncNotifierProvider<CatalogController, CatalogSnapshot>(
      CatalogController.new,
    );

class CatalogController extends AsyncNotifier<CatalogSnapshot> {
  @override
  Future<CatalogSnapshot> build() => _load();

  Future<void> refresh() async {
    state = await AsyncValue.guard(_load);
  }

  Future<CatalogSnapshot> _load() async {
    final snapshot = await ref.read(catalogRepositoryProvider).load();
    await ref.read(libraryProvider.future);
    await ref.read(libraryProvider.notifier).syncMetadata(snapshot.books);
    if (!snapshot.fromCache) {
      unawaited(ref.read(coverCacheProvider).prefetch(snapshot.books));
    }
    return snapshot;
  }
}

final catalogQueryProvider =
    NotifierProvider<CatalogQueryController, CatalogQuery>(
      CatalogQueryController.new,
    );

class CatalogQueryController extends Notifier<CatalogQuery> {
  @override
  CatalogQuery build() => const CatalogQuery();

  void search(String value) => state = state.copyWith(search: value);

  void sort(BookSort value) => state = state.copyWith(sort: value);

  void filter(BookFilter value) => state = state.copyWith(filter: value);
}

final allBooksProvider = Provider<AsyncValue<List<LibraryBook>>>((ref) {
  final catalog = ref.watch(catalogProvider);
  final records = ref.watch(libraryProvider).value ?? const {};
  final snapshot = catalog.value;

  List<LibraryBook> merge(List<Book> books) {
    final listed = {for (final book in books) book.id};
    return [
      for (final book in books)
        records[book.id]?.copyWith(book: book) ?? LibraryBook(book: book),
      for (final record in records.values)
        if (record.isDownloaded &&
            !record.isImported &&
            !listed.contains(record.book.id))
          record,
    ];
  }

  if (snapshot != null) return AsyncData(merge(snapshot.books));
  if (catalog.hasError) {
    final local = merge(const []);
    return local.isNotEmpty
        ? AsyncData(local)
        : AsyncError(catalog.error!, catalog.stackTrace ?? StackTrace.empty);
  }
  return const AsyncLoading();
});

final visibleBooksProvider = Provider<AsyncValue<List<LibraryBook>>>((ref) {
  final query = ref.watch(catalogQueryProvider);
  return ref.watch(allBooksProvider).whenData(query.apply);
});
