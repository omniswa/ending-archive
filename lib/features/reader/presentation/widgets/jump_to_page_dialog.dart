import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<int?> showJumpToPageDialog(
  BuildContext context, {
  required int current,
  required int pageCount,
}) {
  final theme = Theme.of(context);
  return showDialog<int>(
    context: context,
    builder: (_) => Theme(
      data: theme,
      child: _JumpDialog(current: current, pageCount: pageCount),
    ),
  );
}

class _JumpDialog extends StatefulWidget {
  const _JumpDialog({required this.current, required this.pageCount});

  final int current;
  final int pageCount;

  @override
  State<_JumpDialog> createState() => _JumpDialogState();
}

class _JumpDialogState extends State<_JumpDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: '${widget.current}');
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final page = int.tryParse(_controller.text);
    if (page == null || page < 1 || page > widget.pageCount) {
      setState(() => _error = 'Enter 1 to ${widget.pageCount}');
      return;
    }
    Navigator.pop(context, page);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Jump to page'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Go')),
      ],
    );
  }
}
