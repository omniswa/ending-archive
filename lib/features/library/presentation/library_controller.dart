import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/error/failures.dart';
import '../../catalog/domain/book.dart';
import '../data/library_repository_impl.dart';
import '../domain/library_book.dart';
import '../domain/library_repository.dart';
import '../domain/reading_position.dart';

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepositoryImpl(
    database: ref.watch(databaseProvider),
    dio: ref.watch(dioProvider),
    documents: ref.watch(documentsDirectoryProvider),
  ),
);

final libraryProvider =
    AsyncNotifierProvider<LibraryController, Map<int, LibraryBook>>(
  LibraryController.new,
);

/// Local state for every known book, mirrored from SQLite.
class LibraryController extends AsyncNotifier<Map<int, LibraryBook>> {
  LibraryRepository get _repository => ref.read(libraryRepositoryProvider);

  @override
  Future<Map<int, LibraryBook>> build() => _repository.loadAll();

  Future<void> reload() async {
    state = AsyncData(await _repository.loadAll());
  }

  Future<void> syncMetadata(List<Book> books) async {
    await _repository.syncMetadata(books);
    await reload();
  }

  Future<void> savePosition(int id, ReadingPosition position) async {
    await _repository.savePosition(id, position, DateTime.now());
    await reload();
  }

  Future<void> deleteDownload(int id) async {
    await _repository.deleteDownload(id);
    await reload();
  }

  Future<void> deleteAllDownloads() async {
    await _repository.deleteAllDownloads();
    await reload();
  }

  Future<void> resetProgress({int? id}) async {
    await _repository.resetProgress(id: id);
    await reload();
  }
}

sealed class DownloadState {
  const DownloadState();
}

final class DownloadRunning extends DownloadState {
  const DownloadRunning(this.fraction);

  /// Null while the server has not reported a total size.
  final double? fraction;
}

final class DownloadError extends DownloadState {
  const DownloadError(this.message);

  final String message;
}

final downloadsProvider =
    NotifierProvider<DownloadsController, Map<int, DownloadState>>(
  DownloadsController.new,
);

class DownloadsController extends Notifier<Map<int, DownloadState>> {
  final Map<int, Completer<void>> _cancellers = {};
  final Map<int, Future<bool>> _running = {};

  @override
  Map<int, DownloadState> build() => const {};

  /// Resolves to true on success. Concurrent calls share one transfer.
  Future<bool> start(Book book) {
    return _running[book.id] ??= _run(book).whenComplete(() {
      // Block body on purpose: returning the removed future would make this
      // future wait on itself.
      _running.remove(book.id);
    });
  }

  void cancel(int id) {
    final canceller = _cancellers[id];
    if (canceller != null && !canceller.isCompleted) canceller.complete();
  }

  Future<bool> _run(Book book) async {
    final canceller = Completer<void>();
    _cancellers[book.id] = canceller;
    _set(book.id, const DownloadRunning(null));
    var lastPercent = -1;
    try {
      await ref.read(libraryRepositoryProvider).download(
        book,
        cancelSignal: canceller.future,
        onProgress: (received, total) {
          if (total <= 0) return;
          final percent = received * 100 ~/ total;
          // Rebuild at most once per percentage point.
          if (percent == lastPercent) return;
          lastPercent = percent;
          _set(book.id, DownloadRunning((received / total).clamp(0.0, 1.0)));
        },
      );
      await ref.read(libraryProvider.notifier).reload();
      _set(book.id, null);
      return true;
    } on DownloadCancelled {
      _set(book.id, null);
      return false;
    } on Failure catch (failure) {
      _set(book.id, DownloadError(failure.message));
      return false;
    } on Exception {
      _set(book.id, const DownloadError('The download failed.'));
      return false;
    } finally {
      _cancellers.remove(book.id);
    }
  }

  void _set(int id, DownloadState? value) {
    final next = Map<int, DownloadState>.of(state);
    if (value == null) {
      next.remove(id);
    } else {
      next[id] = value;
    }
    state = Map.unmodifiable(next);
  }
}
