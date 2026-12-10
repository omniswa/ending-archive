/// A page of a text book, as a half-open range into the normalised source.
class TextPageRange {
  const TextPageRange(this.start, this.end);

  final int start;
  final int end;
}

/// Index of the page containing [offset] (binary search over page starts).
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
