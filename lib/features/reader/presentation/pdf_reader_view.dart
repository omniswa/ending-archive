import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/widgets/archive_message.dart';
import '../../library/domain/library_book.dart';
import '../../library/domain/reading_position.dart';
import '../../library/presentation/library_controller.dart';
import '../../settings/domain/reader_settings.dart';
import '../../settings/presentation/settings_controller.dart';
import 'position_saver.dart';
import 'reader_style.dart';
import 'widgets/customization_sheet.dart';
import 'widgets/outline_sheet.dart';
import 'widgets/reader_chrome.dart';

class PdfReaderView extends ConsumerStatefulWidget {
  const PdfReaderView({required this.item, required this.file, super.key});

  final LibraryBook item;
  final File file;

  @override
  ConsumerState<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends ConsumerState<PdfReaderView>
    with WidgetsBindingObserver {
  static const Duration _relayoutDelay = Duration(milliseconds: 350);
  static const double _doubleTapScale = 2.5;

  final PdfViewerController _controller = PdfViewerController();
  late final ValueNotifier<ReadingPosition?> _position = ValueNotifier(
    widget.item.position,
  );
  late final PositionSaver _saver;
  late final LibraryController _library;

  List<PdfOutlineNode> _outline = const [];
  bool _chromeVisible = true;
  bool _tracking = false;
  bool _captureQueued = false;
  Timer? _relayoutTimer;
  Timer? _fitTimer;

  @override
  void initState() {
    super.initState();
    _library = ref.read(libraryProvider.notifier)..readerOpened();
    _saver = PositionSaver(
      save: _library.savePosition,
      bookId: widget.item.book.id,
    );
    _controller.addListener(_queueCapture);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _relayoutTimer?.cancel();
    _fitTimer?.cancel();
    _controller.removeListener(_queueCapture);
    _saver.flush();
    _library.readerClosed();
    _position.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saver.flush();
  }

  // ---- Position tracking ----------------------------------------------------

  void _queueCapture() {
    if (_captureQueued) return;
    _captureQueued = true;
    scheduleMicrotask(() {
      _captureQueued = false;
      if (mounted) _capture();
    });
  }

  void _capture() {
    if (!_tracking || !_controller.isReady) return;
    final page = _controller.pageNumber;
    if (page == null) return;
    final rect = _controller.layout.pageLayouts[page - 1];
    if (rect.isEmpty) return;
    final center = _controller.centerPosition;
    final next = ReadingPosition(
      page: page,
      pageCount: _controller.pageCount,
      offsetX: (center.dx - rect.left) / rect.width,
      offsetY: (center.dy - rect.top) / rect.height,
      zoom: _controller.currentZoom / _fitZoom(page),
    );
    if (next == _position.value) return;
    _position.value = next;
    _saver.schedule(next);
  }

  double _fitZoom(int page) {
    final rect = _controller.layout.pageLayouts[page - 1];
    final view = _controller.viewSize;
    return view.width / rect.width;
  }

  Future<void> _onViewerReady(
    PdfDocument document,
    PdfViewerController controller,
  ) async {
    await Future<void>.delayed(_relayoutDelay);
    if (!mounted || !controller.isReady) return;
    await _restore(widget.item.position);
    if (!mounted) return;
    _tracking = true;
    _position.value = null;
    _capture();
    _onPageChanged(controller.pageNumber);

    try {
      final outline = await document.loadOutline();
      if (mounted) setState(() => _outline = outline);
    } on Exception catch (error) {
      developer.log('No readable outline', error: error);
    }
  }

  Future<void> _restore(ReadingPosition? saved) async {
    if (saved == null) return;
    final page = saved.page.clamp(1, _controller.pageCount);
    final dx = saved.offsetX;
    final dy = saved.offsetY;
    final zoom = saved.zoom;
    if (dx == null || dy == null || zoom == null) {
      await _controller.goToPage(pageNumber: page, duration: Duration.zero);
      return;
    }
    final rect = _controller.layout.pageLayouts[page - 1];
    final target = Offset(
      rect.left + dx * rect.width,
      rect.top + dy * rect.height,
    );
    await _controller.goTo(
      _controller.calcMatrixFor(target, zoom: zoom * _fitZoom(page)),
      duration: Duration.zero,
    );
  }

  // ---- Settings changes -----------------------------------------------------

  void _onSettingsChanged(ReaderSettings? previous, ReaderSettings next) {
    if (previous == null ||
        previous.scrollLayout == next.scrollLayout &&
            (next.scrollLayout != ScrollLayout.vertical ||
                previous.pageGap == next.pageGap)) {
      return;
    }
    final anchor = _position.value?.page;
    if (anchor == null) return;
    _tracking = false;
    _relayoutTimer?.cancel();
    _relayoutTimer = Timer(_relayoutDelay, () async {
      if (!mounted || !_controller.isReady) return;
      await _goToPage(anchor, animate: false);
      if (!mounted) return;
      _tracking = true;
      _capture();
      _onPageChanged(_controller.pageNumber);
    });
  }

  void _onPageChanged(int? page) {
    final settings = ref.read(settingsProvider);
    _fitTimer?.cancel();
    if (page == null ||
        !_tracking ||
        settings.scrollLayout != ScrollLayout.horizontal) {
      return;
    }
    _fitTimer = Timer(_relayoutDelay, () {
      if (!mounted || !_controller.isReady) return;
      final matrix = _controller.calcMatrixFitWidthForPage(pageNumber: page);
      if (matrix != null) unawaited(_controller.goTo(matrix));
    });
  }

  // ---- Interaction ----------------------------------------------------------

  Future<void> _goToPage(int page, {bool animate = true}) async {
    if (!_controller.isReady) return;
    await _controller.goToPage(
      pageNumber: page.clamp(1, _controller.pageCount),
      duration: animate ? const Duration(milliseconds: 220) : Duration.zero,
    );
  }

  bool _onTap(
    BuildContext context,
    PdfViewerController controller,
    PdfViewerGeneralTapHandlerDetails details,
  ) {
    switch (details.type) {
      case PdfViewerGeneralTapType.tap:
        if (controller.textSelectionDelegate.hasSelectedText) {
          unawaited(controller.textSelectionDelegate.clearTextSelection());
          return true;
        }
        setState(() => _chromeVisible = !_chromeVisible);
        return true;
      case PdfViewerGeneralTapType.doubleTap:
        final page = controller.pageNumber;
        if (page == null) return false;
        final fit = _fitZoom(page);
        if (controller.currentZoom > fit * 1.15) {
          controller.setZoom(controller.centerPosition, fit);
        } else {
          controller.zoomOnLocalPosition(
            localPosition: details.localPosition,
            newZoom: fit * _doubleTapScale,
          );
        }
        return true;
      case PdfViewerGeneralTapType.longPress:
      case PdfViewerGeneralTapType.secondaryTap:
        return false;
    }
  }

  Future<void> _showContents() async {
    final dest = await showOutlineSheet(context, _outline);
    if (dest != null && mounted) await _controller.goToDest(dest);
  }

  // ---- UI -------------------------------------------------------------------

  PdfViewerParams _params(ReaderSettings settings, ReaderStyle style) {
    final horizontal = settings.scrollLayout == ScrollLayout.horizontal;
    return PdfViewerParams(
      backgroundColor: style.background,
      pageImageColorFilter: style.pageFilter,
      pageDropShadow: const BoxShadow(color: Color(0x33000000), blurRadius: 6),
      layoutStrategy: SequentialPagesLayout(
        scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
        spacing: horizontal ? 0 : settings.pageGap,
        margin: 0,
        fitMode: horizontal ? PdfFitMode.fit : PdfFitMode.fill,
      ),
      paging: horizontal ? const PdfPaging() : null,
      onViewerReady: _onViewerReady,
      onPageChanged: _onPageChanged,
      onGeneralTap: _onTap,
      loadingBannerBuilder: (context, downloaded, total) =>
          const Center(child: CircularProgressIndicator()),
      errorBannerBuilder: (context, error, stackTrace, documentRef) =>
          const ArchiveMessage(
            icon: Icons.broken_image_outlined,
            title: 'This book will not open',
            message: 'The file may be damaged. Remove the download (long-press the book) and try again.',
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider, _onSettingsChanged);
    final settings = ref.watch(settingsProvider);
    final style = ReaderStyle.of(settings.readingMode);

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              child: PdfViewer.file(
                widget.file.path,
                controller: _controller,
                initialPageNumber: widget.item.position?.page ?? 1,
                params: _params(settings, style),
              ),
            ),
          ),
          Positioned.fill(
            child: ReaderChrome(
              visible: _chromeVisible,
              title: widget.item.book.title,
              position: _position,
              onJump: _goToPage,
              onContents: _outline.isEmpty ? null : _showContents,
              onSettings: () => showCustomizationSheet(context, isPdf: true),
            ),
          ),
        ],
      ),
    );
  }
}
