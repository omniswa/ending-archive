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

class LibraryController extends AsyncNotifier<Map<int, LibraryBook>> {
  LibraryRepository get _repository => ref.read(libraryRepositoryProvider);

  @override
  Future<Map<int, LibraryBook>> build() async {
    await _repository.reconcileDownloads();
    return _repository.loadAll();
  }

  int _readers = 0;
  final Map<int, ({ReadingPosition position, DateTime at})> _unpublished = {};

  void readerOpened() => _readers++;

  void readerClosed() {
    if (_readers > 0) _readers--;
    if (_readers == 0) scheduleMicrotask(_publishProgress);
  }

  Future<void> reload() async {
    state = AsyncData(await _repository.loadAll());
    _unpublished.clear();
  }

  Future<void> savePosition(int id, ReadingPosition position) async {
    final at = DateTime.now();
    await _repository.savePosition(id, position, at);
    _unpublished[id] = (position: position, at: at);
    if (_readers == 0) _publishProgress();
  }

  void _publishProgress() {
    if (_unpublished.isEmpty) return;
    final current = state.value;
    if (current == null) return;
    final next = {...current};
    _unpublished.forEach((id, saved) {
      final item = next[id];
      if (item != null) {
        next[id] = item.copyWith(
          position: saved.position,
          lastReadAt: saved.at,
        );
      }
    });
    _unpublished.clear();
    state = AsyncData(next);
  }

  Future<void> syncMetadata(List<Book> books) async {
    await _repository.syncMetadata(books);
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
  final Map<int, StreamSubscription<DownloadProgress>> _subscriptions = {};
  final Map<int, Completer<bool>> _finishers = {};
  final Map<int, Future<bool>> _running = {};

  @override
  Map<int, DownloadState> build() => const {};

  Future<bool> start(Book book) {
    return _running[book.id] ??= _run(book).whenComplete(() {
      _running.remove(book.id);
    });
  }

  void cancel(int id) {
    final subscription = _subscriptions.remove(id);
    _set(id, null);
    final finisher = _finishers.remove(id);
    if (finisher != null && !finisher.isCompleted) finisher.complete(false);
    if (subscription != null) unawaited(subscription.cancel());
  }

  Future<bool> _run(Book book) async {
    final finished = Completer<bool>();
    _finishers[book.id] = finished;
    _set(book.id, const DownloadRunning(null));

    var lastPercent = -1;
    _subscriptions[book.id] = ref
        .read(libraryRepositoryProvider)
        .download(book)
        .listen(
          (progress) {
            final fraction = progress.fraction;
            if (fraction == null) return;
            final percent = (fraction * 100).floor();
            if (percent == lastPercent) return;
            lastPercent = percent;
            _set(book.id, DownloadRunning(fraction));
          },
          onError: (Object error) {
            _set(book.id, switch (error) {
              DownloadCancelled() => null,
              Failure(:final message) => DownloadError(message),
              _ => const DownloadError('The download failed.'),
            });
            if (!finished.isCompleted) finished.complete(false);
          },
          onDone: () {
            if (!finished.isCompleted) finished.complete(true);
          },
          cancelOnError: true,
        );

    final ok = await finished.future;
    _subscriptions.remove(book.id);
    _finishers.remove(book.id);
    if (ok) {
      await ref.read(libraryProvider.notifier).reload();
      _set(book.id, null);
    }
    return ok;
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
