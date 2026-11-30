import 'dart:convert';

const _centimetersPerInch = 2.54;
const _kilogramsPerPound = 0.45359237;
const _gramsPerOunce = _kilogramsPerPound * 1000 / 16;

const minConfirmedPortionGrams = 1.0;
const maxConfirmedPortionGrams = 2000.0;

enum HeightUnit {
  cm('cm'),
  ftIn('ft + in');

  const HeightUnit(this.label);

  final String label;

  static double toCentimeters(double feet, double inches) =>
      (feet * 12 + inches) * _centimetersPerInch;

  static ({int feet, double inches}) feetAndInches(
    double centimeters, {
    int decimalPlaces = 0,
  }) {
    final totalInches = double.parse(
      (centimeters / _centimetersPerInch).toStringAsFixed(decimalPlaces),
    );
    return (feet: totalInches ~/ 12, inches: totalInches % 12);
  }

  String format(double centimeters, {int decimalPlaces = 0}) {
    if (this == cm) return '${formatMeasurement(centimeters, 0)} cm';
    final height = feetAndInches(centimeters, decimalPlaces: decimalPlaces);
    return '${height.feet} ft ${formatMeasurement(height.inches, decimalPlaces)} in';
  }
}

enum WeightUnit {
  kg,
  lb;

  double fromKilograms(double kilograms) =>
      this == kg ? kilograms : kilograms / _kilogramsPerPound;

  double toKilograms(double value) =>
      this == kg ? value : value * _kilogramsPerPound;

  String format(double kilograms) =>
      '${formatMeasurement(fromKilograms(kilograms), 1)} $name';

  String formatNutrientRate(double gramsPerKilogram) =>
      '${formatMeasurement(toKilograms(gramsPerKilogram), 2)} g/$name';
}

enum FoodWeightUnit {
  g,
  oz;

  double fromGrams(double grams) => this == g ? grams : grams / _gramsPerOunce;

  double toGrams(double value) => this == g ? value : value * _gramsPerOunce;

  String inputText(double grams) {
    final amount = fromGrams(grams);
    // Keep small positive portions visible instead of rounding them to zero.
    return amount > 0 && amount < 0.1
        ? amount.toStringAsPrecision(2)
        : formatMeasurement(amount, 1);
  }

  String format(double grams) {
    final amount = '${inputText(grams)} $name';
    return this == g ? amount : '$amount (${g.inputText(grams)} g)';
  }

  String get confirmationRangeMessage {
    if (this == g) return 'Portion must be between 1 and 2000 g.';
    // Round the endpoints inward so both values can be entered as displayed.
    const scale = 10000;
    final min = (fromGrams(minConfirmedPortionGrams) * scale).ceil() / scale;
    final max = (fromGrams(maxConfirmedPortionGrams) * scale).floor() / scale;
    return 'Portion must be between $min and $max oz.';
  }

  String? validateConfirmation(double? grams) {
    if (grams == null || !grams.isFinite) {
      return 'Enter a number in ${this == g ? 'grams' : 'ounces'}.';
    }
    if (grams < minConfirmedPortionGrams || grams > maxConfirmedPortionGrams) {
      return confirmationRangeMessage;
    }
    return null;
  }
}

class MeasurementUnits {
  final HeightUnit height;
  final WeightUnit bodyWeight;
  final FoodWeightUnit foodWeight;

  const MeasurementUnits({
    this.height = HeightUnit.cm,
    this.bodyWeight = WeightUnit.kg,
    this.foodWeight = FoodWeightUnit.g,
  });

  static MeasurementUnits forRegion(String? countryCode) => countryCode == 'US'
      ? const MeasurementUnits(
          height: HeightUnit.ftIn,
          bodyWeight: WeightUnit.lb,
          foodWeight: FoodWeightUnit.oz,
        )
      : const MeasurementUnits();

  MeasurementUnits copyWith({
    HeightUnit? height,
    WeightUnit? bodyWeight,
    FoodWeightUnit? foodWeight,
  }) => MeasurementUnits(
    height: height ?? this.height,
    bodyWeight: bodyWeight ?? this.bodyWeight,
    foodWeight: foodWeight ?? this.foodWeight,
  );

  String encode() => jsonEncode({
    'height': height.name,
    'bodyWeight': bodyWeight.name,
    'foodWeight': foodWeight.name,
  });

  static MeasurementUnits? decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final height = _matchingUnit(HeightUnit.values, json['height']);
      final bodyWeight = _matchingUnit(WeightUnit.values, json['bodyWeight']);
      final foodWeight = _matchingUnit(
        FoodWeightUnit.values,
        json['foodWeight'],
      );
      if (height == null || bodyWeight == null || foodWeight == null) {
        return null;
      }
      return MeasurementUnits(
        height: height,
        bodyWeight: bodyWeight,
        foodWeight: foodWeight,
      );
    } on FormatException {
      return null;
    }
  }

  static T? _matchingUnit<T extends Enum>(List<T> values, Object? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

String formatMeasurement(double value, int decimalPlaces) {
  final text = value.toStringAsFixed(decimalPlaces);
  if (decimalPlaces == 0 || !text.contains('.') || text.contains('e')) {
    return text;
  }
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

double? parseMeasurement(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  return value != null && value.isFinite ? value : null;
}
