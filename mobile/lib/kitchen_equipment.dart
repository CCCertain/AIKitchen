import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart' show kitchenAppliances;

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
    this.steamer = true,
    this.riceCooker = true,
    this.oven = false,
    this.microwave = false,
    this.stove = KitchenStove.gas,
    this.tableware = KitchenTableware.porcelain,
  });

  factory KitchenEquipment.saved() {
    final data = kitchen.object('equipment');
    return KitchenEquipment(
      cooks: data['cooks'] as int? ?? 1,
      burners: data['burners'] as int? ?? 1,
      wok: data['wok'] as bool? ?? true,
      steamer: data['steamer'] as bool? ?? true,
      riceCooker: data['rice_cooker'] as bool? ?? true,
      oven: data['oven'] as bool? ?? false,
      microwave: data['microwave'] as bool? ?? false,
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
    );
  }

  final int cooks;
  final int burners;
  final bool wok;
  final bool steamer;
  final bool riceCooker;
  final bool oven;
  final bool microwave;
  final KitchenStove stove;
  final KitchenTableware tableware;

  Map<String, List<String>> get appliances => kitchenAppliances(
    burners: burners,
    wok: wok,
    steamer: steamer,
    riceCooker: riceCooker,
    oven: oven,
    microwave: microwave,
  );

  Map<String, Object> toJson() => {
    'cooks': cooks,
    'burners': burners,
    'wok': wok,
    'steamer': steamer,
    'rice_cooker': riceCooker,
    'oven': oven,
    'microwave': microwave,
    'stove': stove.name,
    'tableware': tableware.name,
  };

  KitchenEquipment copyWith({
    int? cooks,
    int? burners,
    bool? wok,
    bool? steamer,
    bool? riceCooker,
    bool? oven,
    bool? microwave,
    KitchenStove? stove,
    KitchenTableware? tableware,
  }) => KitchenEquipment(
    cooks: cooks ?? this.cooks,
    burners: burners ?? this.burners,
    wok: wok ?? this.wok,
    steamer: steamer ?? this.steamer,
    riceCooker: riceCooker ?? this.riceCooker,
    oven: oven ?? this.oven,
    microwave: microwave ?? this.microwave,
    stove: stove ?? this.stove,
    tableware: tableware ?? this.tableware,
  );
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
  Widget build(BuildContext context) => Column(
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
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('蒸锅'),
        value: value.steamer,
        onChanged: (steamer) => onChange(value.copyWith(steamer: steamer)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('电饭锅'),
        value: value.riceCooker,
        onChanged: (riceCooker) =>
            onChange(value.copyWith(riceCooker: riceCooker)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('烤箱'),
        value: value.oven,
        onChanged: (oven) => onChange(value.copyWith(oven: oven)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('微波炉'),
        value: value.microwave,
        onChanged: (microwave) =>
            onChange(value.copyWith(microwave: microwave)),
      ),
    ],
  );
}

class _Count extends StatelessWidget {
  const _Count({
    required this.label,
    required this.value,
    required this.min,
    required this.onChange,
  });
  final String label;
  final int value;
  final int min;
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
        onPressed: value >= 3 ? null : () => onChange(value + 1),
        icon: const Icon(Icons.add_circle_outline),
      ),
    ],
  );
}
