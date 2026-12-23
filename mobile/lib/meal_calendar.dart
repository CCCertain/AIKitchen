import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'recipe_catalog.dart';

enum MealSlot {
  breakfast('早餐'),
  lunch('午餐'),
  dinner('晚餐');

  const MealSlot(this.label);
  final String label;
}

typedef OpenArrangement = void Function(
  BuildContext context,
  List<String> ids,
  MealSlot? slot, {
  DateTime? day,
});

String _entryId(DateTime day, MealSlot slot) =>
    '${dayLabel(day.toIso8601String())}-${slot.name}';

List<String> _mealIds(DateTime day, MealSlot slot) =>
    (calendarMeal(day, slot)['dish_ids'] as List? ?? const [])
        .whereType<String>()
        .toList();

Map<String, dynamic> calendarMeal(DateTime day, MealSlot slot) =>
    kitchen
        .rows('meal_calendar')
        .where((row) => row['id'] == _entryId(day, slot))
        .firstOrNull ??
    {};

Future<void> _saveMeal(
  DateTime day,
  MealSlot slot,
  List<String> ids, {
  int? people,
  Map<String, Object>? equipment,
}) {
  final id = _entryId(day, slot);
  if (ids.isEmpty) return kitchen.remove('meal_calendar', id);
  return kitchen.upsert('meal_calendar', {
    ...calendarMeal(day, slot),
    'people': ?people,
    'equipment': ?equipment,
    'id': id,
    'date': dayLabel(day.toIso8601String()),
    'meal': slot.name,
    'dish_ids': ids,
  });
}

Future<DateTime?> _pickDay(BuildContext context, DateTime current) =>
    showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
    );

Future<void> addToMealCalendar(
  BuildContext context,
  List<String> ids, {
  MealSlot? slot,
  int? people,
  Map<String, Object>? equipment,
}) async {
  await kitchen.load();
  if (!context.mounted) return;
  final day = await _pickDay(context, DateTime.now());
  if (day == null || !context.mounted) return;
  final chosen = await showModalBottomSheet<MealSlot>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in MealSlot.values)
            ListTile(
              title: Text(option.label),
              selected: option == slot,
              onTap: () => Navigator.pop(sheet, option),
            ),
        ],
      ),
    ),
  );
  if (chosen == null || !context.mounted) return;
  final merged = {..._mealIds(day, chosen), ...ids};
  if (merged.length > 8) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('这餐最多可安排 8 道菜，请先在膳食计划中调整。')));
    return;
  }
  await _saveMeal(
    day,
    chosen,
    merged.toList(),
    people: people,
    equipment: equipment,
  );
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已加入 ${day.month}月${day.day}日 ${chosen.label}')),
    );
  }
}

class MealCalendarPage extends StatefulWidget {
  const MealCalendarPage({super.key, required this.onArrange});
  final OpenArrangement onArrange;

  @override
  State<MealCalendarPage> createState() => _MealCalendarPageState();
}

class _MealCalendarPageState extends State<MealCalendarPage> {
  var _day = DateUtils.dateOnly(DateTime.now());

  Future<void> _edit(MealSlot slot) async {
    final day = _day;
    final selected = await pickDishes(context, _mealIds(day, slot));
    if (selected != null) await _saveMeal(day, slot, selected);
  }

  Future<void> _selectDate() async {
    final day = await _pickDay(context, _day);
    if (mounted && day != null) setState(() => _day = day);
  }

  void _moveWeek(int weeks) => setState(() {
    _day = DateTime(_day.year, _day.month, _day.day + weeks * 7);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monday = DateTime(_day.year, _day.month, _day.day - _day.weekday + 1);
    final today = DateUtils.isSameDay(_day, DateTime.now());
    return Scaffold(
      appBar: AppBar(
        title: const Text('膳食计划'),
        actions: [
          IconButton(
            tooltip: '选择日期',
            onPressed: _selectDate,
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: AnimatedBuilder(
            animation: kitchen,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
              children: [
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: '上一周',
                              onPressed: () => _moveWeek(-1),
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Expanded(
                              child: Text(
                                '${_day.year}年${_day.month}月',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            IconButton(
                              tooltip: '下一周',
                              onPressed: () => _moveWeek(1),
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            for (var index = 0; index < 7; index++)
                              Expanded(
                                child: _dayButton(
                                  DateTime(
                                    monday.year,
                                    monday.month,
                                    monday.day + index,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 17, bottom: 8),
                  child: Text(
                    '${today ? '今天 · ' : ''}${_day.month}月${_day.day}日',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final slot in MealSlot.values) ...[
                        if (slot != MealSlot.breakfast)
                          const Divider(height: 1, indent: 14, endIndent: 14),
                        _slot(slot),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayButton(DateTime day) {
    final selected = DateUtils.isSameDay(_day, day);
    final scheme = Theme.of(context).colorScheme;
    final weekday = '一二三四五六日'[day.weekday - 1];
    void select() => setState(() => _day = day);
    return Semantics(
      selected: selected,
      button: true,
      onTap: select,
      label: '${day.month}月${day.day}日，星期$weekday',
      excludeSemantics: true,
      child: InkWell(
        onTap: select,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(weekday, style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 2),
              Container(
                constraints: const BoxConstraints(minWidth: 27, minHeight: 27),
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                decoration: BoxDecoration(
                  color: selected ? scheme.primary : null,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Align(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    '${day.day}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: selected ? scheme.onPrimary : scheme.onSurface,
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

  Widget _slot(MealSlot slot) {
    final ids = _mealIds(_day, slot);
    final names = ids.map((id) => recipeById(id)?.name).whereType<String>();
    final theme = Theme.of(context);
    final icon = switch (slot) {
      MealSlot.breakfast => Icons.free_breakfast_outlined,
      MealSlot.lunch => Icons.wb_sunny_outlined,
      MealSlot.dinner => Icons.nights_stay_outlined,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          dense: true,
          minTileHeight: 58,
          minLeadingWidth: 24,
          horizontalTitleGap: 10,
          contentPadding: const EdgeInsets.only(left: 14, right: 6),
          leading: Icon(icon, size: 22, color: theme.colorScheme.primary),
          title: Text(
            slot.label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(ids.isEmpty ? '还未安排' : names.join('、')),
          trailing: IconButton(
            tooltip: ids.isEmpty ? '添加${slot.label}' : '编辑${slot.label}',
            icon: Icon(ids.isEmpty ? Icons.add : Icons.edit_outlined),
            onPressed: () => _edit(slot),
          ),
        ),
        if (ids.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 38, bottom: 4),
            child: TextButton.icon(
              onPressed: () => widget.onArrange(context, ids, slot, day: _day),
              icon: const Icon(Icons.timer_outlined),
              label: const Text('安排这餐'),
            ),
          ),
      ],
    );
  }
}
