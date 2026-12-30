import 'meal_planner.dart';

final _unsafe = RegExp(
  r'爆炒|翻炒|油炸|滑油|煎|炸制|炸至|炸成|下锅炸|炸熟|收汁|勾芡|不断搅拌|持续搅拌|热油|翻面|搅动|stir[ -]?fr[yi]|deep[ -]?fr[yi]|stir continuously',
  caseSensitive: false,
);

List<String> recipeNeeds(Object? value, String id) {
  if (value is! List ||
      value.any((n) => n is! String || !kitchenResourceNames.containsKey(n)) ||
      value.toSet().length != value.length) {
    throw FormatException('Invalid resources: $id');
  }
  return value.cast<String>().toList();
}

Attendance checkAttendance(
  String id,
  Map row,
  RecipeStep step, {
  String startup = '',
}) {
  final mode = row['attendance'] ?? defaultAttendance(step).name;
  final level = Attendance.values.where((a) => a.name == mode).firstOrNull;
  final passive = !needsCook(step);
  if (level == null ||
      (level == Attendance.active) == passive ||
      (row.containsKey('handsFree') && row['handsFree'] != passive)) {
    throw FormatException('Inconsistent attendance: $id');
  }
  if (!passive) return level;
  final key = (step.needs.toList()..sort()).join(',');
  final text = step.title + ' ' + (row['detail'] ?? '').toString();
  final valid = switch (key) {
    '' || 'rice_cooker' || 'oven' || 'microwave' || 'air_fryer' ||
    'pressure_cooker' || 'burner,pressure_cooker' || 'burner,steamer' ||
    'steamer' => true,
    // Residual heat only. The pot stays occupied without a burner or cook.
    'wok' =>
      level == Attendance.handsFree &&
      row['offHeat'] == true &&
      step.title == '静置计时' &&
      startup.contains('关火后加盖静置'),
    'burner,stockpot' || 'burner,wok' =>
      level == Attendance.light && step.minutes >= 10 &&
      RegExp(r'小火.{0,12}[焖炖煮煲煨]|慢炖|慢煮|simmer', caseSensitive: false).hasMatch(text),
    _ => false,
  };
  if (!valid || step.minutes < 5 || _unsafe.hasMatch('$startup $text')) {
    throw FormatException('Unsafe passive step: $id');
  }
  return level;
}

/// References are local to one recipe and must point backwards.
/// Explicit edges replace the implicit predecessor, including [] for a root.
class RecipeEdges {
  RecipeEdges(this.dish);
  final String dish;
  final _ids = <String, int>{};
  final parents = <int, List<int>>{};

  void add(Map row, int index) {
    final refs = row['dependsOn'];
    if (row.containsKey('dependsOn')) {
      if (refs is! List ||
          refs.toSet().length != refs.length ||
          refs.any((id) => id is! String || !_ids.containsKey(id))) {
        throw FormatException('Invalid or cyclic dependency: $dish');
      }
      parents[index] = [for (final id in refs) _ids[id]!];
    }
    if (row.containsKey('id')) {
      final id = row['id'];
      if (id is! String || id.trim().isEmpty || _ids.containsKey(id)) {
        throw FormatException('Invalid or duplicate step id: $dish');
      }
      _ids[id] = index;
    }
  }

  void validate(List<RecipeStep> steps) {
    if (parents.isEmpty) return;
    final serving = steps.lastIndexWhere((s) => s.title != '清洗炒锅');
    final connected = {serving};
    for (var i = steps.length - 1; i >= 0; i--) {
      if (i > serving) {
        if (parents.containsKey(i)) {
          throw FormatException('Detached cleanup: $dish');
        }
        continue;
      }
      if (!connected.contains(i)) {
        throw FormatException('Missing join before serving: $dish');
      }
      connected.addAll(parents[i] ?? [if (i > 0) i - 1]);
    }
  }
}
