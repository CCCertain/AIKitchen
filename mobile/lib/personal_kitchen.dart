import 'package:material_ui/material_ui.dart';

import 'cooking_session.dart';
import 'kitchen_equipment.dart';
import 'kitchen_scene.dart';
import 'kitchen_store.dart';

class PersonalKitchenPage extends StatefulWidget {
  const PersonalKitchenPage({super.key});

  @override
  State<PersonalKitchenPage> createState() => _PersonalKitchenPageState();
}

class _PersonalKitchenPageState extends State<PersonalKitchenPage> {
  KitchenEquipment? _equipment;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    kitchen.load().then((_) {
      if (mounted) setState(() => _equipment = KitchenEquipment.saved());
    });
  }

  Future<void> _save(KitchenEquipment equipment) async {
    setState(() => _saving = true);
    try {
      await kitchen.put('equipment', equipment.toJson());
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('厨房配置已保存')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('厨房配置未能保存，请重试')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final equipment = _equipment;
    if (equipment == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        KitchenScene(
          stations: [
            const KitchenStation(preparationStation, 'prep', StationUse.idle),
            for (final entry in equipment.appliances.entries)
              for (final lane in entry.value)
                KitchenStation(lane, entry.key, StationUse.idle),
            const KitchenStation(platingStation, 'plate', StationUse.idle),
          ],
          equipment: equipment,
        ),
        ListenableBuilder(
          listenable: kitchen,
          builder: (context, _) => kitchen.object('active_meal').isEmpty
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => openCooking(context, useKitchenView: true),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('在 3D 厨房继续做饭'),
                  ),
                ),
        ),
        const SizedBox(height: 14),
        Text('餐具样式', style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 8,
          children: [
            for (final style in KitchenTableware.values)
              ChoiceChip(
                label: Text(style.label),
                selected: equipment.tableware == style,
                onSelected: _saving
                    ? null
                    : (_) => setState(() {
                        _equipment = equipment.copyWith(tableware: style);
                      }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('厨灶配置', style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 8,
          children: [
            for (final style in KitchenStove.values)
              ChoiceChip(
                label: Text(style.label),
                selected: equipment.stove == style,
                onSelected: _saving
                    ? null
                    : (_) => setState(() {
                        _equipment = equipment.copyWith(stove: style);
                      }),
              ),
          ],
        ),
        IgnorePointer(
          ignoring: _saving,
          child: KitchenEquipmentFields(
            value: equipment,
            onChange: (value) => setState(() => _equipment = value),
          ),
        ),
        const SizedBox(height: 12),
        const Text('已保存的厨具数量和下厨人数将用于新的整桌排程。'),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _saving ? null : () => _save(equipment),
          child: Text(_saving ? '正在保存…' : '保存厨房配置'),
        ),
      ],
    );
  }
}
