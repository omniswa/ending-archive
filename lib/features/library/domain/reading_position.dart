final class ReadingPosition {
  const ReadingPosition({
    required this.page,
    required this.pageCount,
    this.offsetX,
    this.offsetY,
    this.zoom,
    this.charOffset,
  });

  final int page;
  final int pageCount;
  final double? offsetX;
  final double? offsetY;
  final double? zoom;
  final int? charOffset;

  double get percent =>
      pageCount <= 0 ? 0 : (page / pageCount).clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) =>
      other is ReadingPosition &&
      other.page == page &&
      other.pageCount == pageCount &&
      other.offsetX == offsetX &&
      other.offsetY == offsetY &&
      other.zoom == zoom &&
      other.charOffset == charOffset;

  @override
  int get hashCode =>
      Object.hash(page, pageCount, offsetX, offsetY, zoom, charOffset);
}
