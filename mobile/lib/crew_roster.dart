import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart' show Dish;
import 'serving_plan.dart'
    show CookSkills, cookSkillKindNames, cookSkillTiers, cookSkillsFromTiers;
import 'wechef_profile.dart';
import 'wechef_theme.dart';

/// 常用备餐人员数据模型。
///
/// 底层排程继续使用稳定通道（`备餐人 1`、`备餐人 2`…），
/// 通过稳定唯一 [id] 与当餐快照建立通道到展示身份的映射，
/// 绝不将可编辑的 [name] 作为算法资源唯一标识。
class CookMember {
  const CookMember({
    required this.id,
    required this.name,
    this.colorIndex = 0,
    this.isSelf = false,
    this.skillTiers = const {},
  });

  final String id;
  final String name;
  final int colorIndex;
  final bool isSelf;
  final Map<String, String> skillTiers;

  String get initial {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '厨';
    return trimmed.characters.first.toUpperCase();
  }

  String get skillSummary {
    final strong = <String>[];
    final weak = <String>[];
    for (final entry in skillTiers.entries) {
      final label = cookSkillKindNames[entry.key];
      if (label == null) continue;
      if (entry.value == '擅长') strong.add(label);
      if (entry.value == '生疏') weak.add(label);
    }
    if (strong.isEmpty && weak.isEmpty) return '各工序均衡';
    final parts = <String>[];
    if (strong.isNotEmpty) parts.add('擅长 ${strong.take(2).join('、')}');
    if (weak.isNotEmpty) parts.add('生疏 ${weak.take(2).join('、')}');
    return parts.join(' · ');
  }

  CookMember copyWith({
    String? id,
    String? name,
    int? colorIndex,
    bool? isSelf,
    Map<String, String>? skillTiers,
  }) => CookMember(
    id: id ?? this.id,
    name: name ?? this.name,
    colorIndex: colorIndex ?? this.colorIndex,
    isSelf: isSelf ?? this.isSelf,
    skillTiers: skillTiers ?? this.skillTiers,
  );

  CookMember withSkillTier(String kind, String tier) {
    final next = Map<String, String>.of(skillTiers);
    if (tier == '一般' || !cookSkillTiers.containsKey(tier)) {
      next.remove(kind);
    } else {
      next[kind] = tier;
    }
    return copyWith(skillTiers: next);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color': colorIndex,
    'is_self': isSelf,
    'skill_tiers': skillTiers,
  };

  factory CookMember.fromJson(Map<String, dynamic> map) {
    final rawTiers = map['skill_tiers'];
    final tiers = <String, String>{};
    if (rawTiers is Map) {
      for (final entry in rawTiers.entries) {
        if (entry.key is String &&
            entry.value is String &&
            cookSkillTiers.containsKey(entry.value) &&
            entry.value != '一般') {
          tiers[entry.key as String] = entry.value as String;
        }
      }
    }
    final rawName = (map['name'] as String?)?.trim() ?? '';
    return CookMember(
      id: (map['id'] as String?)?.trim().isNotEmpty == true
          ? (map['id'] as String).trim()
          : 'cook_${newKitchenId()}',
      name: rawName.isEmpty ? '备餐人' : rawName,
      colorIndex: (map['color'] as int?) ?? 0,
      isSelf: map['is_self'] == true,
      skillTiers: tiers,
    );
  }
}

/// Wechef 常用备餐人员头像色板（温暖克制的瓷釉与大地色系）
const List<List<Color>> crewAvatarPalettes = [
  [Color(0xFF453B36), Color(0xFF241F1C)], // 曜石咖
  [Color(0xFFD9875B), Color(0xFFA85734)], // 焦糖陶
  [Color(0xFF5D9481), Color(0xFF2F6554)], // 鼠尾草青
  [Color(0xFF6B7BA6), Color(0xFF3E4C73)], // 暮蓝釉
  [Color(0xFFD3A258), Color(0xFF966927)], // 香槟琥珀
  [Color(0xFFA36E87), Color(0xFF6E3F57)], // 烟霞梅
];

class CrewRoster {
  CrewRoster._();

  static const _rosterKey = 'crew_roster';
  static const _selectedKey = 'selected_crew_ids';
  static const selfId = 'self';

  static CookMember defaultSelf() {
    final profile = WechefProfile.saved();
    final nick = profile.nickname.trim();
    final name =
        nick.isEmpty || nick == WechefProfile.defaultNickname ? '我' : nick;
    return CookMember(
      id: selfId,
      name: name,
      colorIndex: 0,
      isSelf: true,
    );
  }

  /// 读取已保存的常用备餐人列表（确保至少包含默认当前用户）。
  static List<CookMember> savedRoster() {
    final raw = kitchen.rows(_rosterKey);
    if (raw.isEmpty) return [defaultSelf()];
    final members = <CookMember>[];
    final seen = <String>{};
    for (final row in raw) {
      final member = CookMember.fromJson(row);
      if (seen.add(member.id)) members.add(member);
    }
    if (!members.any((m) => m.isSelf || m.id == selfId)) {
      members.insert(0, defaultSelf());
    }
    return members;
  }

  static bool get hasSavedSelection {
    final stored = kitchen.object(_selectedKey)['ids'];
    return stored is List && stored.whereType<String>().isNotEmpty;
  }

  /// 读取上次选中的常用备餐人 ID（如不存在则默认选中当前用户）。
  static List<String> savedSelectedIds([List<CookMember>? roster]) {
    final all = roster ?? savedRoster();
    final validIds = all.map((m) => m.id).toSet();
    final stored = kitchen.object(_selectedKey)['ids'];
    final ids = <String>[
      if (stored is List)
        for (final item in stored.whereType<String>())
          if (validIds.contains(item)) item,
    ];
    if (ids.isEmpty) {
      final self = all.where((m) => m.isSelf || m.id == selfId).firstOrNull;
      return [(self ?? all.first).id];
    }
    return ids;
  }

  static Future<void> saveRoster(List<CookMember> members) async {
    final safe = members.isEmpty ? [defaultSelf()] : members;
    await kitchen.put(_rosterKey, [for (final m in safe) m.toJson()]);
  }

  static Future<void> saveSelectedIds(List<String> ids) async {
    await kitchen.put(_selectedKey, {'ids': ids});
  }

  static List<CookMember> resolveSelected(
    List<String> ids,
    List<CookMember> roster,
  ) {
    final byId = {for (final m in roster) m.id: m};
    final result = <CookMember>[];
    final seen = <String>{};
    for (final id in ids) {
      final member = byId[id];
      if (member != null && seen.add(id)) result.add(member);
    }
    if (result.isEmpty && roster.isNotEmpty) {
      result.add(roster.first);
    }
    return result;
  }

  /// 按指定人数补齐备餐人（例如外部自然语言识别出“两人下厨”或膳食计划恢复时）。
  static List<CookMember> matchCount(
    List<CookMember> current,
    List<CookMember> roster,
    int targetCount,
  ) {
    final count = targetCount.clamp(1, 8);
    final result = List<CookMember>.of(current.take(count));
    final seen = result.map((m) => m.id).toSet();
    for (final member in roster) {
      if (result.length >= count) break;
      if (seen.add(member.id)) result.add(member);
    }
    var seq = result.length + 1;
    while (result.length < count) {
      result.add(
        CookMember(
          id: 'temp_cook_$seq',
          name: '备餐人 $seq',
          colorIndex: (seq - 1) % crewAvatarPalettes.length,
        ),
      );
      seq++;
    }
    return result;
  }

  /// 将当餐选中的备餐人列表映射为通道展示名 `{1: '我', 2: '小陈', ...}`。
  static Map<int, String> laneNames(List<CookMember> selected) => {
    for (var i = 0; i < selected.length; i++) i + 1: selected[i].name,
  };

  /// 将当餐选中的备餐人技能映射为底层通道技能表 `{'备餐人 1': {...}}`。
  static Map<String, Map<String, String>> laneTiers(
    List<CookMember> selected,
  ) => {
    for (var i = 0; i < selected.length; i++)
      if (selected[i].skillTiers.isNotEmpty)
        '备餐人 ${i + 1}': Map<String, String>.of(selected[i].skillTiers),
  };

  static CookSkills laneSkills(List<CookMember> selected) =>
      cookSkillsFromTiers(laneTiers(selected));

  /// 生成当餐不可变人员快照（随 active_meal / cooked 持久化，防止后续修改常用人造成历史错位）。
  static List<Map<String, Object?>> mealSnapshot(List<CookMember> selected) => [
    for (var i = 0; i < selected.length; i++)
      {
        'lane': i + 1,
        'id': selected[i].id,
        'name': selected[i].name,
        'color': selected[i].colorIndex,
        'is_self': selected[i].isSelf,
      },
  ];

  static String modeLabel(int cooks) => switch (cooks) {
    <= 1 => '单人多菜并行',
    2 => '双人协同',
    3 => '三人协同',
    _ => '$cooks 人协同',
  };

  static String summaryNames(List<CookMember> selected) {
    if (selected.isEmpty) return '我';
    if (selected.length <= 3) {
      return selected.map((m) => m.name).join('、');
    }
    return '${selected.take(2).map((m) => m.name).join('、')} 等 ${selected.length} 人';
  }

  /// 清理或重新平衡旧的自主分工映射（防止已删除人员或已移除菜品残留无效分工）。
  /// 当传入 [previousCrew] 与 [nextCrew] 时，会严格按稳定 `CookMember.id` 迁移负责人通道，
  /// 确保同名、改名、删人或调序后都不会产生身份错位。
  static Map<String, int> reconcileDishOwners({
    required Map<String, int> previousOwners,
    required List<Dish> menu,
    required int cookCount,
    List<CookMember>? previousCrew,
    List<CookMember>? nextCrew,
    bool autoFillMissing = false,
  }) {
    if (cookCount < 2 || menu.isEmpty) return const {};
    final dishIds = menu.map((d) => d.id).toSet();
    final Map<int, int>? laneRemap =
        previousCrew != null && nextCrew != null
            ? () {
                final nextIndexById = <String, int>{
                  for (var i = 0; i < nextCrew.length; i++)
                    nextCrew[i].id: i + 1,
                };
                final map = <int, int>{};
                for (var i = 0; i < previousCrew.length; i++) {
                  final nextLane = nextIndexById[previousCrew[i].id];
                  if (nextLane != null && nextLane <= cookCount) {
                    map[i + 1] = nextLane;
                  }
                }
                return map;
              }()
            : null;

    final valid = <String, int>{};
    for (final entry in previousOwners.entries) {
      if (!dishIds.contains(entry.key)) continue;
      final mappedLane = laneRemap != null
          ? laneRemap[entry.value]
          : (entry.value >= 1 && entry.value <= cookCount ? entry.value : null);
      if (mappedLane != null && mappedLane >= 1 && mappedLane <= cookCount) {
        valid[entry.key] = mappedLane;
      }
    }
    if (!autoFillMissing) return valid;
    // 为缺失负责人的菜按动手时长均衡分配给当前人数
    final loads = {for (var i = 1; i <= cookCount; i++) i: 0};
    int activeMinutes(Dish d) => d.steps
        .where((s) => s.needs.contains('cook'))
        .fold<int>(0, (sum, s) => sum + s.minutes);
    for (final d in menu) {
      final side = valid[d.id];
      if (side != null) loads[side] = loads[side]! + activeMinutes(d);
    }
    final unassigned = menu.where((d) => !valid.containsKey(d.id)).toList()
      ..sort((a, b) => activeMinutes(b).compareTo(activeMinutes(a)));
    for (final dish in unassigned) {
      var best = 1;
      for (var side = 2; side <= cookCount; side++) {
        if (loads[side]! < loads[best]!) best = side;
      }
      valid[dish.id] = best;
      loads[best] = loads[best]! + activeMinutes(dish);
    }
    return valid;
  }
}

/// 统一备餐人员圆形身份徽章（原创暖色渐变 + 姓名首字）
class CookAvatarBadge extends StatelessWidget {
  const CookAvatarBadge({
    super.key,
    required this.member,
    this.size = 38,
    this.selected = false,
  });

  final CookMember member;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final colors =
        crewAvatarPalettes[member.colorIndex.abs() % crewAvatarPalettes.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(
          color: selected
              ? p.accent
              : Colors.white.withValues(alpha: p.isDark ? 0.25 : 0.85),
          width: selected ? 2.0 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: p.isDark ? 0.28 : 0.18),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        member.initial,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          height: 1.0,
        ),
      ),
    );
  }
}
