import 'package:material_ui/material_ui.dart';

import 'cooking_session.dart';
import 'kitchen_equipment.dart';
import 'kitchen_scene.dart';
import 'kitchen_store.dart';
import 'wechef_theme.dart';

class PersonalKitchenPage extends StatefulWidget {
  const PersonalKitchenPage({super.key});

  @override
  State<PersonalKitchenPage> createState() => _PersonalKitchenPageState();
}

class _PersonalKitchenPageState extends State<PersonalKitchenPage> {
  KitchenEquipmentDraft? _draft;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    kitchen.load().then((_) {
      if (mounted) {
        setState(() => _draft = KitchenEquipmentDraft(KitchenEquipment.saved()));
      }
    });
  }

  void _updateEquipment(KitchenEquipment next) {
    final current = _draft;
    if (current == null) return;
    setState(() => _draft = current.apply(next));
  }

  Future<void> _save(KitchenEquipment equipment) async {
    setState(() => _saving = true);
    try {
      await kitchen.put('equipment', equipment.toJson());
      if (mounted) {
        setState(() => _draft = _draft?.savedBaseline());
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
    final draft = _draft;
    if (draft == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final equipment = draft.equipment;
    final saved = KitchenEquipment.saved();
    final hasUnsaved = equipment.toJson().toString() != saved.toJson().toString();
    final p = WcPalette.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 148 + bottomSafe),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: WcTag(
                hasUnsaved ? '未保存' : '已同步',
                positive: !hasUnsaved,
                tone: hasUnsaved ? p.brass : p.success,
              ),
            ),
          ),
          KitchenScene(
            stations: [
              const KitchenStation(preparationStation, 'prep', StationUse.idle),
              for (final entry in equipment.appliances.entries)
                for (final lane in entry.value)
                  KitchenStation(lane, entry.key, StationUse.idle),
              const KitchenStation(platingStation, 'plate', StationUse.idle),
            ],
            equipment: equipment,
            onSkinChanged: _saving
                ? null
                : (skin) => _updateEquipment(equipment.copyWith(skin: skin)),
          ),
          ListenableBuilder(
            listenable: kitchen,
            builder: (context, _) => kitchen.object('active_meal').isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            openCooking(context, useKitchenView: true),
                        icon: const Icon(Icons.play_arrow_rounded, size: 19),
                        label: const Text('在 3D 厨房继续做饭'),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 20),
          const WcSectionTitle('厨房视觉风格'),
          Row(
            children: [
              for (final (index, skin) in KitchenSkin.values.indexed)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: index == KitchenSkin.values.length - 1 ? 0 : 10,
                    ),
                    child: _SkinChoiceCard(
                      skin: skin,
                      selected: equipment.skin == skin,
                      onTap: _saving
                          ? null
                          : () => _updateEquipment(
                              equipment.copyWith(skin: skin),
                            ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          WcCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '餐具样式',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final style in KitchenTableware.values)
                      ChoiceChip(
                        label: Text(style.label),
                        selected: equipment.tableware == style,
                        onSelected: _saving
                            ? null
                            : (_) => _updateEquipment(
                                equipment.copyWith(tableware: style),
                              ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: p.line),
                ),
                Text(
                  '厨灶配置',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final style in KitchenStove.values)
                      ChoiceChip(
                        label: Text(style.label),
                        selected: equipment.stove == style,
                        onSelected: _saving
                            ? null
                            : (_) => _updateEquipment(
                                equipment.copyWith(stove: style),
                              ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (draft.canUndoAutoAddedWok && draft.lastAutoAddedNotice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                key: const ValueKey('auto-wok-banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.brass.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        draft.lastAutoAddedNotice!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(
                              () => _draft = draft.undoAutoAddedWoks(),
                            ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('撤回'),
                    ),
                  ],
                ),
              ),
            ),
          WcCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: IgnorePointer(
              ignoring: _saving,
              child: KitchenEquipmentFields(
                value: equipment,
                onChange: _updateEquipment,
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _saving ? null : () => _save(equipment),
            child: Text(_saving ? '正在保存…' : '保存厨房配置'),
          ),
        ],
      ),
    );
  }
}

class _SkinChoiceCard extends StatelessWidget {
  const _SkinChoiceCard({
    required this.skin,
    required this.selected,
    required this.onTap,
  });

  final KitchenSkin skin;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${skin.label}。${skin.subtitle}',
      child: InkWell(
        key: ValueKey('skin-${skin.name}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: Wc.fast,
          curve: Wc.curve,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? p.accent : p.line,
              width: selected ? 1.8 : 1.0,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: p.accent.withValues(alpha: p.isDark ? 0.22 : 0.14),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : (!p.isDark ? Wc.cardShadow : null),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: SizedBox(
                  height: 50,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [skin.primarySwatch, skin.secondarySwatch],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          height: 6,
                          width: 28,
                          margin: const EdgeInsets.fromLTRB(7, 0, 0, 7),
                          decoration: BoxDecoration(
                            color: skin.accentSwatch,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      if (selected)
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            width: 19,
                            height: 19,
                            decoration: BoxDecoration(
                              color: p.accent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.85),
                                width: 1.2,
                              ),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                skin.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? p.accent : p.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
