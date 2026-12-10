import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/domain/reading_position.dart';
import 'jump_to_page_dialog.dart';

class ReaderChrome extends StatelessWidget {
  const ReaderChrome({
    required this.visible,
    required this.title,
    required this.position,
    required this.onJump,
    required this.onSettings,
    this.onContents,
    super.key,
  });

  final bool visible;
  final String title;
  final ValueListenable<ReadingPosition?> position;
  final ValueChanged<int> onJump;
  final VoidCallback onSettings;
  final VoidCallback? onContents;

  Future<void> _promptJump(BuildContext context, ReadingPosition value) async {
    final page = await showJumpToPageDialog(
      context,
      current: value.page,
      pageCount: value.pageCount,
    );
    if (page != null) onJump(page);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: Column(
            children: [
              SizedBox(
                height: kToolbarHeight + MediaQuery.paddingOf(context).top,
                child: AppBar(
                  backgroundColor: scheme.surface,
                  foregroundColor: scheme.onSurface,
                  title: Text(title, overflow: TextOverflow.ellipsis),
                  actions: [
                    if (onContents != null)
                      IconButton(
                        tooltip: 'Contents',
                        icon: const Icon(Icons.toc),
                        onPressed: onContents,
                      ),
                    IconButton(
                      tooltip: 'Reading settings',
                      icon: const Icon(Icons.text_fields),
                      onPressed: onSettings,
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Material(
                color: scheme.surface,
                child: SafeArea(
                  top: false,
                  child: ValueListenableBuilder<ReadingPosition?>(
                    valueListenable: position,
                    builder: (context, value, _) => value == null
                        ? const SizedBox.shrink()
                        : _Scrubber(
                            position: value,
                            onJump: onJump,
                            onPrompt: () => _promptJump(context, value),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Scrubber extends StatefulWidget {
  const _Scrubber({
    required this.position,
    required this.onJump,
    required this.onPrompt,
  });

  final ReadingPosition position;
  final ValueChanged<int> onJump;
  final VoidCallback onPrompt;

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  double? _drag;

  @override
  void didUpdateWidget(covariant _Scrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_drag?.round() == widget.position.page) _drag = null;
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.position.pageCount;
    final value = _drag ?? widget.position.page.clamp(1, count).toDouble();
    final page = value.round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: count > 1
                ? Slider(
                    min: 1,
                    max: count.toDouble(),
                    value: value,
                    label: '$page',
                    inactiveColor: Theme.of(context).colorScheme.primary
                        .withValues(alpha: 0.5),
                    onChanged: (value) => setState(() => _drag = value),
                    showValueIndicator: page == value.round()
                        ? ShowValueIndicator.onDrag
                        : ShowValueIndicator.onlyForContinuous,
                    onChangeEnd: (value) {
                      final target = value.round();
                      setState(() {
                        _drag = target == widget.position.page
                            ? null
                            : target.toDouble();
                      });
                      widget.onJump(target);
                    },
                  )
                : const SizedBox(height: 48),
          ),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary
                  .withValues(alpha: 0.1),
            ),
            onPressed: widget.onPrompt,
            child: Text(
              textAlign: TextAlign.center,
              count > 0 ? '$page / $count' : '$page',
            ),
          ),
        ],
      ),
    );
  }
}
