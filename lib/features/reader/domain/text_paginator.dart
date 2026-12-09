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

/// Splits text into pages whose rendered height fits the available viewport.
Future<PaginatedText?> paginateText(
  String source, {
  String? cacheKey,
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
  if (text.contains('﻿')) text = text.replaceAll('﻿', '');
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
  }
  if (text.isEmpty) {
    const pages = [TextPageRange(0, 0)];
    if (key != null) _rememberPagination(key, pages);
    return PaginatedText(source: text, pages: pages);
  }

  final pages = <TextPageRange>[];
  final batchTimer = Stopwatch()..start();
  var start = 0;
  while (start < text.length) {
    if (cancellationToken?.isCancelled ?? false) return null;
    var end = start;
    var step = 1;
    while (end < text.length) {
      if (cancellationToken?.isCancelled ?? false) return null;
      final candidateEnd = _avoidSurrogateSplit(
        text,
        (start + step).clamp(0, text.length).toInt(),
      );
      if (candidateEnd <= end) {
        step *= 2;
        continue;
      }
      if (!_fits(
        text,
        start,
        candidateEnd,
        maxWidth,
        maxHeight,
        style,
        textDirection,
        textScaler,
        locale,
      )) {
        var low = end + 1;
        var high = candidateEnd - 1;
        while (low <= high) {
          if (cancellationToken?.isCancelled ?? false) return null;
          final middle = (low + high) ~/ 2;
          final measuredEnd = _avoidSurrogateSplit(text, middle);
          if (measuredEnd > end &&
              _fits(
                text,
                start,
                measuredEnd,
                maxWidth,
                maxHeight,
                style,
                textDirection,
                textScaler,
                locale,
              )) {
            end = measuredEnd;
            low = middle + 1;
          } else {
            high = middle - 1;
          }
        }
        break;
      }

      end = candidateEnd;
      if (end == text.length) break;
      step *= 2;
    }

    if (end < text.length) {
      final boundary = text.lastIndexOf(RegExp(r'\s'), end - 1);
      if (boundary > start) end = boundary;
    }
    if (end <= start) end = _avoidSurrogateSplit(text, start + 1);

    if (text.substring(start, end).trim().isNotEmpty) {
      pages.add(TextPageRange(start, end));
    }
    start = end;

    if (batchTimer.elapsed >= const Duration(milliseconds: 8)) {
      onProgress?.call(pages.length);
      await Future<void>.delayed(Duration.zero);
      batchTimer.reset();
    }
  }
  final pageRanges = List<TextPageRange>.unmodifiable(
    pages.isEmpty ? const [TextPageRange(0, 0)] : pages,
  );
  if (cancellationToken?.isCancelled ?? false) return null;
  if (key != null) _rememberPagination(key, pageRanges);
  return PaginatedText(source: text, pages: pageRanges);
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
  return painter.height <= maxHeight;
}

int _avoidSurrogateSplit(String text, int end) {
  if (end < text.length &&
      end > 0 &&
      text.codeUnitAt(end - 1) >= 0xD800 &&
      text.codeUnitAt(end - 1) <= 0xDBFF &&
      text.codeUnitAt(end) >= 0xDC00 &&
      text.codeUnitAt(end) <= 0xDFFF) {
    return end - 1;
  }
  return end;
}
