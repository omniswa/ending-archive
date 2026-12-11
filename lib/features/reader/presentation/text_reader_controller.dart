import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/providers.dart';
import '../../library/domain/library_book.dart';
import '../../library/domain/reading_position.dart';
import '../../settings/domain/reader_settings.dart';
import '../data/text_pagination_cache.dart';
import '../data/text_paginator.dart';
import '../domain/text_decoder.dart';
import '../domain/text_page_range.dart';
import 'position_saver.dart';

final textPaginationCacheProvider = Provider<TextPaginationCache>(
  (ref) => TextPaginationCache(ref.watch(databaseProvider)),
);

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

final class _PendingJump {
  const _PendingJump(this.page, {required this.restoring});

  final int page;

  final bool restoring;
}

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

  static const int _maxSyncAttempts = 5;
  static const Duration _animatedJump = Duration(milliseconds: 220);

  final LibraryBook item;
  final File file;
  final TextPaginationCache _paginationCache;
  final PositionSaver _saver;
  final ValueNotifier<ReadingPosition?> position = ValueNotifier(null);
  final ValueNotifier<int> pagesGenerated = ValueNotifier(0);
  late final Future<String> source = _load();

  Future<PaginatedText?>? _pagination;
  PaginationCancellationToken? _cancellation;
  String? _paginationSource;
  PaginationSpec? _paginationSpec;
  String? _documentKey;
  int _generation = 0;

  List<TextPageRange>? _pages;
  int? _anchor;
  double _pageStride = 0;
  bool _disposed = false;

  _PendingJump? _jump;
  bool _syncScheduled = false;
  int _syncAttempts = 0;

  PageController? _pager;
  ScrollController? _scroll;

  bool get _restoring => _jump?.restoring ?? false;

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

    return _pagination =
        Future<PaginatedText?>.microtask(() {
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
        }).then((result) {
          if (result != null && !_disposed && generation == _generation) {
            _attachPages(result.pages);
          }
          return result;
        });
  }

  void _attachPages(List<TextPageRange> pages) {
    if (identical(_pages, pages)) return;
    final firstTime = _pages == null;
    _pages = pages;
    final page = pageForAnchor(pages);
    if (firstTime) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) _record(page, offset: _anchor);
      });
    } else {
      _queueJump(page, restoring: true);
    }
  }

  // ---- Position -------------------------------------------------------------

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
        ((controller.offset + _pageStride / 2) / _pageStride)
            .floor()
            .clamp(0, pages.length - 1)
            .toInt() +
        1;
    if (position.value?.page != page) _record(page);
  }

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

  bool _jumpNow(int page, ScrollLayout layout, {bool animate = false}) {
    if (layout == ScrollLayout.vertical) {
      final controller = _scroll;
      if (controller == null || !controller.hasClients || _pageStride <= 0) {
        return false;
      }
      final offset = (page - 1) * _pageStride;
      if (animate) {
        unawaited(
          controller.animateTo(
            offset,
            duration: _animatedJump,
            curve: Curves.easeInOut,
          ),
        );
      } else {
        controller.jumpTo(offset);
      }
      return true;
    }
    final controller = _pager;
    if (controller == null || !controller.hasClients) return false;
    controller.jumpToPage(page - 1);
    return true;
  }

  void _queueJump(int page, {required bool restoring}) {
    _jump = _PendingJump(page, restoring: restoring);
    _syncAttempts = 0;
  }

  void jumpToPage(int page, ScrollLayout layout) {
    final count = _pages?.length ?? item.position?.pageCount ?? page;
    final target = page.clamp(1, count).toInt();
    if (_jumpNow(target, layout, animate: true)) {
      _jump = null;
    } else {
      _queueJump(target, restoring: _restoring);
    }
  }

  void syncAfterBuild({required int pageCount, required ScrollLayout layout}) {
    if (_jump == null || _syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!_disposed) _applyJump(pageCount, layout);
    });
  }

  void _applyJump(int pageCount, ScrollLayout layout) {
    final pending = _jump;
    if (pending == null) return;
    final target = pending.page.clamp(1, pageCount).toInt();
    if (!_jumpNow(target, layout) && ++_syncAttempts < _maxSyncAttempts) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (!_disposed) _applyJump(pageCount, layout);
        })
        ..scheduleFrame();
      return;
    }
    _jump = null;
    _syncAttempts = 0;
    if (pending.restoring) _record(target, offset: _anchor);
  }

  void onSettingsChanged(ReaderSettings? previous, ReaderSettings next) {
    final layoutChanged = previous?.scrollLayout != next.scrollLayout;
    final spacingChanged = previous?.pageGap != next.pageGap;
    if (!layoutChanged &&
        (!spacingChanged || next.scrollLayout != ScrollLayout.vertical)) {
      return;
    }
    final pages = _pages;
    if (pages == null) return;
    _queueJump(pageForAnchor(pages), restoring: true);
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
