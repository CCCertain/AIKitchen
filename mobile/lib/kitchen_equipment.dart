import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart' show kitchenAppliances;
import 'serving_plan.dart'
    show CookSkills, cookSkillKindNames, cookSkillTiers, cookSkillsFromTiers;

enum KitchenStove {
  gas('燃气灶'),
  induction('电磁灶');

  const KitchenStove(this.label);
  final String label;
}

enum KitchenTableware {
  porcelain('白瓷'),
  celadon('青瓷'),
  wood('木质');

  const KitchenTableware(this.label);
  final String label;
}

class KitchenEquipment {
  const KitchenEquipment({
    this.cooks = 1,
    this.burners = 1,
    this.wok = true,
    this.wokCount = 1,
    this.steamer = true,
    this.steamerCount = 1,
    this.riceCooker = true,
    this.riceCookerCount = 1,
    this.oven = false,
    this.ovenCount = 1,
    this.microwave = false,
    this.microwaveCount = 1,
    this.stove = KitchenStove.gas,
    this.tableware = KitchenTableware.porcelain,
    this.cookTiers = const {},
  });

  factory KitchenEquipment.saved() {
    final data = kitchen.object('equipment');
    int count(String key) => ((data[key] as int?) ?? 1).clamp(1, 4);
    return KitchenEquipment(
      cooks: data['cooks'] as int? ?? 1,
      burners: data['burners'] as int? ?? 1,
      wok: data['wok'] as bool? ?? true,
      wokCount: count('wok_count'),
      steamer: data['steamer'] as bool? ?? true,
      steamerCount: count('steamer_count'),
      riceCooker: data['rice_cooker'] as bool? ?? true,
      riceCookerCount: count('rice_cooker_count'),
      oven: data['oven'] as bool? ?? false,
      ovenCount: count('oven_count'),
      microwave: data['microwave'] as bool? ?? false,
      microwaveCount: count('microwave_count'),
      stove:
          KitchenStove.values
              .where((style) => style.name == data['stove'])
              .firstOrNull ??
          KitchenStove.gas,
      tableware:
          KitchenTableware.values
              .where((style) => style.name == data['tableware'])
              .firstOrNull ??
          KitchenTableware.porcelain,
      cookTiers: _readTiers(data['cook_tiers']),
    );
  }

  static Map<String, Map<String, String>> _readTiers(Object? raw) {
    if (raw is! Map) return const {};
    final tiers = <String, Map<String, String>>{};
    for (final entry in raw.entries) {
      if (entry.key is! String || entry.value is! Map) continue;
      final profile = <String, String>{};
      for (final skill in (entry.value as Map).entries) {
        if (skill.key is String && skill.value is String) {
          profile[skill.key as String] = skill.value as String;
        }
      }
      if (profile.isNotEmpty) tiers[entry.key as String] = profile;
    }
    return tiers;
  }

  final int cooks;
  final int burners;
  final bool wok;
  final int wokCount;
  final bool steamer;
  final int steamerCount;
  final bool riceCooker;
  final int riceCookerCount;
  final bool oven;
  final int ovenCount;
  final bool microwave;
  final int microwaveCount;
  final KitchenStove stove;
  final KitchenTableware tableware;

  /// 每个备餐人在各类工序上的档位（擅长 / 一般 / 生疏）。空表表示不区分。
  final Map<String, Map<String, String>> cookTiers;

  /// 传给排程内核的技能系数表；全是「一般」时为空表，行为与没有技能时一致。
  CookSkills get cookSkills => cookSkillsFromTiers(cookTiers);

  KitchenEquipment withTier(String cook, String kind, String tier) {
    final next = {...cookTiers};
    final profile = {...?next[cook]};
    if (tier == '一般') {
      profile.remove(kind);
    } else {
      profile[kind] = tier;
    }
    if (profile.isEmpty) {
      next.remove(cook);
    } else {
      next[cook] = profile;
    }
    return copyWith(cookTiers: next);
  }

  /// 传给排程内核的厨具数量表；开关关闭时对应数量会被内核当作 0。
  Map<String, int> get toolQuantities => {
    'wok': wokCount,
    'steamer': steamerCount,
    'rice_cooker': riceCookerCount,
    'oven': ovenCount,
    'microwave': microwaveCount,
  };

  Map<String, List<String>> get appliances => kitchenAppliances(
    burners: burners,
    wok: wok,
    steamer: steamer,
    riceCooker: riceCooker,
    oven: oven,
    microwave: microwave,
    quantities: toolQuantities,
  );

  Map<String, Object> toJson() => {
    'cooks': cooks,
    'burners': burners,
    'wok': wok,
    'wok_count': wokCount,
    'steamer': steamer,
    'steamer_count': steamerCount,
    'rice_cooker': riceCooker,
    'rice_cooker_count': riceCookerCount,
    'oven': oven,
    'oven_count': ovenCount,
    'microwave': microwave,
    'microwave_count': microwaveCount,
    'stove': stove.name,
    'tableware': tableware.name,
    'cook_tiers': cookTiers,
  };

  KitchenEquipment copyWith({
    int? cooks,
    int? burners,
    bool? wok,
    int? wokCount,
    bool? steamer,
    int? steamerCount,
    bool? riceCooker,
    int? riceCookerCount,
    bool? oven,
    int? ovenCount,
    bool? microwave,
    int? microwaveCount,
    KitchenStove? stove,
    KitchenTableware? tableware,
    Map<String, Map<String, String>>? cookTiers,
  }) => KitchenEquipment(
    cooks: cooks ?? this.cooks,
    burners: burners ?? this.burners,
    wok: wok ?? this.wok,
    wokCount: wokCount ?? this.wokCount,
    steamer: steamer ?? this.steamer,
    steamerCount: steamerCount ?? this.steamerCount,
    riceCooker: riceCooker ?? this.riceCooker,
    riceCookerCount: riceCookerCount ?? this.riceCookerCount,
    oven: oven ?? this.oven,
    ovenCount: ovenCount ?? this.ovenCount,
    microwave: microwave ?? this.microwave,
    microwaveCount: microwaveCount ?? this.microwaveCount,
    stove: stove ?? this.stove,
    tableware: tableware ?? this.tableware,
    cookTiers: cookTiers ?? this.cookTiers,
  );
}

/// 当前厨房配置里的技能系数表，供没有直接持有 [KitchenEquipment] 的页面使用
/// （排程页、开始做饭入口等）。配置未加载时返回空表，排程行为不变。
CookSkills savedCookSkills() => KitchenEquipment.saved().cookSkills;

class KitchenEquipmentFields extends StatelessWidget {
  const KitchenEquipmentFields({
    super.key,
    required this.value,
    required this.onChange,
  });
  final KitchenEquipment value;
  final ValueChanged<KitchenEquipment> onChange;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Count(
            label: '下厨人数',
            value: value.cooks,
            min: 1,
            onChange: (cooks) => onChange(value.copyWith(cooks: cooks)),
          ),
          _Count(
            label: '灶口数量',
            value: value.burners,
            min: 0,
            onChange: (burners) => onChange(value.copyWith(burners: burners)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('炒锅'),
            value: value.wok,
            onChanged: (wok) => onChange(value.copyWith(wok: wok)),
          ),
          if (value.wok)
            _Count(
              label: '炒锅数量',
              value: value.wokCount,
              min: 1,
              max: 4,
              onChange: (wokCount) =>
                  onChange(value.copyWith(wokCount: wokCount)),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('蒸锅'),
            value: value.steamer,
            onChanged: (steamer) => onChange(value.copyWith(steamer: steamer)),
          ),
          if (value.steamer)
            _Count(
              label: '蒸锅数量',
              value: value.steamerCount,
              min: 1,
              max: 4,
              onChange: (steamerCount) =>
                  onChange(value.copyWith(steamerCount: steamerCount)),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('电饭锅'),
            value: value.riceCooker,
            onChanged: (riceCooker) =>
                onChange(value.copyWith(riceCooker: riceCooker)),
          ),
          if (value.riceCooker)
            _Count(
              label: '电饭锅数量',
              value: value.riceCookerCount,
              min: 1,
              max: 4,
              onChange: (riceCookerCount) =>
                  onChange(value.copyWith(riceCookerCount: riceCookerCount)),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('烤箱'),
            value: value.oven,
            onChanged: (oven) => onChange(value.copyWith(oven: oven)),
          ),
          if (value.oven)
            _Count(
              label: '烤箱数量',
              value: value.ovenCount,
              min: 1,
              max: 4,
              onChange: (ovenCount) =>
                  onChange(value.copyWith(ovenCount: ovenCount)),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('微波炉'),
            value: value.microwave,
            onChanged: (microwave) =>
                onChange(value.copyWith(microwave: microwave)),
          ),
          if (value.microwave)
            _Count(
              label: '微波炉数量',
              value: value.microwaveCount,
              min: 1,
              max: 4,
              onChange: (microwaveCount) =>
                  onChange(value.copyWith(microwaveCount: microwaveCount)),
            ),
          // 一个人下厨时没有「谁更拿手」可言，技能设置只在多人时才出现。
          if (value.cooks >= 2) ...[
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('备餐人专长'),
              subtitle: const Text('谁更拿手？默认全部「一般」，排程不做区分'),
              children: [
                for (var index = 1; index <= value.cooks; index++)
                  _CookTierRow(
                    cook: '备餐人 $index',
                    tiers: value.cookTiers['备餐人 $index'] ?? const {},
                    onChange: (kind, tier) =>
                        onChange(value.withTier('备餐人 $index', kind, tier)),
                  ),
              ],
            ),
          ],
        ],
      );
      if (!constraints.hasBoundedHeight) return content;
      return SingleChildScrollView(child: content);
    },
  );
}

class _CookTierRow extends StatelessWidget {
  const _CookTierRow({
    required this.cook,
    required this.tiers,
    required this.onChange,
  });

  final String cook;
  final Map<String, String> tiers;
  final void Function(String kind, String tier) onChange;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(cook, style: Theme.of(context).textTheme.titleSmall),
        for (final kind in cookSkillKindNames.entries)
          Row(
            children: [
              Expanded(child: Text(kind.value)),
              for (final tier in cookSkillTiers.keys)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: ChoiceChip(
                    label: Text(tier),
                    selected: (tiers[kind.key] ?? '一般') == tier,
                    onSelected: (_) => onChange(kind.key, tier),
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}

class _Count extends StatelessWidget {
  const _Count({
    required this.label,
    required this.value,
    required this.min,
    this.max = 3,
    required this.onChange,
  });
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        tooltip: '减少$label',
        onPressed: value <= min ? null : () => onChange(value - 1),
        icon: const Icon(Icons.remove_circle_outline),
      ),
      Text('$value'),
      IconButton(
        tooltip: '增加$label',
        onPressed: value >= max ? null : () => onChange(value + 1),
        icon: const Icon(Icons.add_circle_outline),
      ),
    ],
  );
}
