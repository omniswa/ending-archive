import 'dart:async';

import '../../library/domain/reading_position.dart';
import '../../library/presentation/library_controller.dart';

class PositionSaver {
  PositionSaver({required this.library, required this.bookId});

  final LibraryController library;
  final int bookId;

  ReadingPosition? _pending;
  Timer? _timer;

  void schedule(ReadingPosition position) {
    _pending = position;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), flush);
  }

  void flush() {
    _timer?.cancel();
    final position = _pending;
    if (position == null) return;
    _pending = null;
    scheduleMicrotask(() => library.savePosition(bookId, position));
  }
}
