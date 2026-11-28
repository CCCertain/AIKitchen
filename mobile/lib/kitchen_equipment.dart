import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';

class KitchenEquipment {
  const KitchenEquipment({
    this.cooks = 1,
    this.burners = 1,
    this.wok = true,
    this.steamer = true,
    this.riceCooker = true,
  });

  factory KitchenEquipment.saved() {
    final data = kitchen.object('equipment');
    return KitchenEquipment(
      cooks: data['cooks'] as int? ?? 1,
      burners: data['burners'] as int? ?? 1,
      wok: data['wok'] as bool? ?? true,
      steamer: data['steamer'] as bool? ?? true,
      riceCooker: data['rice_cooker'] as bool? ?? true,
    );
  }

  final int cooks;
  final int burners;
  final bool wok;
  final bool steamer;
  final bool riceCooker;

  KitchenEquipment copyWith({
    int? cooks,
    int? burners,
    bool? wok,
    bool? steamer,
    bool? riceCooker,
  }) => KitchenEquipment(
    cooks: cooks ?? this.cooks,
    burners: burners ?? this.burners,
    wok: wok ?? this.wok,
    steamer: steamer ?? this.steamer,
    riceCooker: riceCooker ?? this.riceCooker,
  );

  Future<void> save() => kitchen.put('equipment', {
    'cooks': cooks,
    'burners': burners,
    'wok': wok,
    'steamer': steamer,
    'rice_cooker': riceCooker,
  });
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

class KitchenEquipmentPage extends StatefulWidget {
  const KitchenEquipmentPage({super.key});

  @override
  State<KitchenEquipmentPage> createState() => _KitchenEquipmentPageState();
}

class _KitchenEquipmentPageState extends State<KitchenEquipmentPage> {
  var _equipment = KitchenEquipment.saved();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('定制厨具')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('保存你家常用的厨具和灶口，以后安排做饭时会自动带入。'),
        const SizedBox(height: 16),
        KitchenEquipmentFields(
          value: _equipment,
          onChange: (value) => setState(() => _equipment = value),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () async {
            await _equipment.save();
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('保存厨具'),
        ),
      ],
    ),
  );
}
