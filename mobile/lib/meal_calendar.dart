import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'recipe_catalog.dart';
import 'wechef_atmosphere.dart';
import 'wechef_icons.dart';
import 'wechef_theme.dart';

enum MealSlot {
  breakfast('早餐'),
  lunch('午餐'),
  dinner('晚餐');

  const MealSlot(this.label);
  final String label;
}

typedef OpenArrangement =
    void Function(
      BuildContext context,
      List<String> ids,
      MealSlot? slot, {
      DateTime? day,
      int? people,
    });

String _entryId(DateTime day, MealSlot slot) =>
    '${dayLabel(day.toIso8601String())}-${slot.name}';

Map<String, dynamic> calendarMeal(DateTime day, MealSlot slot) =>
    kitchen
        .rows('meal_calendar')
        .where((row) => row['id'] == _entryId(day, slot))
        .firstOrNull ??
    {};

List<String> _mealIds(DateTime day, MealSlot slot) =>
    (calendarMeal(day, slot)['dish_ids'] as List? ?? const [])
        .whereType<String>()
        .toList();

Future<void> _saveMeal(
  DateTime day,
  MealSlot slot,
  List<String> ids, {
  int? people,
  Map<String, Object>? equipment,
  Map<int, String>? cookNames,
  List<Map<String, Object?>>? cookMembers,
}) {
  final id = _entryId(day, slot);
  if (ids.isEmpty) return kitchen.remove('meal_calendar', id);
  return kitchen.upsert('meal_calendar', {
    ...calendarMeal(day, slot),
    'people': ?people,
    'equipment': ?equipment,
    if (cookNames != null && cookNames.isNotEmpty)
      'cook_names': {
        for (final entry in cookNames.entries) '${entry.key}': entry.value,
      },
    if (cookMembers != null && cookMembers.isNotEmpty)
      'cook_members': cookMembers,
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
  Map<int, String>? cookNames,
  List<Map<String, Object?>>? cookMembers,
}) async {
  await kitchen.load();
  if (!context.mounted) return;
  final day = await _pickDay(context, DateTime.now());
  if (day == null || !context.mounted) return;
  final chosen = await showModalBottomSheet<MealSlot>(
    context: context,
    builder: (sheet) {
      final p = WcPalette.of(sheet);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Text(
                  '加入 ${day.month}月${day.day}日 的哪一餐？',
                  style: Wc.serifTitle(
                    p.ink,
                    size: 19,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              WcGroup(
                children: [
                  for (final option in MealSlot.values)
                    ListTile(
                      leading: WechefMealEmblem(
                        slot: option,
                        size: 20,
                        color: option == slot ? p.accent : p.inkSoft,
                      ),
                      title: Text(
                        option.label,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: option == slot ? p.accent : p.ink,
                        ),
                      ),
                      selected: option == slot,
                      trailing: option == slot
                          ? Icon(Icons.check_rounded, color: p.accent, size: 19)
                          : Icon(Icons.chevron_right_rounded, color: p.faint),
                      onTap: () => Navigator.pop(sheet, option),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (chosen == null || !context.mounted) return;
  final merged = {..._mealIds(day, chosen), ...ids};
  if (merged.length > 8) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('这餐最多可安排 8 道菜，请先在膳食计划中调整。')),
    );
    return;
  }
  await _saveMeal(
    day,
    chosen,
    merged.toList(),
    people: people,
    equipment: equipment,
    cookNames: cookNames,
    cookMembers: cookMembers,
  );
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已加入 ${day.month}月${day.day}日 ${chosen.label}')),
    );
  }
}

Color _slotTone(WcPalette p, MealSlot slot) => switch (slot) {
  MealSlot.breakfast => p.brass,
  MealSlot.lunch => p.accent,
  MealSlot.dinner => p.slate,
};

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

  bool _hasPlannedMeal(DateTime day) =>
      MealSlot.values.any((slot) => _mealIds(day, slot).isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final monday = DateTime(_day.year, _day.month, _day.day - _day.weekday + 1);
    final today = DateUtils.isSameDay(_day, DateTime.now());

    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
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
              builder: (context, _) {
                final plannedCount = MealSlot.values
                    .where((slot) => _mealIds(_day, slot).isNotEmpty)
                    .length;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
                  children: [
                    // 建筑感周历卡
                    WcCard(
                      radius: Wc.radiusLg,
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              IconButton(
                                tooltip: '上一周',
                                onPressed: () => _moveWeek(-1),
                                icon: Icon(
                                  Icons.chevron_left_rounded,
                                  color: p.ink,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  '${_day.year}年${_day.month}月',
                                  textAlign: TextAlign.center,
                                  style: Wc.serifTitle(
                                    p.ink,
                                    size: 18,
                                  ).copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              IconButton(
                                tooltip: '下一周',
                                onPressed: () => _moveWeek(1),
                                icon: Icon(
                                  Icons.chevron_right_rounded,
                                  color: p.ink,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (var index = 0; index < 7; index++)
                                Expanded(
                                  child: _dayButton(
                                    p,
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
                    const SizedBox(height: 22),

                    // 当日标题行
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            '${today ? '今天 · ' : ''}${_day.month}月${_day.day}日',
                            style: Wc.serifTitle(
                              p.ink,
                              size: 22,
                            ).copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        WcTag(
                          plannedCount == 0
                              ? '尚未安排'
                              : '已排 $plannedCount 餐',
                          positive: plannedCount > 0,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 三餐独立质感卡片
                    for (final slot in MealSlot.values) ...[
                      _slotCard(p, slot),
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayButton(WcPalette p, DateTime day) {
    final selected = DateUtils.isSameDay(_day, day);
    final isToday = DateUtils.isSameDay(DateTime.now(), day);
    final hasMeal = _hasPlannedMeal(day);
    final weekday = '一二三四五六日'[day.weekday - 1];
    void select() => setState(() => _day = day);

    final activeBg = p.isDark ? p.accent : Wc.obsidian;
    final activeFg = p.isDark ? const Color(0xFF141210) : Colors.white;

    return Semantics(
      selected: selected,
      button: true,
      onTap: select,
      label: '${day.month}月${day.day}日，星期$weekday',
      excludeSemantics: true,
      child: InkWell(
        onTap: select,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                weekday,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.accent : p.faint,
                ),
              ),
              const SizedBox(height: 5),
              AnimatedContainer(
                duration: Wc.fast,
                curve: Wc.curve,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                decoration: BoxDecoration(
                  color: selected
                      ? activeBg
                      : (isToday ? p.accentSoft : Colors.transparent),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? activeFg
                        : (isToday ? p.accent : p.ink),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 4.5,
                height: 4.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: hasMeal ? p.accent : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slotCard(WcPalette p, MealSlot slot) {
    final row = calendarMeal(_day, slot);
    final ids = _mealIds(_day, slot);
    final names = ids
        .map((id) => recipeById(id)?.name)
        .whereType<String>()
        .toList();
    final cookNames = () {
      final raw = row['cook_names'];
      if (raw is! Map || raw.isEmpty) return const <String>[];
      final entries = raw.entries.toList()
        ..sort(
          (a, b) => (int.tryParse('${a.key}') ?? 0).compareTo(
            int.tryParse('${b.key}') ?? 0,
          ),
        );
      return entries
          .map((e) => '${e.value}'.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }();
    final tone = _slotTone(p, slot);

    return WcCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tone.withValues(alpha: p.isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: WechefMealEmblem(slot: slot, size: 20, color: tone),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      slot.label,
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ids.isEmpty ? '还未安排' : names.join('、'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        color: ids.isEmpty ? p.faint : p.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: ids.isEmpty ? '添加${slot.label}' : '编辑${slot.label}',
                icon: Icon(
                  ids.isEmpty ? Icons.add_rounded : Icons.edit_outlined,
                  color: p.ink,
                ),
                onPressed: () => _edit(slot),
              ),
            ],
          ),
          if (ids.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, thickness: 0.6, color: p.line),
            const SizedBox(height: 10),
            Row(
              children: [
                WcTag('${ids.length} 道菜', tone: tone),
                if (cookNames.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: WcTag(
                      cookNames.join('、'),
                      tone: p.inkSoft,
                    ),
                  ),
                ],
                const Spacer(),
                TextButton.icon(
                  onPressed: () =>
                      widget.onArrange(context, ids, slot, day: _day),
                  icon: Icon(Icons.timer_outlined, size: 17, color: p.accent),
                  label: Text(
                    '安排这餐',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontWeight: FontWeight.w700,
                      color: p.accent,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
