import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../domain/text_page_range.dart';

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
  TextAlign textAlign,
});

final Map<_PaginationCacheKey, List<TextPageRange>> _paginationCache = {};
const _maxCachedPaginations = 8;
const _maxCachedPageRanges = 50000;
var _cachedPageRangeCount = 0;
final RegExp _whitespace = RegExp(r'\s');

/// Bump whenever pagination inputs change, so persisted pages made with older
/// inputs are never reused. (3: text alignment included in the cache key.)
const _paginationCacheFormatVersion = 3;

/// How much text is laid out in one go. Larger chunks mean fewer layouts but
/// longer main-thread stalls between yields.
const _initialChunkLength = 8000;

/// Splits [source] into pages that fit [maxWidth] x [maxHeight].
///
/// Instead of binary-searching every page end with repeated full-page layouts,
/// this lays out a whole chunk of text once and cuts it at line boundaries
/// using the line metrics. Each page therefore costs one position lookup
/// rather than ~12 layouts.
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
  required TextAlign textAlign,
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
          textAlign: textAlign,
        );
  if (key != null) {
    final cachedPages = _paginationCache.remove(key);
    if (cachedPages != null) {
      _paginationCache[key] = cachedPages;
      return PaginatedText(source: text, pages: cachedPages);
    }
    final persistedPages = await loadCachedPages?.call(
      _persistentCacheKey(key),
      text.length,
    );
    if (cancellationToken?.isCancelled ?? false) return null;
    if (persistedPages != null) {
      _rememberPagination(key, persistedPages);
      return PaginatedText(source: text, pages: persistedPages);
    }
  }

  final List<TextPageRange> pages;
  if (text.isEmpty) {
    pages = const [TextPageRange(0, 0)];
  } else {
    final laidOut = await _layoutPages(
      text,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      style: style,
      textDirection: textDirection,
      textScaler: textScaler,
      locale: locale,
      textAlign: textAlign,
      token: cancellationToken,
      onProgress: onProgress,
    );
    if (laidOut == null) return null;
    pages = List<TextPageRange>.unmodifiable(
      laidOut.isEmpty ? const [TextPageRange(0, 0)] : laidOut,
    );
  }

  if (cancellationToken?.isCancelled ?? false) return null;
  if (key != null) {
    _rememberPagination(key, pages);
    await saveCachedPages?.call(_persistentCacheKey(key), pages);
  }
  return PaginatedText(source: text, pages: pages);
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
  key.textAlign.name,
]);

Future<List<TextPageRange>?> _layoutPages(
  String text, {
  required double maxWidth,
  required double maxHeight,
  required TextStyle style,
  required TextDirection textDirection,
  required TextScaler textScaler,
  required Locale locale,
  required TextAlign textAlign,
  required PaginationCancellationToken? token,
  required void Function(int pageCount)? onProgress,
}) async {
  final painter = TextPainter(
    textDirection: textDirection,
    textScaler: textScaler,
    locale: locale,
    textAlign: textAlign,
  );
  final pages = <TextPageRange>[];
  var chunkLength = _initialChunkLength;
  var start = 0;

  void addPage(int pageStart, int pageEnd) {
    if (text.substring(pageStart, pageEnd).trim().isNotEmpty) {
      pages.add(TextPageRange(pageStart, pageEnd));
    }
  }

  try {
    while (start < text.length) {
      if (token?.isCancelled ?? false) return null;

      final end = start + chunkLength >= text.length
          ? text.length
          : _chunkEnd(text, start, start + chunkLength);
      final isLast = end >= text.length;

      painter
        ..text = TextSpan(text: text.substring(start, end), style: style)
        ..layout(maxWidth: maxWidth);
      // Offsets (relative to `start`) at which a page begins; always begins
      // with 0.
      final starts = _pageStarts(painter, maxHeight);

      if (isLast) {
        for (var i = 0; i < starts.length; i++) {
          final pageEnd = i + 1 < starts.length
              ? start + starts[i + 1]
              : text.length;
          addPage(start + starts[i], pageEnd);
        }
        break;
      }

      if (starts.length < 2) {
        // Not even one full page in this chunk: look at more text.
        chunkLength *= 2;
        continue;
      }

      // The last page in a chunk may continue past the chunk, so it is laid
      // out again as the first page of the next chunk.
      for (var i = 0; i < starts.length - 1; i++) {
        addPage(start + starts[i], start + starts[i + 1]);
      }
      start += starts.last;

      onProgress?.call(pages.length);
      await Future<void>.delayed(Duration.zero);
    }
  } finally {
    painter.dispose();
  }
  return pages;
}

/// Offsets (into the laid-out text) where each page begins, from the painter's
/// line metrics. Blank lines at the top of a page are ignored, matching the
/// trimmed text the reader actually draws.
List<int> _pageStarts(TextPainter painter, double maxHeight) {
  final lines = painter.computeLineMetrics();
  final starts = <int>[0];
  var pageTop = 0.0;
  var hasContent = false;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    // Use unrounded ascent/descent: LineMetrics.height is rounded.
    final top = line.baseline - line.ascent;
    final bottom = line.baseline + line.descent;

    if (!hasContent && line.width <= 0) {
      pageTop = bottom;
      continue;
    }
    if (hasContent && bottom - pageTop > maxHeight + 0.01) {
      final position = painter.getPositionForOffset(
        Offset(line.left + line.width / 2, (top + bottom) / 2),
      );
      final lineStart = painter.getLineBoundary(position).start;
      if (lineStart > starts.last) starts.add(lineStart);
      pageTop = top;
      hasContent = false;
      i--; // Re-examine this line as the first line of the new page.
      continue;
    }
    if (!hasContent) {
      pageTop = top;
      hasContent = true;
    }
  }
  return starts;
}

int _chunkEnd(String text, int start, int candidate) {
  final boundary = text.lastIndexOf(_whitespace, candidate - 1);
  return boundary > start ? boundary : _advanceOverSurrogate(text, candidate);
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

bool _splitsSurrogate(String text, int end) =>
    end > 0 &&
    end < text.length &&
    text.codeUnitAt(end - 1) >= 0xD800 &&
    text.codeUnitAt(end - 1) <= 0xDBFF &&
    text.codeUnitAt(end) >= 0xDC00 &&
    text.codeUnitAt(end) <= 0xDFFF;

int _advanceOverSurrogate(String text, int end) =>
    _splitsSurrogate(text, end) ? end + 1 : end;
