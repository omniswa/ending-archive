import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

/// Table of contents from the PDF's embedded bookmarks.
Future<PdfDest?> showOutlineSheet(
  BuildContext context,
  List<PdfOutlineNode> outline,
) {
  final entries = <(PdfOutlineNode, int)>[];
  void flatten(List<PdfOutlineNode> nodes, int depth) {
    for (final node in nodes) {
      entries.add((node, depth));
      flatten(node.children, depth + 1);
    }
  }

  flatten(outline, 0);
  final theme = Theme.of(context);

  return showModalBottomSheet<PdfDest>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: theme.colorScheme.surface,
    builder: (sheet) => Theme(
      data: theme,
      child: ListView.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final (node, depth) = entries[index];
          final dest = node.dest;
          return ListTile(
            contentPadding: EdgeInsets.only(
              left: 24 + 16.0 * depth.clamp(0, 5),
              right: 24,
            ),
            title: Text(node.title),
            trailing: dest == null ? null : Text('${dest.pageNumber}'),
            enabled: dest != null,
            onTap: () => Navigator.pop(sheet, dest),
          );
        },
      ),
    ),
  );
}
