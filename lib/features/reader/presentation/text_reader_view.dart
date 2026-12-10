import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/archive_message.dart';
import '../../library/domain/library_book.dart';
import '../../library/presentation/library_controller.dart';
import '../../settings/domain/reader_settings.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/text_pagination_cache.dart';
import '../data/text_paginator.dart';
import 'reader_style.dart';
import 'text_page_layout.dart';
import 'text_reader_controller.dart';
import 'widgets/customization_sheet.dart';
import 'widgets/reader_chrome.dart';

class TextReaderView extends ConsumerStatefulWidget {
  const TextReaderView({required this.item, required this.file, super.key});

  final LibraryBook item;
  final File file;

  @override
  ConsumerState<TextReaderView> createState() => _TextReaderViewState();
}

class _TextReaderViewState extends ConsumerState<TextReaderView> {
  // A press counts as a tap if it is short and barely moves.
  static const double _tapSlop = 18;
  static const Duration _tapTimeout = Duration(milliseconds: 300);

  late final TextReaderController _reader;
  bool _chromeVisible = true;
  bool _hasSelection = false;

  int? _tapPointer;
  Offset _tapOrigin = Offset.zero;
  Duration _tapStartedAt = Duration.zero;

  @override
  void initState() {
    super.initState();
    _reader = TextReaderController(
      item: widget.item,
      file: widget.file,
      paginationCache: TextPaginationCache(ref.read(databaseProvider)),
      savePosition: ref.read(libraryProvider.notifier).savePosition,
    );
  }

  @override
  void dispose() {
    _reader.dispose();
    super.dispose();
  }

  // ---- Tap to toggle the chrome --------------------------------------------
  //
  // Raw pointer events are used instead of a GestureDetector so the tap does
  // not compete with text selection in the gesture arena.

  void _onPointerDown(PointerDownEvent event) {
    if (_tapPointer != null) {
      _tapPointer = null; // A second finger: not a tap.
      return;
    }
    _tapPointer = event.pointer;
    _tapOrigin = event.position;
    _tapStartedAt = event.timeStamp;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer == _tapPointer &&
        (event.position - _tapOrigin).distance > _tapSlop) {
      _tapPointer = null;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _tapPointer) return;
    _tapPointer = null;
    final isTap =
        (event.position - _tapOrigin).distance <= _tapSlop &&
        event.timeStamp - _tapStartedAt < _tapTimeout;
    // While text is selected, a tap just clears the selection.
    if (isTap && !_hasSelection) {
      setState(() => _chromeVisible = !_chromeVisible);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _tapPointer) _tapPointer = null;
  }

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider, _reader.onSettingsChanged);
    final settings = ref.watch(settingsProvider);
    final style = ReaderStyle.of(settings.readingMode);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: style.paper,
      body: Stack(
        children: [
          Positioned.fill(
            child: FutureBuilder<String>(
              future: _reader.source,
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
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerUp,
                  onPointerCancel: _onPointerCancel,
                  child: SafeArea(
                    maintainBottomViewPadding: true,
                    child: LayoutBuilder(
                      builder: (context, constraints) => _buildPages(
                        context,
                        constraints,
                        source,
                        settings,
                        style,
                      ),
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
              position: _reader.position,
              onJump: (page) => _reader.jumpToPage(
                page,
                ref.read(settingsProvider).scrollLayout,
              ),
              onSettings: () => showCustomizationSheet(context, isPdf: false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPages(
    BuildContext context,
    BoxConstraints constraints,
    String source,
    ReaderSettings settings,
    ReaderStyle style,
  ) {
    final vertical = settings.scrollLayout == ScrollLayout.vertical;
    final pageExtent = constraints.maxHeight
        .clamp(1.0, double.infinity)
        .toDouble();
    final pageStride = pageExtent + (vertical ? settings.pageGap : 0);
    final textStyle = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontFamily: AppTheme.serif,
        fontSize: settings.fontSize,
        height: 1.65,
        color: style.foreground,
      ),
    );
    final paginationStyle = textStyle.copyWith(color: const Color(0xFF000000));

    final pagination = _reader.paginate(
      source,
      PaginationSpec(
        maxWidth: TextPageLayout.contentWidth(constraints.maxWidth),
        maxHeight: TextPageLayout.contentHeight(constraints.maxHeight),
        style: paginationStyle,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.localeOf(context),
        textAlign: settings.textAlignment == TextAlignment.justified
            ? TextAlign.justify
            : TextAlign.left,
      ),
    );

    return FutureBuilder<PaginatedText?>(
      future: pagination,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _PreparingIndicator(progress: _reader.pagesGenerated);
        }
        if (snapshot.hasError) {
          return const ArchiveMessage(
            icon: Icons.broken_image_outlined,
            title: 'This book will not open',
            message: 'The file could not be paginated.',
          );
        }
        final result = snapshot.data;
        if (result == null) {
          return const ArchiveMessage(
            icon: Icons.hourglass_empty,
            title: 'Page preparation stopped',
            message: 'Reopen the book to continue reading.',
          );
        }

        final pages = result.pages;
        _reader.attachPages(pages);
        final initialPage = _reader.pageForAnchor(pages);

        Widget buildPage(BuildContext context, int index) {
          final range = pages[index];
          final pageText = result.source
              .substring(range.start, range.end)
              .trim();
          return DecoratedBox(
            decoration: BoxDecoration(
              color: style.paper,
              boxShadow: [
                BoxShadow(
                  color: style.accent.withValues(alpha: 0.2),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Padding(
              padding: TextPageLayout.padding,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: Text(
                  pageText,
                  style: textStyle,
                  textAlign: settings.textAlignment == TextAlignment.justified
                      ? TextAlign.justify
                      : TextAlign.left,
                ),
              ),
            ),
          );
        }

        final Widget reader;
        if (vertical) {
          final controller = _reader.scrollController(
            initialPage: initialPage,
            pageStride: pageStride,
          );
          final hasPageGap = settings.pageGap > 0;
          reader = ListView.builder(
            controller: controller,
            itemCount: pages.length + (hasPageGap ? pages.length - 1 : 0),
            itemExtentBuilder: (index, _) =>
                hasPageGap && index.isOdd ? settings.pageGap : pageExtent,
            itemBuilder: (context, index) {
              if (hasPageGap && index.isOdd) {
                return SizedBox(height: settings.pageGap);
              }
              return SizedBox(
                height: pageExtent,
                child: buildPage(context, hasPageGap ? index ~/ 2 : index),
              );
            },
          );
        } else {
          reader = PageView.builder(
            controller: _reader.pageController(initialPage: initialPage),
            itemCount: pages.length,
            onPageChanged: _reader.onPagerPageChanged,
            itemBuilder: buildPage,
          );
        }
        _reader.applyPendingJump(
          pageCount: pages.length,
          scrollLayout: settings.scrollLayout,
          pageStride: pageStride,
        );

        return SelectionArea(
          onSelectionChanged: (content) =>
              _hasSelection = content != null && content.plainText.isNotEmpty,
          child: reader,
        );
      },
    );
  }
}

class _PreparingIndicator extends StatelessWidget {
  const _PreparingIndicator({required this.progress});

  final ValueListenable<int> progress;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (context, count, _) => Text(
              count == 0 ? 'Preparing text…' : 'Preparing pages… $count',
            ),
          ),
        ],
      ),
    );
  }
}
