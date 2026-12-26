import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart' show kitchenAppliances;
import 'serving_plan.dart'
    show CookSkills, cookSkillKindNames, cookSkillTiers, cookSkillsFromTiers;
import 'wechef_liquid_glass.dart';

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

enum KitchenSkin {
  creamOak(
    '奶油原木',
    '暖奶白与蜜糖橡木，日照光影温柔自然',
    Color(0xFFF3ECE1),
    Color(0xFFC99B6D),
    Color(0xFFB44932),
  ),
  mistBlue(
    '雾蓝清新',
    '雾霾蓝格栅搭配绿植，明亮清新家居氛围',
    Color(0xFF9BB6C7),
    Color(0xFFD9B082),
    Color(0xFFC84B31),
  ),
  walnutNight(
    '胡桃木暗夜',
    '深邃胡桃木与暖琥珀灯带，沉浸夜厨质感',
    Color(0xFF4A3224),
    Color(0xFFC4B6A4),
    Color(0xFFE08B55),
  );

  const KitchenSkin(
    this.label,
    this.subtitle,
    this.primarySwatch,
    this.secondarySwatch,
    this.accentSwatch,
  );
  final String label;
  final String subtitle;
  final Color primarySwatch;
  final Color secondarySwatch;
  final Color accentSwatch;
}

// Only explicit kitchen counts override the saved defaults. Diners, servings
// and dish counts never imply a number of cooks.
({int? cooks, int? burners, int? woks}) kitchenCounts(String text) {
  final input = text.replaceAll(RegExp(r'\s+'), '').replaceAll('两', '二');
  const digit = r'(?<![\d零一二三四五六七八九十])([0-9零一二三四五六七八])';
  int? count(String prefix, String suffix, int min, int max) {
    final pattern = RegExp('$prefix$digit$suffix');
    final match = pattern.allMatches(input).lastOrNull;
    if (match == null) return null;
    final value = int.tryParse(match[1]!) ?? '零一二三四五六七八'.indexOf(match[1]!);
    return value >= min && value <= max ? value : null;
  }

  const action = r'(?:下厨|做饭|掌勺|做菜|备餐)';
  return (
    cooks:
        count('', r'(?:个?人|位)(?:可以|能够|可|能|一起|同时|来|负责){0,3}' + action, 1, 8) ??
        count(
          action + r'(?:人数|人手)?(?:为|有|共|是|[:：])?',
          r'(?:个?人|位)(?!份|吃|用餐)',
          1,
          8,
        ) ??
        count('', r'(?:名|个|位)?(?:厨师|备餐人)', 1, 8),
    burners:
        count('', r'(?:个|台|口)?(?:灶台|灶口|炉灶|灶眼|灶)', 0, 4) ??
        count(
          r'(?:灶台|灶口|炉灶|灶眼)(?:数量)?(?:为|有|共|是|[:：])?',
          r'(?:个|台|口|(?=$|[，,、。]))',
          0,
          4,
        ),
    woks:
        count('', r'(?:个|把|口|只)?炒锅', 0, 4) ??
        count(r'炒锅(?:数量)?(?:为|有|共|是|[:：])?', r'(?:个|把|口|只|(?=$|[，,、。]))', 0, 4),
  );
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
    this.skin = KitchenSkin.creamOak,
    this.cookTiers = const {},
  });

  factory KitchenEquipment.saved() =>
      KitchenEquipment.fromJson(kitchen.object('equipment'));

  factory KitchenEquipment.fromJson(Map<String, dynamic> data) {
    int count(String key) => ((data[key] as int?) ?? 1).clamp(1, 4);
    return KitchenEquipment(
      cooks: ((data['cooks'] as int?) ?? 1).clamp(1, 8),
      burners: ((data['burners'] as int?) ?? 1).clamp(0, 4),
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
      skin:
          KitchenSkin.values
              .where((style) => style.name == data['skin'])
              .firstOrNull ??
          KitchenSkin.creamOak,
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
  final KitchenSkin skin;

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

  /// 当前已启用、可摆上灶口的锅具总数（炒锅 + 蒸锅）。
  int get stovetopPotCount => (wok ? wokCount : 0) + (steamer ? steamerCount : 0);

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
    'skin': skin.name,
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
    KitchenSkin? skin,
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
    skin: skin ?? this.skin,
    cookTiers: cookTiers ?? this.cookTiers,
  );
}

/// 当前厨房配置里的技能系数表，供没有直接持有 [KitchenEquipment] 的页面使用
/// （排程页、开始做饭入口等）。配置未加载时返回空表，排程行为不变。
CookSkills savedCookSkills() => KitchenEquipment.saved().cookSkills;

/// 草稿态灶口与锅具智能联动控制器。
///
/// 仅在个人厨房配置草稿中生效，保存前不会写入持久化存储，也不会修改正在进行中的烹饪会话。
class KitchenEquipmentDraft {
  const KitchenEquipmentDraft(
    this.equipment, {
    this.autoAddedWoks = 0,
    this.autoEnabledWok = false,
    this.manualCookwareTouched = false,
    this.lastAutoAddedNotice,
  });

  final KitchenEquipment equipment;
  final int autoAddedWoks;
  final bool autoEnabledWok;
  final bool manualCookwareTouched;
  final String? lastAutoAddedNotice;

  bool get canUndoAutoAddedWok => autoAddedWoks > 0;

  KitchenEquipmentDraft apply(KitchenEquipment next) {
    final current = equipment;
    if (next.burners != current.burners) {
      return _applyBurnerChange(next.burners.clamp(0, 3));
    }
    final cookwareChanged =
        next.wok != current.wok ||
        next.wokCount != current.wokCount ||
        next.steamer != current.steamer ||
        next.steamerCount != current.steamerCount;
    if (cookwareChanged) {
      return KitchenEquipmentDraft(
        next,
        autoAddedWoks: 0,
        autoEnabledWok: false,
        manualCookwareTouched: true,
        lastAutoAddedNotice: null,
      );
    }
    return KitchenEquipmentDraft(
      next,
      autoAddedWoks: autoAddedWoks,
      autoEnabledWok: autoEnabledWok,
      manualCookwareTouched: manualCookwareTouched,
      lastAutoAddedNotice: lastAutoAddedNotice,
    );
  }

  KitchenEquipmentDraft _applyBurnerChange(int targetBurners) {
    final current = equipment;
    var next = current.copyWith(burners: targetBurners);
    var added = autoAddedWoks;
    var enabledWok = autoEnabledWok;
    String? notice;

    if (targetBurners > current.burners) {
      if (!manualCookwareTouched) {
        final shortfall = targetBurners - next.stovetopPotCount;
        if (shortfall > 0) {
          var remaining = shortfall;
          if (!next.wok) {
            next = next.copyWith(wok: true, wokCount: 1);
            enabledWok = true;
            added += 1;
            remaining -= 1;
          }
          if (remaining > 0 && next.wokCount < 4) {
            final addNow = remaining.clamp(0, 4 - next.wokCount);
            next = next.copyWith(wokCount: next.wokCount + addNow);
            added += addNow;
          }
          if (added > autoAddedWoks) {
            notice = '已自动补配炒锅（草稿）';
          }
        }
      }
    } else if (targetBurners < current.burners) {
      final decrease = current.burners - targetBurners;
      final retract = decrease.clamp(0, added);
      if (retract > 0) {
        added -= retract;
        if (added == 0 && enabledWok && next.wokCount <= retract) {
          next = next.copyWith(wok: false, wokCount: 1);
          enabledWok = false;
        } else {
          final nextWokCount = (next.wokCount - retract).clamp(1, 4);
          next = next.copyWith(wokCount: nextWokCount);
        }
      }
      if (added > 0) {
        notice = lastAutoAddedNotice;
      }
    }

    return KitchenEquipmentDraft(
      next,
      autoAddedWoks: added,
      autoEnabledWok: enabledWok,
      manualCookwareTouched: manualCookwareTouched,
      lastAutoAddedNotice: notice,
    );
  }

  KitchenEquipmentDraft undoAutoAddedWoks() {
    if (autoAddedWoks <= 0) return this;
    final next = autoEnabledWok && equipment.wokCount <= autoAddedWoks
        ? equipment.copyWith(wok: false, wokCount: 1)
        : equipment.copyWith(
            wokCount: (equipment.wokCount - autoAddedWoks).clamp(1, 4),
          );
    return KitchenEquipmentDraft(
      next,
      autoAddedWoks: 0,
      autoEnabledWok: false,
      manualCookwareTouched: true,
      lastAutoAddedNotice: null,
    );
  }

  KitchenEquipmentDraft savedBaseline() => KitchenEquipmentDraft(equipment);
}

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
            max: 8,
            min: 1,
            onChange: (cooks) => onChange(value.copyWith(cooks: cooks)),
          ),
          _Count(
            label: '灶口数量',
            value: value.burners,
            max: 4,
            min: 0,
            onChange: (burners) => onChange(value.copyWith(burners: burners)),
          ),
          WcLiquidSwitchTile(
            title: '炒锅',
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
          WcLiquidSwitchTile(
            title: '蒸锅',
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
          WcLiquidSwitchTile(
            title: '电饭锅',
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
          WcLiquidSwitchTile(
            title: '烤箱',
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
          WcLiquidSwitchTile(
            title: '微波炉',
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
