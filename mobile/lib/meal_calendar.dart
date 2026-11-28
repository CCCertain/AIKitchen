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
    (kitchen
                    .rows('meal_calendar')
                    .where((row) => row['id'] == _entryId(day, slot))
                    .firstOrNull?['dish_ids']
                as List? ??
            const [])
        .whereType<String>()
        .toList();

Future<void> _saveMeal(DateTime day, MealSlot slot, List<String> ids) {
  final id = _entryId(day, slot);
  if (ids.isEmpty) return kitchen.remove('meal_calendar', id);
  return kitchen.upsert('meal_calendar', {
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
  await _saveMeal(day, chosen, merged.toList());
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
    final selected = await pickDishes(context, _mealIds(_day, slot));
    if (selected != null) await _saveMeal(_day, slot, selected);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('膳食计划')),
    body: AnimatedBuilder(
      animation: kitchen,
      builder: (context, _) {
        final monday = DateTime(
          _day.year,
          _day.month,
          _day.day - _day.weekday + 1,
        );
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_day.year}年${_day.month}月',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: '上一周',
                  onPressed: () => setState(
                    () => _day = DateTime(_day.year, _day.month, _day.day - 7),
                  ),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: '下一周',
                  onPressed: () => setState(
                    () => _day = DateTime(_day.year, _day.month, _day.day + 7),
                  ),
                  icon: const Icon(Icons.chevron_right),
                ),
                IconButton(
                  tooltip: '选择日期',
                  onPressed: () async {
                    final day = await _pickDay(context, _day);
                    if (mounted && day != null) setState(() => _day = day);
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (var index = 0; index < 7; index++)
                  Expanded(
                    child: _dayButton(
                      DateTime(monday.year, monday.month, monday.day + index),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            for (final slot in MealSlot.values) _slot(slot),
          ],
        );
      },
    ),
  );

  Widget _dayButton(DateTime day) {
    final selected = DateUtils.isSameDay(_day, day);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: '${day.month}月${day.day}日',
      child: InkWell(
        onTap: () => setState(() => _day = day),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Text('一二三四五六日'[day.weekday - 1]),
              Text(
                '${day.day}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slot(MealSlot slot) {
    final ids = _mealIds(_day, slot);
    final names = ids
        .map((id) => dishes.where((dish) => dish.id == id).firstOrNull?.name)
        .whereType<String>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            slot.label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(ids.isEmpty ? '还未安排' : names.join('、')),
          trailing: IconButton(
            tooltip: ids.isEmpty ? '添加${slot.label}' : '编辑${slot.label}',
            icon: Icon(
              ids.isEmpty ? Icons.add_circle_outline : Icons.edit_outlined,
            ),
            onPressed: () => _edit(slot),
          ),
        ),
        if (ids.isNotEmpty)
          TextButton.icon(
            onPressed: () => widget.onArrange(context, ids, slot, day: _day),
            icon: const Icon(Icons.timer_outlined),
            label: const Text('安排这餐'),
          ),
        const Divider(),
      ],
    );
  }
}
