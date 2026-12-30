class RecipeAmount {
  const RecipeAmount(
    this.name, {
    this.quantity,
    this.maximum,
    this.unit,
    this.raw,
    this.seasoning = false,
    this.translatedName,
    this.translatedRaw,
  });

  final String name;
  final double? quantity;
  final double? maximum;
  final String? unit;
  final String? raw;
  final bool seasoning;
  final String? translatedName;
  final String? translatedRaw;

  String get displayName => translatedName ?? name;
  String get displayRaw => translatedRaw ?? raw ?? displayName;

  RecipeAmount withTranslation(String? name, String? raw) => RecipeAmount(
    this.name,
    quantity: quantity,
    maximum: maximum,
    unit: unit,
    raw: this.raw,
    seasoning: seasoning,
    translatedName: name,
    translatedRaw: raw,
  );

  String? scaled(num people, int? sourcePeople) {
    if (sourcePeople == null || quantity == null || unit == null) return null;
    return recipeQuantity(
      quantity! * people / sourcePeople,
      unit!,
      maximum: maximum == null ? null : maximum! * people / sourcePeople,
    );
  }
}

String recipeQuantity(double amount, String unit, {double? maximum}) {
  String number(double value) =>
      value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
  final low = number(amount);
  final high = maximum == null ? low : number(maximum);
  final displayUnit = switch (unit) {
    'mL' => '毫升',
    'L' => '升',
    _ => unit,
  };
  return '${low == high ? low : '$low–$high'} $displayUnit';
}

const _vulgarFractions = {
  '¼': '1/4',
  '½': '1/2',
  '¾': '3/4',
  '⅓': '1/3',
  '⅔': '2/3',
  '⅕': '1/5',
  '⅖': '2/5',
  '⅗': '3/5',
  '⅘': '4/5',
  '⅙': '1/6',
  '⅚': '5/6',
  '⅛': '1/8',
  '⅜': '3/8',
  '⅝': '5/8',
  '⅞': '7/8',
};

const _number = r'(?:\d+\s+\d+\s*/\s*\d+|\d+\s*/\s*\d+|\d+(?:\.\d+)?|\.\d+)';
const _separator = r'(?:[-–—~～至]|\bto\b)';
const _units =
    r'(?:毫升|千克|公斤|汤匙|茶匙|大匙|小匙|克|升|勺|杯|个|只|瓣|根|片|颗|撮|克拉|kg|ml|grams?|kilograms?|millilit(?:er|re)s?|lit(?:er|re)s?|cups?|tablespoons?|teaspoons?|tbsp\.?|tsp\.?|ounces?|pounds?|oz\.?|lbs?\.?|cloves?|pinch(?:es)?|slices?|pieces?|g|l)';
final _chineseAmount = RegExp(
  '^(.+?)\\s*(?:约\\s*)?($_number)(?:\\s*$_separator\\s*($_number))?\\s*($_units)(?:[\\s.。]*[（(].*?[）)])?\\s*[.。]?'
  r'$',
  caseSensitive: false,
);
final _englishAmount = RegExp(
  '^(?:about\\s+|approx\\.?\\s*)?($_number)(?:\\s*$_separator\\s*($_number))?\\s*($_units)(?:\\s*\\([^)]*\\))?\\s+(?:of\\s+)?(.+)'
  r'$',
  caseSensitive: false,
);
final _englishCount = RegExp(
  '^($_number)(?:\\s*$_separator\\s*($_number))?\\s+((?:eggs?|onions?|carrots?|potatoes?|tomatoes?|apples?|lemons?|limes?|bananas?|pears?|cucumbers?|peppers?)(?:[ ,].*)?)'
  r'$',
  caseSensitive: false,
);
final _mixed = RegExp(r'^(\d+)?\s*(\d+)\s*/\s*(\d+)$');

double? _amountNumber(String input) {
  final text = input.trim();
  if (!text.contains('/')) return double.tryParse(text);
  final match = _mixed.firstMatch(text);
  if (match == null) return null;
  final denominator = int.parse(match[3]!);
  if (denominator == 0) return null;
  return (int.tryParse(match[1] ?? '') ?? 0) +
      int.parse(match[2]!) / denominator;
}

String _unit(String raw) => switch (raw.toLowerCase().replaceAll('.', '')) {
  'g' || 'gram' || 'grams' => '克',
  '公斤' || 'kg' || 'kilogram' || 'kilograms' => '千克',
  '毫升' ||
  'ml' ||
  'milliliter' ||
  'milliliters' ||
  'millilitre' ||
  'millilitres' => 'mL',
  '升' || 'l' || 'liter' || 'liters' || 'litre' || 'litres' => 'L',
  'cup' || 'cups' => '杯',
  'tbsp' || 'tablespoon' || 'tablespoons' || '大匙' => '汤匙',
  'tsp' || 'teaspoon' || 'teaspoons' || '小匙' => '茶匙',
  'oz' || 'ounce' || 'ounces' => '盎司',
  'lb' || 'lbs' || 'pound' || 'pounds' => '磅',
  'clove' || 'cloves' => '瓣',
  'pinch' || 'pinches' => '撮',
  'slice' || 'slices' => '片',
  'piece' || 'pieces' => '块',
  _ => raw,
};

final _seasoning = RegExp(
  r'盐|料酒|淀粉|酱油|生抽|老抽|食用油|香醋|白糖|花椒|胡椒|蚝油|\b(salt|pepper|oil|vinegar|sugar|soy sauce|starch)\b',
  caseSensitive: false,
);

RecipeAmount parseRecipeAmount(RecipeAmount original) {
  final raw = original.raw;
  if (raw == null || original.maximum != null) return original;
  var normalized = raw.trim().replaceAll('⁄', '/');
  for (final entry in _vulgarFractions.entries) {
    normalized = normalized.replaceAll(entry.key, ' ${entry.value}');
  }
  normalized = normalized.trim();
  final chinese = _chineseAmount.firstMatch(normalized);
  final english = _englishAmount.firstMatch(normalized);
  final count = _englishCount.firstMatch(normalized);
  final parts = switch ((chinese, english, count)) {
    (final Match m, _, _) => (m[1]!, m[2]!, m[3], m[4]!),
    (_, final Match m, _) => (m[4]!, m[1]!, m[2], m[3]!),
    (_, _, final Match m) => (m[3]!, m[1]!, m[2], '个'),
    _ => null,
  };
  if (parts == null) return original;
  final (name, minimum, maximum, unit) = parts;
  // Keep compound amounts intact (for example, 1 cup plus 2 tablespoons).
  if (name.contains(
    RegExp(r'^\s*(?:\+|plus\b|and\s+\d|\d)', caseSensitive: false),
  )) {
    return original;
  }
  final low = _amountNumber(minimum);
  final high = maximum == null ? null : _amountNumber(maximum);
  if (low == null ||
      !low.isFinite ||
      low <= 0 ||
      (maximum != null && (high == null || !high.isFinite || high < low))) {
    return original;
  }
  return RecipeAmount(
    name.trim(),
    quantity: low,
    maximum: high,
    unit: _unit(unit),
    raw: raw,
    seasoning: original.seasoning || _seasoning.hasMatch(name),
  );
}

final _stepAmount = RegExp(r'\{\{(\d+(?:\.\d+)?):([^{}]+)\}\}');

String scaleRecipeInstruction(String text, num people, int? sourcePeople) =>
    text.replaceAllMapped(
      _stepAmount,
      (match) => recipeQuantity(
        double.parse(match[1]!) *
            (sourcePeople == null ? 1 : people / sourcePeople),
        match[2]!,
      ),
    );
