import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../settings/domain/reader_settings.dart';
import '../../../settings/presentation/settings_controller.dart';
import '../reader_style.dart';

Future<void> showCustomizationSheet(
  BuildContext context, {
  required bool isPdf,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // The sheet paints itself so it can follow the reading mode live.
    backgroundColor: Colors.transparent,
    // Keep the page visible so changes can be previewed live.
    barrierColor: Colors.black26,
    builder: (_) => _CustomizationSheet(isPdf: isPdf),
  );
}

class _CustomizationSheet extends ConsumerWidget {
  const _CustomizationSheet({required this.isPdf});

  final bool isPdf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final theme = ReaderStyle.of(settings.readingMode).toTheme();

    void update(ReaderSettings Function(ReaderSettings) change) =>
        controller.update(change);

    return Theme(
      data: theme,
      child: Material(
        color: theme.colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Choice(
                  label: 'Reading mode',
                  values: ReadingMode.values,
                  selected: settings.readingMode,
                  labelOf: (v) => v.label,
                  onSelected: (v) => update((s) => s.copyWith(readingMode: v)),
                ),
                _Choice(
                  label: 'Scrolling',
                  values: ScrollLayout.values,
                  selected: settings.scrollLayout,
                  labelOf: (v) => v.label,
                  onSelected: (v) => update((s) => s.copyWith(scrollLayout: v)),
                ),
                if (isPdf || settings.scrollLayout == ScrollLayout.vertical)
                  _Stepper(
                    label: 'Page spacing',
                    value: settings.pageGap,
                    min: 0,
                    max: ReaderSettings.maxSpacing,
                    step: ReaderSettings.spacingStep,
                    onChanged: (v) => update((s) => s.copyWith(pageGap: v)),
                  ),
                if (!isPdf)
                  _Stepper(
                    label: 'Text size',
                    value: settings.fontSize,
                    min: ReaderSettings.minFontSize,
                    max: ReaderSettings.maxFontSize,
                    step: 2,
                    onChanged: (v) => update((s) => s.copyWith(fontSize: v)),
                  ),
                const SizedBox(height: 12),
                _Choice(
                  label: 'App theme',
                  values: AppThemeMode.values,
                  selected: settings.themeMode,
                  labelOf: (v) => v.label,
                  onSelected: (v) => update((s) => s.copyWith(themeMode: v)),
                ),
                Center(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.restore),
                    label: const Text('Reset to default'),
                    onPressed: controller.reset,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice<T extends Object> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final String label;
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final value in values)
                ChoiceChip(
                  label: Text(labelOf(value)),
                  selected: value == selected,
                  onSelected: (_) => onSelected(value),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(
          tooltip: 'Decrease $label',
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => onChanged(value - step) : null,
        ),
        SizedBox(
          width: 48,
          child: Text('${value.round()}', textAlign: TextAlign.center),
        ),
        IconButton(
          tooltip: 'Increase $label',
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => onChanged(value + step) : null,
        ),
      ],
    );
  }
}
