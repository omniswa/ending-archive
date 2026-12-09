import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/archive_message.dart';
import '../../library/domain/library_book.dart';
import '../../library/domain/reading_position.dart';
import '../../library/presentation/library_controller.dart';
import '../../settings/domain/reader_settings.dart';
import '../../settings/presentation/settings_controller.dart';
import '../domain/text_paginator.dart';
import 'position_saver.dart';
import 'reader_style.dart';
import 'widgets/customization_sheet.dart';
import 'widgets/reader_chrome.dart';

/// Basic reader for `.txt` entries: swipe between viewport-fitted pages.
class TextReaderView extends ConsumerStatefulWidget {
  const TextReaderView({required this.item, required this.file, super.key});

  final LibraryBook item;
  final File file;

  @override
  ConsumerState<TextReaderView> createState() => _TextReaderViewState();
}

class _TextReaderViewState extends ConsumerState<TextReaderView>
    with WidgetsBindingObserver {
  late final PositionSaver _saver;
  late final Future<String> _source = _load();
  StreamIterator<String>? _sourceIterator;
  final ValueNotifier<ReadingPosition?> _position = ValueNotifier(null);
  Future<PaginatedText?>? _pagination;
  PaginationCancellationToken? _paginationCancellation;
  String? _paginationSource;
  String? _paginationCacheDocumentKey;
  ({
    double maxWidth,
    double maxHeight,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
    Locale locale,
  })?
  _paginationKey;
  PageController? _pager;
  ScrollController? _scrollController;
  double _scrollPageExtent = 0;
  double _scrollPageStride = 0;
  bool _chromeVisible = true;
  int? _lastPageCount;
  int? _pendingPage;
  int _pagesGenerated = 0;
  int _paginationGeneration = 0;
  bool _positionSyncScheduled = false;

  @override
  void initState() {
    super.initState();
    _saver = PositionSaver(
      library: ref.read(libraryProvider.notifier),
      bookId: widget.item.book.id,
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final sourceIterator = _sourceIterator;
    if (sourceIterator != null) unawaited(sourceIterator.cancel());
    _paginationCancellation?.cancel();
    _saver.flush();
    _pager?.dispose();
    _scrollController?.removeListener(_onScrollChanged);
    _scrollController?.dispose();
    _position.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saver.flush();
  }

  Future<String> _load() async {
    final iterator = StreamIterator(
      widget.file.openRead().transform(const Utf8Decoder(allowMalformed: true)),
    );
    _sourceIterator = iterator;
    final buffer = StringBuffer();
    while (await iterator.moveNext()) {
      if (!mounted) {
        await iterator.cancel();
        return '';
      }
      buffer.write(iterator.current);
    }
    if (!mounted) return '';
    final source = buffer.toString();
    final stat = await widget.file.stat();
    if (!mounted) return '';
    _paginationCacheDocumentKey = jsonEncode([
      widget.file.absolute.path,
      stat.size,
      stat.modified.microsecondsSinceEpoch,
      source.hashCode,
    ]);
    return source;
  }

  Future<PaginatedText?> _paginate(
    String source, {
    required double maxWidth,
    required double maxHeight,
    required TextStyle style,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required Locale locale,
  }) {
    final key = (
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      style: style,
      textDirection: textDirection,
      textScaler: textScaler,
      locale: locale,
    );
    if (identical(_paginationSource, source) && _paginationKey == key) {
      return _pagination!;
    }

    _paginationCancellation?.cancel();
    final cancellationToken = PaginationCancellationToken();
    _paginationCancellation = cancellationToken;
    _paginationSource = source;
    _paginationKey = key;
    _pagesGenerated = 0;
    final generation = ++_paginationGeneration;
    final progressTimer = Stopwatch()..start();
    return _pagination = Future<PaginatedText?>.microtask(
      () => paginateText(
        source,
        cacheKey: _paginationCacheDocumentKey,
        cancellationToken: cancellationToken,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        style: style,
        textDirection: textDirection,
        textScaler: textScaler,
        locale: locale,
        onProgress: (pageCount) {
          if (!mounted ||
              generation != _paginationGeneration ||
              progressTimer.elapsed < const Duration(milliseconds: 100)) {
            return;
          }
          progressTimer.reset();
          setState(() => _pagesGenerated = pageCount);
        },
      ),
    );
  }

  void _record(int page, int count) {
    final next = ReadingPosition(page: page, pageCount: count);
    _position.value = next;
    _saver.schedule(next);
  }

  void _onScrollChanged() {
    final controller = _scrollController;
    final count = _lastPageCount;
    if (controller == null ||
        !controller.hasClients ||
        count == null ||
        _scrollPageStride <= 0) {
      return;
    }
    final page =
        (controller.offset / _scrollPageStride)
            .floor()
            .clamp(0, count - 1)
            .toInt() +
        1;
    if (_position.value?.page != page) _record(page, count);
  }

  void _jumpToPage(int page) {
    final count = _lastPageCount ?? widget.item.position?.pageCount ?? page;
    final targetPage = page.clamp(1, count).toInt();
    if (ref.read(settingsProvider).scrollLayout == ScrollLayout.vertical) {
      final controller = _scrollController;
      if (controller?.hasClients == true && _scrollPageStride > 0) {
        _pendingPage = null;
        controller!.animateTo(
          (targetPage - 1) * _scrollPageStride,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
        );
      } else {
        _pendingPage = targetPage;
      }
      return;
    }
    final controller = _pager;
    if (controller == null) {
      _pendingPage = targetPage;
    } else {
      _pendingPage = null;
      controller.jumpToPage(targetPage - 1);
    }
  }

  void _applyPendingJump({
    required int pageCount,
    required ScrollLayout scrollLayout,
    required double pageStride,
  }) {
    if (_pendingPage == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final page = _pendingPage;
      if (page == null) return;
      final targetPage = page.clamp(1, pageCount).toInt();
      if (scrollLayout == ScrollLayout.vertical) {
        final controller = _scrollController;
        if (controller?.hasClients != true || pageStride <= 0) return;
        _pendingPage = null;
        controller!.animateTo(
          (targetPage - 1) * pageStride,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
        );
      } else {
        final controller = _pager;
        if (controller == null) return;
        _pendingPage = null;
        controller.jumpToPage(targetPage - 1);
      }
    });
  }

  void _syncPageCount(
    int count, {
    required ScrollLayout scrollLayout,
    required double pageStride,
  }) {
    if (_lastPageCount == count) return;
    _lastPageCount = count;
    if (_positionSyncScheduled) return;
    _positionSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _positionSyncScheduled = false;
      if (!mounted) return;
      final scrollController = _scrollController;
      final pager = _pager;
      final currentPage = switch (scrollLayout) {
        ScrollLayout.vertical when scrollController?.hasClients == true =>
          (scrollController!.offset / pageStride).floor() + 1,
        ScrollLayout.horizontal when pager?.hasClients == true =>
          (pager!.page?.round() ?? 0) + 1,
        _ => _position.value?.page ?? widget.item.position?.page ?? 1,
      };
      final page = currentPage.clamp(1, _lastPageCount!).toInt();
      if (page != currentPage) {
        if (scrollLayout == ScrollLayout.vertical &&
            scrollController?.hasClients == true) {
          scrollController!.jumpTo((page - 1) * pageStride);
        } else if (pager?.hasClients == true) {
          pager!.jumpToPage(page - 1);
        }
      }
      _record(page, _lastPageCount!);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider, (previous, next) {
      final layoutChanged = previous?.scrollLayout != next.scrollLayout;
      final spacingChanged = previous?.pageGap != next.pageGap;
      if (!layoutChanged &&
          (!spacingChanged || next.scrollLayout != ScrollLayout.vertical)) {
        return;
      }
      final page = _position.value?.page ?? widget.item.position?.page ?? 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (next.scrollLayout == ScrollLayout.vertical &&
            _scrollController?.hasClients == true &&
            _scrollPageStride > 0) {
          _scrollController!.jumpTo((page - 1) * _scrollPageStride);
        } else if (next.scrollLayout == ScrollLayout.horizontal &&
            _pager?.hasClients == true) {
          _pager!.jumpToPage(page - 1);
        }
      });
    });
    final settings = ref.watch(settingsProvider);
    final style = ReaderStyle.of(settings.readingMode);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: style.paper,
      body: Stack(
        children: [
          Positioned.fill(
            child: FutureBuilder<String>(
              future: _source,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const ArchiveMessage(
                    icon: Icons.broken_image_outlined,
                    title: 'This book will not open',
                    message: 'The file could not be read.',
                  );
                }
                final source = snapshot.data;
                if (source == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _chromeVisible = !_chromeVisible),
                  child: SafeArea(
                    maintainBottomViewPadding: true,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const horizontalPadding = 40.0;
                        const verticalPadding = 144.0;
                        final pageExtent = constraints.maxHeight
                            .clamp(1.0, double.infinity)
                            .toDouble();
                        final pageStride =
                            pageExtent +
                            (settings.scrollLayout == ScrollLayout.vertical
                                ? settings.pageGap
                                : 0);
                        if (_scrollPageExtent != 0 &&
                            _scrollPageExtent != pageExtent &&
                            _scrollController?.hasClients == true) {
                          final page =
                              _position.value?.page ??
                              widget.item.position?.page ??
                              1;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!mounted ||
                                _scrollController?.hasClients != true) {
                              return;
                            }
                            _scrollController!.jumpTo((page - 1) * pageStride);
                          });
                        }
                        final textStyle = DefaultTextStyle.of(context).style
                            .merge(
                              TextStyle(
                                fontFamily: AppTheme.serif,
                                fontSize: settings.fontSize,
                                height: 1.65,
                                color: style.foreground,
                              ),
                            );
                        final pagination = _paginate(
                          source,
                          maxWidth: (constraints.maxWidth - horizontalPadding)
                              .clamp(1.0, double.infinity)
                              .toDouble(),

                          maxHeight: (constraints.maxHeight - verticalPadding)
                              .clamp(1.0, double.infinity)
                              .toDouble(),
                          style: textStyle,
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                          locale: Localizations.localeOf(context),
                        );
                        return FutureBuilder<PaginatedText?>(
                          future: pagination,
                          builder: (context, pageSnapshot) {
                            if (pageSnapshot.connectionState !=
                                ConnectionState.done) {
                              return Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(),
                                    const SizedBox(height: 12),
                                    Text(
                                      _pagesGenerated == 0
                                          ? 'Preparing text…'
                                          : 'Preparing pages… $_pagesGenerated',
                                    ),
                                  ],
                                ),
                              );
                            }
                            if (pageSnapshot.hasError) {
                              return const ArchiveMessage(
                                icon: Icons.broken_image_outlined,
                                title: 'This book will not open',
                                message: 'The file could not be paginated.',
                              );
                            }
                            final result = pageSnapshot.data;
                            if (result == null) {
                              return const ArchiveMessage(
                                icon: Icons.hourglass_empty,
                                title: 'Page preparation stopped',
                                message: 'Reopen the book to continue reading.',
                              );
                            }
                            final pages = result.pages;
                            final initialPage =
                                (_position.value?.page ??
                                        widget.item.position?.page ??
                                        1)
                                    .clamp(1, pages.length)
                                    .toInt();
                            Widget buildPage(BuildContext context, int index) {
                              final range = pages[index];
                              final pageText = result.source
                                  .substring(range.start, range.end)
                                  .trim();
                              return Container(
                                decoration: BoxDecoration(
                                  color: style.paper,
                                  boxShadow: [
                                    BoxShadow(
                                      color: style.accent.withValues(
                                        alpha: 0.2,
                                      ),
                                      blurRadius: 10,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    72,
                                    20,
                                    72,
                                  ),
                                  child: Center(
                                    child: Text(pageText, style: textStyle),
                                  ),
                                ),
                              );
                            }

                            final Widget reader;
                            if (settings.scrollLayout ==
                                ScrollLayout.vertical) {
                              _scrollPageExtent = pageExtent;
                              _scrollPageStride = pageStride;
                              final controller = _scrollController ??=
                                  ScrollController(
                                    initialScrollOffset:
                                        (initialPage - 1) * pageStride,
                                  )..addListener(_onScrollChanged);
                              final hasPageGap = settings.pageGap > 0;
                              reader = ListView.builder(
                                controller: controller,
                                itemCount:
                                    pages.length +
                                    (hasPageGap ? pages.length - 1 : 0),
                                itemBuilder: (context, index) {
                                  if (hasPageGap && index.isOdd) {
                                    return SizedBox(height: settings.pageGap);
                                  }
                                  final pageIndex = hasPageGap
                                      ? index ~/ 2
                                      : index;
                                  return SizedBox(
                                    height: pageExtent,
                                    child: buildPage(context, pageIndex),
                                  );
                                },
                              );
                            } else {
                              final controller = _pager ??= PageController(
                                initialPage: initialPage - 1,
                              );
                              reader = PageView.builder(
                                controller: controller,
                                itemCount: pages.length,
                                onPageChanged: (index) =>
                                    _record(index + 1, pages.length),
                                itemBuilder: buildPage,
                              );
                            }
                            _syncPageCount(
                              pages.length,
                              scrollLayout: settings.scrollLayout,
                              pageStride: pageStride,
                            );
                            _applyPendingJump(
                              pageCount: pages.length,
                              scrollLayout: settings.scrollLayout,
                              pageStride: pageStride,
                            );

                            return reader;
                          },
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned.fill(
            child: ReaderChrome(
              visible: _chromeVisible,
              title: widget.item.book.title,
              position: _position,
              onJump: _jumpToPage,
              onSettings: () => showCustomizationSheet(context, isPdf: false),
            ),
          ),
        ],
      ),
    );
  }
}
