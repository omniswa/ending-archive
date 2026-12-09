import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/domain/book.dart';
import '../../library/domain/library_book.dart';
import '../../settings/presentation/settings_controller.dart';
import 'pdf_reader_view.dart';
import 'reader_style.dart';
import 'text_reader_view.dart';

/// Picks the engine for the file and applies the reading-mode theme.
class ReaderScreen extends ConsumerWidget {
  const ReaderScreen({required this.item, required this.file, super.key});

  final LibraryBook item;
  final File file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.readingMode));
    final style = ReaderStyle.of(mode);
    return Theme(
      data: style.toTheme(),
      child: item.localFormat == BookFormat.text
          ? TextReaderView(item: item, file: file)
          : PdfReaderView(item: item, file: file),
    );
  }
}
