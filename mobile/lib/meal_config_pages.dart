import 'package:material_ui/material_ui.dart';

import 'crew_roster.dart';
import 'kitchen_editing.dart';
import 'kitchen_equipment.dart';
import 'kitchen_store.dart';
import 'serving_plan.dart' show cookSkillKindNames, cookSkillTiers;
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

/// ===========================================================================
/// A. 用餐人数与食材配置页（独立二级页面）
/// ===========================================================================
class DinersIngredientsConfig {
  const DinersIngredientsConfig({
    required this.people,
    required this.inventory,
    required this.avoid,
  });

  final int people;
  final String inventory;
  final String avoid;
}

class MealDinersIngredientsPage extends StatefulWidget {
  const MealDinersIngredientsPage({
    super.key,
    required this.initial,
  });

  final DinersIngredientsConfig initial;

  @override
  State<MealDinersIngredientsPage> createState() =>
      _MealDinersIngredientsPageState();
}

class _MealDinersIngredientsPageState extends State<MealDinersIngredientsPage> {
  late int _people = widget.initial.people.clamp(1, 16);
  late final TextEditingController _inventory = TextEditingController(
    text: widget.initial.inventory,
  );
  late final TextEditingController _avoid = TextEditingController(
    text: widget.initial.avoid,
  );

  static const _commonInventory = [
    '鸡蛋',
    '番茄',
    '土豆',
    '牛肉',
    '鸡腿肉',
    '豆腐',
    '青菜',
    '大米',
  ];
  static const _commonAvoid = [
    '不辣',
    '香菜',
    '葱',
    '姜',
    '蒜',
    '花生',
    '海鲜',
  ];

  @override
  void dispose() {
    _inventory.dispose();
    _avoid.dispose();
    super.dispose();
  }

  void _toggleToken(TextEditingController ctrl, String token) {
    final current = ctrl.text
        .split(RegExp(r'[、，,；;\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (current.contains(token)) {
      current.remove(token);
    } else {
      current.add(token);
    }
    ctrl.text = current.join('、');
    setState(() {});
  }

  bool _hasToken(TextEditingController ctrl, String token) => ctrl.text
      .split(RegExp(r'[、，,；;\s]+'))
      .map((e) => e.trim())
      .contains(token);

  void _save() {
    Navigator.of(context).pop(
      DinersIngredientsConfig(
        people: _people,
        inventory: _inventory.text.trim(),
        avoid: _avoid.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text('用餐人数与食材', style: Wc.serifTitle(p.ink, size: 20)),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(18, 8, 18, 28 + bottomSafe),
              children: [
                // 用餐人数模块
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '用餐人数',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '决定食材份量与采购清单，与备餐人数分开设置',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 12,
                                    color: p.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StepperPill(
                            value: _people,
                            min: 1,
                            max: 16,
                            unit: '人',
                            decrementKey: const ValueKey('diners-minus'),
                            incrementKey: const ValueKey('diners-plus'),
                            onChanged: (v) => setState(() => _people = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in const [1, 2, 3, 4, 6])
                            ChoiceChip(
                              label: Text('$preset 人'),
                              selected: _people == preset,
                              showCheckmark: false,
                              onSelected: (_) =>
                                  setState(() => _people = preset),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 已有食材
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '家里已有食材',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '推荐时会优先消耗冰箱现有食材',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          color: p.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('config-inventory-field'),
                        controller: _inventory,
                        cursorHeight: kitchenCaretHeight(context),
                        maxLength: 100,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '例如：西红柿、鸡蛋、大米',
                          counterText: '',
                          suffixIcon: _inventory.text.isNotEmpty
                              ? IconButton(
                                  tooltip: '清空已有食材',
                                  onPressed: () {
                                    _inventory.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final item in _commonInventory)
                            FilterChip(
                              label: Text(item),
                              selected: _hasToken(_inventory, item),
                              showCheckmark: false,
                              onSelected: (_) => _toggleToken(_inventory, item),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 忌口与过敏
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '忌口与排除食材',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '含排除项的菜品会被自动过滤，不影响已有个人口味偏好',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          color: p.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('config-avoid-field'),
                        controller: _avoid,
                        cursorHeight: kitchenCaretHeight(context),
                        maxLength: 80,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '例如：香菜、花生、不辣',
                          counterText: '',
                          suffixIcon: _avoid.text.isNotEmpty
                              ? IconButton(
                                  tooltip: '清空忌口',
                                  onPressed: () {
                                    _avoid.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final item in _commonAvoid)
                            FilterChip(
                              label: Text(item),
                              selected: _hasToken(_avoid, item),
                              showCheckmark: false,
                              onSelected: (_) => _toggleToken(_avoid, item),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: p.glassStrong,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('config-diners-save'),
                    onPressed: _save,
                    child: Text('保存（$_people 人用餐）'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ===========================================================================
/// B. 本餐厨具配置页（独立二级页面，聚焦灶口与锅具电器，不含人员数字加减）
/// ===========================================================================
class MealEquipmentPage extends StatefulWidget {
  const MealEquipmentPage({
    super.key,
    required this.initial,
  });

  final KitchenEquipment initial;

  @override
  State<MealEquipmentPage> createState() => _MealEquipmentPageState();
}

class _MealEquipmentPageState extends State<MealEquipmentPage> {
  late KitchenEquipment _value = widget.initial;

  String _summary() {
    final parts = <String>[
      '${_value.burners} 灶',
      if (_value.wok) '${_value.wokCount} 炒锅',
      if (_value.steamer) '${_value.steamerCount} 蒸锅',
      if (_value.riceCooker) '电饭锅',
      if (_value.oven) '烤箱',
      if (_value.microwave) '微波炉',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text('本餐厨具', style: Wc.serifTitle(p.ink, size: 20)),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: EdgeInsets.fromLTRB(18, 8, 18, 28 + bottomSafe),
              children: [
                // 灶口与明火
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.warmSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.local_fire_department_rounded,
                          color: p.warm,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '可用灶口',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                            Text(
                              '决定同时可开火的锅具数量',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.inkSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _StepperPill(
                        value: _value.burners,
                        min: 0,
                        max: 4,
                        unit: '个',
                        decrementKey: const ValueKey('equip-burners-minus'),
                        incrementKey: const ValueKey('equip-burners-plus'),
                        onChanged: (v) =>
                            setState(() => _value = _value.copyWith(burners: v)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 锅具与电器
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Column(
                    children: [
                      _ApplianceRow(
                        title: '炒锅',
                        subtitle: '用于翻炒、煎、炖煮',
                        enabled: _value.wok,
                        count: _value.wokCount,
                        switchKey: const ValueKey('equip-wok-switch'),
                        onToggle: (v) =>
                            setState(() => _value = _value.copyWith(wok: v)),
                        onCount: (c) =>
                            setState(() => _value = _value.copyWith(wokCount: c)),
                      ),
                      Divider(height: 1, color: p.line),
                      _ApplianceRow(
                        title: '蒸锅',
                        subtitle: '可与炒锅并行蒸制',
                        enabled: _value.steamer,
                        count: _value.steamerCount,
                        switchKey: const ValueKey('equip-steamer-switch'),
                        onToggle: (v) => setState(
                          () => _value = _value.copyWith(steamer: v),
                        ),
                        onCount: (c) => setState(
                          () => _value = _value.copyWith(steamerCount: c),
                        ),
                      ),
                      Divider(height: 1, color: p.line),
                      _ApplianceRow(
                        title: '电饭锅',
                        subtitle: '独立运行不占人手',
                        enabled: _value.riceCooker,
                        count: _value.riceCookerCount,
                        switchKey: const ValueKey('equip-rice-switch'),
                        onToggle: (v) => setState(
                          () => _value = _value.copyWith(riceCooker: v),
                        ),
                        onCount: (c) => setState(
                          () => _value = _value.copyWith(riceCookerCount: c),
                        ),
                      ),
                      Divider(height: 1, color: p.line),
                      _ApplianceRow(
                        title: '烤箱',
                        subtitle: '用于烘烤与焗烤类菜品',
                        enabled: _value.oven,
                        count: _value.ovenCount,
                        switchKey: const ValueKey('equip-oven-switch'),
                        onToggle: (v) =>
                            setState(() => _value = _value.copyWith(oven: v)),
                        onCount: (c) => setState(
                          () => _value = _value.copyWith(ovenCount: c),
                        ),
                      ),
                      Divider(height: 1, color: p.line),
                      _ApplianceRow(
                        title: '微波炉',
                        subtitle: '快捷加热与解冻',
                        enabled: _value.microwave,
                        count: _value.microwaveCount,
                        switchKey: const ValueKey('equip-microwave-switch'),
                        onToggle: (v) => setState(
                          () => _value = _value.copyWith(microwave: v),
                        ),
                        onCount: (c) => setState(
                          () => _value = _value.copyWith(microwaveCount: c),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: p.glassStrong,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('config-equipment-save'),
                    onPressed: () => Navigator.of(context).pop(_value),
                    child: Text('保存（${_summary()}）'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ApplianceRow extends StatelessWidget {
  const _ApplianceRow({
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.count,
    required this.onToggle,
    required this.onCount,
    this.switchKey,
  });

  final String title;
  final String subtitle;
  final bool enabled;
  final int count;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onCount;
  final Key? switchKey;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          WcLiquidSwitchTile(
            key: switchKey,
            title: title,
            subtitle: subtitle,
            value: enabled,
            onChanged: onToggle,
          ),
          if (enabled)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 2),
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  Text(
                    '$title数量',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13,
                      color: p.inkSoft,
                    ),
                  ),
                  const Spacer(),
                  _StepperPill(
                    value: count,
                    min: 1,
                    max: 4,
                    unit: title.endsWith('锅') ? '口' : '台',
                    decrementTooltip: '减少$title数量',
                    incrementTooltip: '增加$title数量',
                    onChanged: onCount,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// ===========================================================================
/// C. 备餐人员选择与管理页（任务 05：常用备餐人）
/// ===========================================================================
class CrewManagementPage extends StatefulWidget {
  const CrewManagementPage({
    super.key,
    required this.initialSelectedIds,
    this.initialMembers = const [],
    this.titleText = '备餐人员',
    this.subtitleText = '决定下厨分工与时间轴排程，不影响食材用餐份量',
    this.confirmPrefix = '确认备餐人',
    this.persistDefaultSelection = true,
  });

  final List<String> initialSelectedIds;

  /// 当餐快照里的成员（可能尚未加入常用名册，例如做饭中途临时加的帮手）。
  /// 仅用于本次展示与选择，不会因此写入全局常用名册。
  final List<CookMember> initialMembers;

  /// 页面标题与说明文案。做饭中途调整帮手时由调用方换成对应口径。
  final String titleText;
  final String subtitleText;

  /// 底部确认按钮前缀，最终文案为「$confirmPrefix（已选 N 人）」。
  final String confirmPrefix;

  /// 是否在确认时覆盖"下次默认勾选人员"。
  /// 做饭中途临时加帮手不应改变以后每餐的默认人选，因此传 false。
  final bool persistDefaultSelection;

  @override
  State<CrewManagementPage> createState() => _CrewManagementPageState();
}

class _CrewManagementPageState extends State<CrewManagementPage> {
  late List<CookMember> _roster = CrewRoster.savedRoster();

  /// 只存在于当餐快照、尚未进入常用名册的成员。
  late List<CookMember> _sessionMembers = [
    for (final m in widget.initialMembers)
      if (!_roster.any((r) => r.id == m.id)) m,
  ];
  late final List<String> _selectedIds = _resolveInitial();

  List<CookMember> get _allMembers => [..._roster, ..._sessionMembers];

  List<String> _resolveInitial() {
    final valid = _allMembers.map((m) => m.id).toSet();
    final ids = widget.initialSelectedIds.where(valid.contains).toList();
    if (ids.isNotEmpty) return ids;
    return CrewRoster.savedSelectedIds(_roster);
  }

  List<CookMember> get _selectedMembers =>
      CrewRoster.resolveSelected(_selectedIds, _allMembers);

  void _toggleMember(CookMember member) {
    setState(() {
      if (_selectedIds.contains(member.id)) {
        if (_selectedIds.length <= 1) {
          showWcToast(context, '至少保留一位备餐人员');
          return;
        }
        _selectedIds.remove(member.id);
      } else {
        if (_selectedIds.length >= 8) {
          showWcToast(context, '单餐最多支持 8 位备餐人员');
          return;
        }
        _selectedIds.add(member.id);
      }
    });
  }

  Future<void> _addMember() async {
    final created = await _showMemberEditorSheet(
      context,
      colorIndex: _roster.length % crewAvatarPalettes.length,
    );
    if (created == null || !mounted) return;
    final nextRoster = [..._roster, created];
    await CrewRoster.saveRoster(nextRoster);
    if (!mounted) return;
    setState(() {
      _roster = nextRoster;
      if (_selectedIds.length < 8) {
        _selectedIds.add(created.id);
      }
    });
  }

  Future<void> _editMember(CookMember member) async {
    final result = await _showMemberEditorSheet(
      context,
      existing: member,
      colorIndex: member.colorIndex,
    );
    if (result == null || !mounted) return;
    final inRoster = _roster.any((m) => m.id == member.id);
    if (result.id == '__DELETE__') {
      if (member.isSelf) return;
      if (inRoster) {
        final nextRoster = _roster.where((m) => m.id != member.id).toList();
        await CrewRoster.saveRoster(nextRoster);
        if (!mounted) return;
        setState(() {
          _roster = nextRoster;
          _selectedIds.remove(member.id);
          if (_selectedIds.isEmpty && _roster.isNotEmpty) {
            _selectedIds.add(_roster.first.id);
          }
        });
      } else {
        setState(() {
          _sessionMembers =
              _sessionMembers.where((m) => m.id != member.id).toList();
          _selectedIds.remove(member.id);
          if (_selectedIds.isEmpty && _allMembers.isNotEmpty) {
            _selectedIds.add(_allMembers.first.id);
          }
        });
      }
      return;
    }
    if (!inRoster) {
      // 当餐临时成员只更新快照，不写入全局常用名册。
      setState(() {
        _sessionMembers = [
          for (final item in _sessionMembers)
            item.id == member.id ? result : item,
        ];
      });
      return;
    }
    final nextRoster = [
      for (final item in _roster) item.id == member.id ? result : item,
    ];
    await CrewRoster.saveRoster(nextRoster);
    if (!mounted) return;
    setState(() => _roster = nextRoster);
  }

  Future<void> _confirm() async {
    final selected = _selectedMembers;
    await CrewRoster.saveRoster(_roster);
    if (widget.persistDefaultSelection) {
      await CrewRoster.saveSelectedIds(selected.map((m) => m.id).toList());
    }
    if (!mounted) return;
    Navigator.of(context).pop(selected);
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final selected = _selectedMembers;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text(widget.titleText, style: Wc.serifTitle(p.ink, size: 20)),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: EdgeInsets.fromLTRB(18, 6, 18, 28 + bottomSafe),
              children: [
                // 顶部当前本餐参与人总览带
                WcCard(
                  radius: Wc.radiusLg,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '本餐参与 · ${selected.length} 人',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          WcTag(
                            CrewRoster.modeLabel(selected.length),
                            positive: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.subtitleText,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          color: p.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (i, m) in selected.indexed) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.fromLTRB(6, 5, 11, 5),
                                decoration: BoxDecoration(
                                  color: p.subtle,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: p.accent.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CookAvatarBadge(member: m, size: 24),
                                    const SizedBox(width: 7),
                                    Text(
                                      m.name,
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 常用备餐人列表头 + 新增按钮
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '常用备餐人',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Wc.serifTitle(
                          p.ink,
                          size: 18,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      key: const ValueKey('crew-add-member'),
                      onPressed: _addMember,
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                      label: const Text(
                        '添加备餐人',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // 列表项：勾选 + 头像徽章 + 姓名 & 技能 + 右侧铅笔编辑图标
                WcGroup(
                  children: [
                    for (final member in _allMembers)
                      _CrewMemberTile(
                        member: member,
                        selected: _selectedIds.contains(member.id),
                        onToggle: () => _toggleMember(member),
                        onEdit: () => _editMember(member),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '提示：点击姓名右侧的铅笔图标可修改姓名、身份色或设置擅长工序；已保存的常用人下次可直接勾选。',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      height: 1.45,
                      color: p.faint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: p.glassStrong,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('crew-confirm-save'),
                    onPressed: _confirm,
                    child: Text(
                      '${widget.confirmPrefix}（已选 ${selected.length} 人）',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CrewMemberTile extends StatelessWidget {
  const _CrewMemberTile({
    required this.member,
    required this.selected,
    required this.onToggle,
    required this.onEdit,
  });

  final CookMember member;
  final bool selected;
  final VoidCallback onToggle;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return InkWell(
      key: ValueKey('crew-member-${member.id}'),
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: Wc.fast,
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? p.accent : Colors.transparent,
                border: Border.all(
                  color: selected ? p.accent : p.faint,
                  width: 1.6,
                ),
              ),
              child: selected
                  ? Icon(Icons.check_rounded, size: 15, color: p.onAccent)
                  : null,
            ),
            const SizedBox(width: 12),
            CookAvatarBadge(member: member, size: 40, selected: selected),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          member.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                      ),
                      if (member.isSelf) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: p.accentSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '本人',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2.5),
                  Text(
                    member.skillSummary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      color: p.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('crew-edit-${member.id}'),
              tooltip: '编辑${member.name}',
              onPressed: onEdit,
              icon: Icon(
                Icons.edit_outlined,
                size: 19,
                color: p.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<CookMember?> _showMemberEditorSheet(
  BuildContext context, {
  CookMember? existing,
  required int colorIndex,
}) => showModalBottomSheet<CookMember>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _CrewMemberEditorSheet(
    existing: existing,
    initialColor: colorIndex,
  ),
);

class _CrewMemberEditorSheet extends StatefulWidget {
  const _CrewMemberEditorSheet({
    this.existing,
    required this.initialColor,
  });

  final CookMember? existing;
  final int initialColor;

  @override
  State<_CrewMemberEditorSheet> createState() => _CrewMemberEditorSheetState();
}

class _CrewMemberEditorSheetState extends State<_CrewMemberEditorSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late int _color = widget.initialColor;
  late final Map<String, String> _tiers = Map<String, String>.of(
    widget.existing?.skillTiers ?? const {},
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _error = '请输入备餐人姓名或昵称');
      return;
    }
    final member = widget.existing == null
        ? CookMember(
            id: 'cook_${newKitchenId()}',
            name: trimmed,
            colorIndex: _color,
            skillTiers: _tiers,
          )
        : widget.existing!.copyWith(
            name: trimmed,
            colorIndex: _color,
            skillTiers: _tiers,
          );
    Navigator.of(context).pop(member);
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final preview = CookMember(
      id: widget.existing?.id ?? 'preview',
      name: _name.text.trim().isEmpty ? '新' : _name.text.trim(),
      colorIndex: _color,
      isSelf: widget.existing?.isSelf ?? false,
      skillTiers: _tiers,
    );
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      margin: const EdgeInsets.fromLTRB(10, 20, 10, 0),
      decoration: BoxDecoration(
        color: p.isDark ? const Color(0xFF0F1830) : const Color(0xFFFDF8F4),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: p.glassEdge, width: 0.9),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Column(
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      widget.existing == null ? '添加常用备餐人' : '编辑备餐人',
                      style: Wc.serifTitle(p.ink, size: 19),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text('取消', style: TextStyle(color: p.inkSoft)),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      key: const ValueKey('crew-editor-save'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(72, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: _save,
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                20 + bottomInset + bottomSafe,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CookAvatarBadge(member: preview, size: 52, selected: true),
                      const SizedBox(width: 14),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('crew-editor-name'),
                          controller: _name,
                          autofocus: widget.existing == null,
                          maxLength: 16,
                          onChanged: (_) => setState(() => _error = null),
                          decoration: InputDecoration(
                            labelText: '姓名或昵称',
                            hintText: '例如：小陈、妈妈、小王',
                            counterText: '',
                            errorText: _error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '身份色标',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (var i = 0; i < crewAvatarPalettes.length; i++)
                        GestureDetector(
                          onTap: () => setState(() => _color = i),
                          child: Container(
                            width: 38,
                            height: 38,
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _color == i
                                    ? p.accent
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: crewAvatarPalettes[i],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '擅长工序（可选）',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '默认全部「一般」，设置擅长或生疏后智能分工会自动照顾彼此节奏',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      color: p.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final kind in cookSkillKindNames.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              kind.value,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 13.5,
                                color: p.ink,
                              ),
                            ),
                          ),
                          for (final tier in cookSkillTiers.keys)
                            Padding(
                              padding: const EdgeInsets.only(left: 5),
                              child: ChoiceChip(
                                label: Text(
                                  tier,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected: (_tiers[kind.key] ?? '一般') == tier,
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(() {
                                  if (tier == '一般') {
                                    _tiers.remove(kind.key);
                                  } else {
                                    _tiers[kind.key] = tier;
                                  }
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (widget.existing != null && !widget.existing!.isSelf) ...[
                    const SizedBox(height: 12),
                    Divider(height: 1, color: p.line),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const ValueKey('crew-editor-delete'),
                      style: TextButton.styleFrom(foregroundColor: p.danger),
                      onPressed: () => Navigator.of(context).pop(
                        const CookMember(id: '__DELETE__', name: ''),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('从常用备餐人中删除'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepperPill extends StatelessWidget {
  const _StepperPill({
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onChanged,
    this.decrementKey,
    this.incrementKey,
    this.decrementTooltip,
    this.incrementTooltip,
  });

  final int value;
  final int min;
  final int max;
  final String unit;
  final ValueChanged<int> onChanged;
  final Key? decrementKey;
  final Key? incrementKey;
  final String? decrementTooltip;
  final String? incrementTooltip;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.subtle,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: decrementKey,
            tooltip: decrementTooltip ?? '减少',
            visualDensity: VisualDensity.compact,
            onPressed: value <= min ? null : () => onChanged(value - 1),
            icon: Icon(
              Icons.remove_rounded,
              size: 18,
              color: value <= min ? p.faint : p.ink,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$value $unit',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: p.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            key: incrementKey,
            tooltip: incrementTooltip ?? '增加',
            visualDensity: VisualDensity.compact,
            onPressed: value >= max ? null : () => onChanged(value + 1),
            icon: Icon(
              Icons.add_rounded,
              size: 18,
              color: value >= max ? p.faint : p.ink,
            ),
          ),
        ],
      ),
    );
  }
}
