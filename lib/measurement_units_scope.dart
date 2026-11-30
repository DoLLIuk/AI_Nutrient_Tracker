import 'package:flutter/material.dart';

import 'measurement_units.dart';

class MeasurementUnitsScope
    extends InheritedNotifier<ValueNotifier<MeasurementUnits>> {
  final ValueChanged<MeasurementUnits> onChanged;

  const MeasurementUnitsScope({
    super.key,
    required ValueNotifier<MeasurementUnits> units,
    required this.onChanged,
    required super.child,
  }) : super(notifier: units);

  MeasurementUnits get units => notifier!.value;

  static MeasurementUnitsScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MeasurementUnitsScope>()!;
}

class MeasurementUnitSelector<T extends Enum> extends StatelessWidget {
  final T selected;
  final List<T> values;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  const MeasurementUnitSelector({
    super.key,
    required this.selected,
    required this.values,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SegmentedButton<T>(
      segments: [
        for (final value in values)
          ButtonSegment(value: value, label: Text(label(value))),
      ],
      selected: {selected},
      showSelectedIcon: false,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.primary
              : colors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.onPrimary
              : colors.onSurface,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      onSelectionChanged: (selection) => onChanged(selection.single),
    );
  }
}
