import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class TextPageRange {
  const TextPageRange(this.start, this.end);

  final int start;
  final int end;
}

class PaginatedText {
  const PaginatedText({required this.source, required this.pages});

  final String source;
  final List<TextPageRange> pages;
}

final class PaginationCancellationToken {
  bool _isCancelled = false;

  bool get isCancelled => _isCancelled;

  void cancel() => _isCancelled = true;
}

int pageIndexForOffset(List<TextPageRange> pages, int offset) {
  var low = 0;
  var high = pages.length - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (pages[mid].start <= offset) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

typedef _PaginationCacheKey = ({
  String document,
  double maxWidth,
  double maxHeight,
  TextStyle style,
  TextDirection textDirection,
  TextScaler textScaler,
  Locale locale,
});

final Map<_PaginationCacheKey, List<TextPageRange>> _paginationCache = {};
const _maxCachedPaginations = 8;
const _maxCachedPageRanges = 50000;
var _cachedPageRangeCount = 0;
final RegExp _whitespace = RegExp(r'\s');
const _paginationCacheFormatVersion = 1;

Future<PaginatedText?> paginateText(
  String source, {
  String? cacheKey,
  Future<List<TextPageRange>?> Function(String key, int sourceLength)?
  loadCachedPages,
  Future<void> Function(String key, List<TextPageRange> pages)? saveCachedPages,
  PaginationCancellationToken? cancellationToken,
  required double maxWidth,
  required double maxHeight,
  required TextStyle style,
  required TextDirection textDirection,
  required TextScaler textScaler,
  required Locale locale,
  void Function(int pageCount)? onProgress,
}) async {
  if (cancellationToken?.isCancelled ?? false) return null;
  var text = source;
  if (text.contains('\r\n')) text = text.replaceAll('\r\n', '\n');
  if (text.contains('\uFEFF')) text = text.replaceAll('\uFEFF', '');
  text = text.trim();
  if (cancellationToken?.isCancelled ?? false) return null;

  final key = cacheKey == null
      ? null
      : (
          document: cacheKey,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
          style: style,
          textDirection: textDirection,
          textScaler: textScaler,
          locale: locale,
        );
  if (key != null) {
    final cachedPages = _paginationCache.remove(key);
    if (cachedPages != null) {
      _paginationCache[key] = cachedPages;
      return PaginatedText(source: text, pages: cachedPages);
    }
    final persistentCacheKey = _persistentCacheKey(key);
    final persistedPages = await loadCachedPages?.call(
      persistentCacheKey,
      text.length,
    );
    if (cancellationToken?.isCancelled ?? false) return null;
    if (persistedPages != null) {
      _rememberPagination(key, persistedPages);
      return PaginatedText(source: text, pages: persistedPages);
    }
  }
  if (text.isEmpty) {
    const pages = [TextPageRange(0, 0)];
    if (key != null) _rememberPagination(key, pages);
    if (key != null) {
      await saveCachedPages?.call(_persistentCacheKey(key), pages);
    }
    return PaginatedText(source: text, pages: pages);
  }

  bool fits(int start, int end) {
    final pageText = text.substring(start, end).trim();
    return _fits(
      pageText,
      0,
      pageText.length,
      maxWidth,
      maxHeight,
      style,
      textDirection,
      textScaler,
      locale,
    );
  }

  final pages = <TextPageRange>[];
  final batchTimer = Stopwatch()..start();
  var start = 0;
  var estimate = 0;
  while (start < text.length) {
    var end = _findPageEnd(text, start, estimate, fits, cancellationToken);
    if (end < 0) return null;

    if (end < text.length) {
      final boundary = text.lastIndexOf(_whitespace, end - 1);
      if (boundary > start) end = boundary;
    }
    if (end <= start) end = _advanceOverSurrogate(text, start + 1);

    if (text.substring(start, end).trim().isNotEmpty) {
      pages.add(TextPageRange(start, end));
    }
    estimate = end - start;
    start = end;

    if (batchTimer.elapsed >= const Duration(milliseconds: 8)) {
      onProgress?.call(pages.length);
      await Future<void>.delayed(Duration.zero);
      if (cancellationToken?.isCancelled ?? false) return null;
      batchTimer.reset();
    }
  }
  _reclaimFittingWords(text, pages, fits);
  final pageRanges = List<TextPageRange>.unmodifiable(
    pages.isEmpty ? const [TextPageRange(0, 0)] : pages,
  );
  if (cancellationToken?.isCancelled ?? false) return null;
  if (key != null) {
    _rememberPagination(key, pageRanges);
    await saveCachedPages?.call(_persistentCacheKey(key), pageRanges);
  }
  return PaginatedText(source: text, pages: pageRanges);
}

String _persistentCacheKey(_PaginationCacheKey key) => jsonEncode([
  _paginationCacheFormatVersion,
  key.document,
  key.maxWidth,
  key.maxHeight,
  key.style.toString(),
  key.textDirection.name,
  key.textScaler.toString(),
  key.locale.toString(),
]);

int _findPageEnd(
  String text,
  int start,
  int estimate,
  bool Function(int start, int end) fits,
  PaginationCancellationToken? token,
) {
  final length = text.length;
  var low = start;
  var high = length + 1;
  var probe = _advanceOverSurrogate(
    text,
    math.min(length, start + (estimate > 0 ? estimate : 512)),
  );

  while (true) {
    if (token?.isCancelled ?? false) return -1;
    if (fits(start, probe)) {
      low = probe;
      if (low >= length) return length;
    } else {
      high = probe;
    }

    if (high > length) {
      final next = math
          .min(length, low + math.max(1, (low - start) >> 4))
          .toInt();
      probe = _advanceOverSurrogate(text, next);
    } else {
      if (high - low <= 1) break;
      final mid = _avoidSurrogateSplit(text, (low + high) >> 1);
      if (mid <= low || mid >= high) break;
      probe = mid;
    }
  }
  return low;
}

void _reclaimFittingWords(
  String text,
  List<TextPageRange> pages,
  bool Function(int start, int end) fits,
) {
  var pageIndex = 0;
  while (pageIndex + 1 < pages.length) {
    final current = pages[pageIndex];
    final next = pages[pageIndex + 1];
    var wordStart = next.start;
    while (wordStart < next.end && _whitespace.hasMatch(text[wordStart])) {
      wordStart++;
    }

    if (wordStart == next.end) {
      pages[pageIndex] = TextPageRange(current.start, next.end);
      pages.removeAt(pageIndex + 1);
      continue;
    }

    var wordEnd = wordStart;
    while (wordEnd < next.end && !_whitespace.hasMatch(text[wordEnd])) {
      wordEnd++;
    }
    if (!fits(current.start, wordEnd)) {
      pageIndex++;
      continue;
    }

    pages[pageIndex] = TextPageRange(current.start, wordEnd);
    if (text.substring(wordEnd, next.end).trim().isEmpty) {
      pages[pageIndex] = TextPageRange(current.start, next.end);
      pages.removeAt(pageIndex + 1);
    } else {
      pages[pageIndex + 1] = TextPageRange(wordEnd, next.end);
    }
  }
}

void _rememberPagination(_PaginationCacheKey key, List<TextPageRange> pages) {
  final previous = _paginationCache.remove(key);
  _cachedPageRangeCount -= previous?.length ?? 0;
  if (pages.length > _maxCachedPageRanges) return;
  while (_paginationCache.isNotEmpty &&
      (_paginationCache.length >= _maxCachedPaginations ||
          _cachedPageRangeCount + pages.length > _maxCachedPageRanges)) {
    final oldestKey = _paginationCache.keys.first;
    _cachedPageRangeCount -= _paginationCache.remove(oldestKey)!.length;
  }
  _paginationCache[key] = pages;
  _cachedPageRangeCount += pages.length;
}

bool _fits(
  String text,
  int start,
  int end,
  double maxWidth,
  double maxHeight,
  TextStyle style,
  TextDirection textDirection,
  TextScaler textScaler,
  Locale locale,
) {
  final painter = TextPainter(
    text: TextSpan(text: text.substring(start, end), style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    locale: locale,
  )..layout(maxWidth: maxWidth);
  final result = painter.height <= maxHeight;
  painter.dispose();
  return result;
}

bool _splitsSurrogate(String text, int end) =>
    end > 0 &&
    end < text.length &&
    text.codeUnitAt(end - 1) >= 0xD800 &&
    text.codeUnitAt(end - 1) <= 0xDBFF &&
    text.codeUnitAt(end) >= 0xDC00 &&
    text.codeUnitAt(end) <= 0xDFFF;

int _avoidSurrogateSplit(String text, int end) =>
    _splitsSurrogate(text, end) ? end - 1 : end;

int _advanceOverSurrogate(String text, int end) =>
    _splitsSurrogate(text, end) ? end + 1 : end;
