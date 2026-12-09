import 'dart:async';

import '../../library/domain/reading_position.dart';
import '../../library/presentation/library_controller.dart';

/// Debounces position writes and flushes the last one on demand.
class PositionSaver {
  PositionSaver({required this.library, required this.bookId});

  /// Held directly because `ref` is unusable while a widget is disposing.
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
    // Deferred: providers cannot change while the widget tree is locked.
    scheduleMicrotask(() => library.savePosition(bookId, position));
  }
}
