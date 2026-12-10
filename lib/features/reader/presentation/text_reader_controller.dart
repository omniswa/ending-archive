import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../library/domain/library_book.dart';
import '../../library/domain/reading_position.dart';
import '../../settings/domain/reader_settings.dart';
import '../data/text_pagination_cache.dart';
import '../data/text_paginator.dart';
import '../domain/text_decoder.dart';
import '../domain/text_page_range.dart';
import 'position_saver.dart';

/// Everything that decides how a text page set is produced. Two equal specs
/// produce identical pages, so an equal spec never triggers re-pagination.
final class PaginationSpec {
  const PaginationSpec({
    required this.maxWidth,
    required this.maxHeight,
    required this.style,
    required this.textDirection,
    required this.textScaler,
    required this.locale,
    required this.textAlign,
  });

  final double maxWidth;
  final double maxHeight;
  final TextStyle style;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final Locale locale;
  final TextAlign textAlign;

  @override
  bool operator ==(Object other) =>
      other is PaginationSpec &&
      other.maxWidth == maxWidth &&
      other.maxHeight == maxHeight &&
      other.style == style &&
      other.textDirection == textDirection &&
      other.textScaler == textScaler &&
      other.locale == locale &&
      other.textAlign == textAlign;

  @override
  int get hashCode => Object.hash(
    maxWidth,
    maxHeight,
    style,
    textDirection,
    textScaler,
    locale,
    textAlign,
  );
}

/// Owns the state of one open text book: loading, pagination, the reading
/// position and page jumps. The widget only renders what this exposes.
class TextReaderController with WidgetsBindingObserver {
  TextReaderController({
    required this.item,
    required this.file,
    required this._paginationCache,
    required SavePosition savePosition,
  }) : _saver = PositionSaver(save: savePosition, bookId: item.book.id),
       _anchor = item.position?.charOffset {
    WidgetsBinding.instance.addObserver(this);
  }

  final LibraryBook item;
  final File file;
  final TextPaginationCache _paginationCache;
  final PositionSaver _saver;

  /// Current position, for the scrubber. Null until the first page is shown.
  final ValueNotifier<ReadingPosition?> position = ValueNotifier(null);

  /// Pages produced so far while paginating (throttled).
  final ValueNotifier<int> pagesGenerated = ValueNotifier(0);

  /// The decoded book text.
  late final Future<String> source = _load();

  Future<PaginatedText?>? _pagination;
  PaginationCancellationToken? _cancellation;
  String? _paginationSource;
  PaginationSpec? _paginationSpec;
  String? _documentKey;
  int _generation = 0;

  List<TextPageRange>? _pages;
  int? _anchor;
  bool _restoring = false;
  int? _pendingPage;
  double _pageStride = 0;
  bool _disposed = false;

  PageController? _pager;
  ScrollController? _scroll;

  // ---- Loading and pagination ----------------------------------------------

  Future<String> _load() async {
    final stat = await file.stat();
    final text = await loadTextInBackground(file.path);
    if (_disposed) return '';
    _documentKey =
        '${file.absolute.path}|${stat.size}|'
        '${stat.modified.microsecondsSinceEpoch}';
    return text;
  }

  /// Paginates [text] for [spec]. Calling again with the same inputs returns
  /// the same future; different inputs cancel the pagination in flight.
  Future<PaginatedText?> paginate(String text, PaginationSpec spec) {
    final existing = _pagination;
    if (existing != null &&
        identical(_paginationSource, text) &&
        _paginationSpec == spec) {
      return existing;
    }

    _cancellation?.cancel();
    final token = PaginationCancellationToken();
    final generation = ++_generation;
    _cancellation = token;
    _paginationSource = text;
    _paginationSpec = spec;
    final progressTimer = Stopwatch()..start();

    // The microtask runs after the current build, so resetting the progress
    // notifier here never notifies a listener in the middle of a build.
    return _pagination = Future<PaginatedText?>.microtask(() {
      if (_disposed) return null;
      pagesGenerated.value = 0;
      return paginateText(
        text,
        cacheKey: _documentKey,
        loadCachedPages: (key, sourceLength) => _paginationCache.read(
          bookId: item.book.id,
          cacheKey: key,
          sourceLength: sourceLength,
        ),
        saveCachedPages: (key, pages) => _paginationCache.write(
          bookId: item.book.id,
          cacheKey: key,
          pages: pages,
        ),
        cancellationToken: token,
        maxWidth: spec.maxWidth,
        maxHeight: spec.maxHeight,
        style: spec.style,
        textDirection: spec.textDirection,
        textScaler: spec.textScaler,
        locale: spec.locale,
        textAlign: spec.textAlign,
        onProgress: (pageCount) {
          if (_disposed ||
              generation != _generation ||
              progressTimer.elapsed < const Duration(milliseconds: 100)) {
            return;
          }
          progressTimer.reset();
          pagesGenerated.value = pageCount;
        },
      );
    });
  }

  /// Call with the pages the view is about to show. A different page set
  /// (after a font or orientation change) restores the reading anchor.
  void attachPages(List<TextPageRange> pages) {
    if (identical(_pages, pages)) return;
    final isFirst = _pages == null;
    _pages = pages;
    final page = pageForAnchor(pages);
    if (isFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) _record(page, offset: _anchor);
      });
    } else {
      _restoring = true;
      _pendingPage = page;
    }
  }

  // ---- Position -------------------------------------------------------------

  /// The 1-based page that holds the saved reading anchor.
  int pageForAnchor(List<TextPageRange> pages) {
    final anchor = _anchor;
    if (anchor != null) return pageIndexForOffset(pages, anchor) + 1;
    final legacy = item.position?.page ?? 1;
    return legacy.clamp(1, pages.length).toInt();
  }

  void _record(int page, {int? offset}) {
    final pages = _pages;
    if (pages == null) return;
    final index = (page - 1).clamp(0, pages.length - 1).toInt();
    final range = pages[index];
    final anchor =
        offset != null && offset >= range.start && offset <= range.end
        ? offset
        : range.start;
    _anchor = anchor;
    final next = ReadingPosition(
      page: index + 1,
      pageCount: pages.length,
      charOffset: anchor,
    );
    if (next == position.value) return;
    position.value = next;
    _saver.schedule(next);
  }

  void _onScrollChanged() {
    if (_restoring) return;
    final controller = _scroll;
    final pages = _pages;
    if (controller == null ||
        !controller.hasClients ||
        pages == null ||
        _pageStride <= 0) {
      return;
    }
    final page =
        (controller.offset / _pageStride)
            .floor()
            .clamp(0, pages.length - 1)
            .toInt() +
        1;
    if (position.value?.page != page) _record(page);
  }

  /// For `PageView.onPageChanged`.
  void onPagerPageChanged(int index) {
    if (!_restoring) _record(index + 1);
  }

  // ---- Scroll / page controllers -------------------------------------------

  ScrollController scrollController({
    required int initialPage,
    required double pageStride,
  }) {
    _pageStride = pageStride;
    return _scroll ??= ScrollController(
      initialScrollOffset: (initialPage - 1) * pageStride,
    )..addListener(_onScrollChanged);
  }

  PageController pageController({required int initialPage}) =>
      _pager ??= PageController(initialPage: initialPage - 1);

  // ---- Jumps ----------------------------------------------------------------

  void jumpToPage(int page, ScrollLayout layout) {
    final count = _pages?.length ?? item.position?.pageCount ?? page;
    final targetPage = page.clamp(1, count).toInt();
    if (layout == ScrollLayout.vertical) {
      final controller = _scroll;
      if (controller?.hasClients == true && _pageStride > 0) {
        _pendingPage = null;
        controller!.animateTo(
          (targetPage - 1) * _pageStride,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
        );
      } else {
        _pendingPage = targetPage;
      }
      return;
    }
    final controller = _pager;
    if (controller?.hasClients != true) {
      _pendingPage = targetPage;
    } else {
      _pendingPage = null;
      controller!.jumpToPage(targetPage - 1);
    }
  }

  /// Call after the reader is built. Performs a jump that could not run
  /// earlier because a controller had no clients yet.
  void applyPendingJump({
    required int pageCount,
    required ScrollLayout scrollLayout,
    required double pageStride,
  }) {
    if (_pendingPage == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      final page = _pendingPage;
      if (page == null) return;
      final target = page.clamp(1, pageCount).toInt();
      var moved = false;
      if (scrollLayout == ScrollLayout.vertical) {
        final controller = _scroll;
        if (controller != null && controller.hasClients && pageStride > 0) {
          controller.jumpTo((target - 1) * pageStride);
          moved = true;
        }
      } else {
        final controller = _pager;
        if (controller != null && controller.hasClients) {
          controller.jumpToPage(target - 1);
          moved = true;
        }
      }
      if (_restoring) {
        _restoring = false;
        _pendingPage = null;
        _record(target, offset: _anchor);
      } else if (moved) {
        _pendingPage = null;
      }
    });
  }

  /// Keeps the reader on the same page when the layout or spacing changes.
  void onSettingsChanged(ReaderSettings? previous, ReaderSettings next) {
    final layoutChanged = previous?.scrollLayout != next.scrollLayout;
    final spacingChanged = previous?.pageGap != next.pageGap;
    if (!layoutChanged &&
        (!spacingChanged || next.scrollLayout != ScrollLayout.vertical)) {
      return;
    }
    final pages = _pages;
    if (pages == null) return;
    final page = pageForAnchor(pages);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      if (next.scrollLayout == ScrollLayout.vertical &&
          _scroll?.hasClients == true &&
          _pageStride > 0) {
        _scroll!.jumpTo((page - 1) * _pageStride);
      } else if (next.scrollLayout == ScrollLayout.horizontal &&
          _pager?.hasClients == true) {
        _pager!.jumpToPage(page - 1);
      }
    });
  }

  // ---- Lifecycle ------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saver.flush();
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _cancellation?.cancel();
    _saver.flush();
    _pager?.dispose();
    _scroll
      ?..removeListener(_onScrollChanged)
      ..dispose();
    position.dispose();
    pagesGenerated.dispose();
  }
}
