import '../../library/domain/library_book.dart';

enum BookSort {
  newest('Newest'),
  oldest('Oldest'),
  titleAscending('Title: A to Z'),
  titleDescending('Title: Z to A'),
  author('Author: A to Z');

  const BookSort(this.label);

  final String label;
}

enum BookFilter {
  all('All Books'),
  downloaded('Downloaded'),
  unread('Unread'),
  inProgress('In Progress'),
  lastRead('Last Read');

  const BookFilter(this.label);

  final String label;
}

final class CatalogQuery {
  const CatalogQuery({
    this.search = '',
    this.sort = BookSort.newest,
    this.filter = BookFilter.all,
  });

  final String search;
  final BookSort sort;
  final BookFilter filter;

  CatalogQuery copyWith({String? search, BookSort? sort, BookFilter? filter}) {
    return CatalogQuery(
      search: search ?? this.search,
      sort: sort ?? this.sort,
      filter: filter ?? this.filter,
    );
  }

  List<LibraryBook> apply(List<LibraryBook> books) {
    final needle = search.trim().toLowerCase();
    final result = books.where((item) {
      final matchesText =
          needle.isEmpty ||
          item.book.title.toLowerCase().contains(needle) ||
          item.book.author.toLowerCase().contains(needle);
      final matchesFilter = switch (filter) {
        BookFilter.all => true,
        BookFilter.downloaded => item.isDownloaded,
        BookFilter.unread => item.isUnread,
        BookFilter.inProgress => item.isInProgress,
        BookFilter.lastRead => !item.isUnread,
      };
      return matchesText && matchesFilter;
    }).toList();

    result.sort(filter == BookFilter.lastRead ? _byLastRead : _compare);
    return result;
  }

  int _byLastRead(LibraryBook a, LibraryBook b) =>
      b.lastReadAt!.compareTo(a.lastReadAt!);

  int _compare(LibraryBook a, LibraryBook b) {
    int text(String x, String y) => x.toLowerCase().compareTo(y.toLowerCase());
    final x = a.book;
    final y = b.book;
    final order = switch (sort) {
      BookSort.newest => y.added.compareTo(x.added),
      BookSort.oldest => x.added.compareTo(y.added),
      BookSort.titleAscending => text(x.title, y.title),
      BookSort.titleDescending => text(y.title, x.title),
      BookSort.author => text(x.author, y.author),
    };
    return order != 0 ? order : text(x.title, y.title);
  }
}
