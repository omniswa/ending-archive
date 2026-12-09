/// Where the reader stopped. [page] is 1-indexed.
final class ReadingPosition {
  const ReadingPosition({
    required this.page,
    required this.pageCount,
    this.offsetX,
    this.offsetY,
    this.zoom,
  });

  final int page;
  final int pageCount;

  /// View centre relative to the page rectangle (0 = left/top, 1 = right/bottom).
  final double? offsetX;
  final double? offsetY;

  /// Zoom relative to the fitted size, so it survives screen size changes.
  final double? zoom;

  double get percent =>
      pageCount <= 0 ? 0 : (page / pageCount).clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) =>
      other is ReadingPosition &&
      other.page == page &&
      other.pageCount == pageCount &&
      other.offsetX == offsetX &&
      other.offsetY == offsetY &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(page, pageCount, offsetX, offsetY, zoom);
}
