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
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 16),
                Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.12,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(
                          Icons.tune_rounded,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Reader settings',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Make your reading experience yours',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _Choice(
                  label: 'Reading mode',
                  icon: Icons.palette_outlined,
                  values: ReadingMode.values,
                  selected: settings.readingMode,
                  labelOf: (v) => v.label,
                  onSelected: (v) => update((s) => s.copyWith(readingMode: v)),
                ),
                _Choice(
                  label: 'Scrolling',
                  icon: Icons.swap_horiz_rounded,
                  values: ScrollLayout.values,
                  selected: settings.scrollLayout,
                  labelOf: (v) => v.label,
                  onSelected: (v) => update((s) => s.copyWith(scrollLayout: v)),
                ),
                if (!isPdf)
                  _Choice(
                    label: 'Text alignment',
                    icon: Icons.format_align_left_rounded,
                    values: TextAlignment.values,
                    selected: settings.textAlignment,
                    labelOf: (v) => v.label,
                    onSelected: (v) =>
                        update((s) => s.copyWith(textAlignment: v)),
                  ),
                if (settings.scrollLayout == ScrollLayout.vertical)
                  _Stepper(
                    label: 'Page spacing',
                    icon: Icons.space_bar_rounded,
                    value: settings.pageGap,
                    min: 0,
                    max: ReaderSettings.maxSpacing,
                    step: ReaderSettings.spacingStep,
                    onChanged: (v) => update((s) => s.copyWith(pageGap: v)),
                  ),
                if (!isPdf)
                  _Stepper(
                    label: 'Text size',
                    icon: Icons.format_size_rounded,
                    value: settings.fontSize,
                    min: ReaderSettings.minFontSize,
                    max: ReaderSettings.maxFontSize,
                    step: 2,
                    onChanged: (v) => update((s) => s.copyWith(fontSize: v)),
                  ),
                const SizedBox(height: 4),
                Divider(color: theme.colorScheme.outlineVariant),
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    icon: const Icon(Icons.restart_alt_rounded),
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
    required this.icon,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(label: label, icon: icon),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var index = 0; index < values.length; index++) ...[
                if (index > 0) const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => onSelected(values[index]),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: values[index] == selected
                          ? scheme.onPrimary
                          : scheme.onSurface,
                      backgroundColor: values[index] == selected
                          ? scheme.primary
                          : scheme.surface,
                      side: BorderSide(
                        color: values[index] == selected
                            ? scheme.primary
                            : scheme.outlineVariant,
                      ),
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(
                      labelOf(values[index]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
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
    required this.icon,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Expanded(
            child: _SectionHeading(label: label, icon: icon),
          ),
          IconButton.filledTonal(
            tooltip: 'Decrease $label',
            icon: const Icon(Icons.remove_rounded),
            onPressed: value > min ? () => onChanged(value - step) : null,
            visualDensity: VisualDensity.compact,
          ),
          SizedBox(
            width: 48,
            child: Text(
              '${value.round()}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Increase $label',
            icon: const Icon(Icons.add_rounded),
            onPressed: value < max ? () => onChanged(value + step) : null,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(label, style: theme.textTheme.titleMedium),
      ],
    );
  }
}
