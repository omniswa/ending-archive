import 'dart:async';
import 'dart:developer' as developer;

import '../../library/domain/reading_position.dart';

typedef SavePosition = Future<void> Function(int id, ReadingPosition position);

class PositionSaver {
  PositionSaver({required this._save, required this.bookId});

  final SavePosition _save;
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
    _timer = null;
    final position = _pending;
    if (position == null) return;
    _pending = null;
    scheduleMicrotask(() async {
      try {
        await _save(bookId, position);
      } on Object catch (error, stack) {
        developer.log(
          'Could not save reading position',
          error: error,
          stackTrace: stack,
        );
      }
    });
  }
}
