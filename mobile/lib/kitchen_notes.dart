import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart';

const _safeRead = '用量和计时供备餐参考，实际熟度需检查。';

const recipeDirections = <String, List<String>>{
  'rice': ['淘洗大米，按电饭锅内胆刻度和说明加水。', '启动常用煮饭模式。开饭前确认状态，再翻松盛出。'],
  'noodle': ['切葱段，备好拌面的调料。', '按包装提示煮面并沥水，拌入葱油和调料。'],
  'fish': ['处理鱼和姜葱，生鱼与即食配菜分开放。', '水沸后放入蒸锅，按鱼大小和设备调整，检查熟度后再出锅。'],
  'pan_fish': ['处理鲈鱼并擦去表面水分，另备姜。', '煎制时留人看管，检查熟度后装盘。'],
  'chicken': ['鸡腿肉切块，香菇切块，分别备好姜和调味。', '翻炒后加香菇和液体焖煮，检查鸡肉熟透再收汁装盘。'],
  'ribs': ['排骨切段，备好姜和酸甜酱汁。', '排骨加汁焖煮，核对熟度后收浓酱汁。'],
  'beef': ['牛肉逆纹切片，青椒切条。', '准备好食材再开火，分批炒制，检查熟度后装盘。'],
  'egg': [
    '番茄洗净切块，鸡蛋打散。',
    '炒锅加少量油，倒入蛋液，轻推至凝固成块，盛出。',
    '用同一口锅炒番茄，炒出汁后倒回鸡蛋，调味翻匀，确认鸡蛋熟透再装盘。',
  ],
  'tofu': ['豆腐切块，香菇切片。', '炒香配料，加入豆腐和适量液体煮入味，轻轻翻动。'],
  'greens': ['生菜逐片洗净，沥干水分。蒜切碎。', '炒锅放少量油，炒香蒜末，再下生菜快速翻炒。', '菜叶变软后调味，翻匀装盘。'],
  'broccoli': ['西兰花分小朵，洗净沥干。', '炒至适口后调味，起锅装盘。'],
  'steamed_broccoli': ['西兰花分朵洗净。', '入蒸锅，蒸到适口后取出调味。'],
  'corn': ['玉米洗净分段，按蒸锅说明加水。', '蒸至适口，取出时小心蒸汽。'],
  'cucumber': ['用干净刀板处理洗净的黄瓜，拍裂切段。', '与蒜和调味拌匀，冷藏待上桌。'],
  'peanut': ['挑洗花生，按口味备盐水。', '煮到实际适口后沥干，装盘前核对过敏原。'],
  'cold_tofu': ['使用可直接食用的豆腐，按包装说明处理。', '切块，加入葱和调料，拌匀冷藏待上桌。'],
  'shrimp': ['处理虾和蒜，生鲜与即食食材分开。', '翻炒至熟透后装盘，留意甲壳类过敏原。'],
  'soup': ['番茄切块，蛋液打散。', '煮出番茄汤底后淋入蛋液，煮至蛋液完全凝固。'],
};

Future<void> openRecipe(
  BuildContext context,
  Dish dish,
  int people, {
  void Function(BuildContext)? onPlan,
}) {
  kitchen.upsert('browsed', {
    'id': dish.id,
    'title': dish.name,
    'date': DateTime.now().toIso8601String(),
  });
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _RecipePage(dish: dish, people: people, onPlan: onPlan),
    ),
  );
}

class _RecipePage extends StatefulWidget {
  const _RecipePage({required this.dish, required this.people, this.onPlan});
  final Dish dish;
  final int people;
  final void Function(BuildContext)? onPlan;

  @override
  State<_RecipePage> createState() => _RecipePageState();
}

class _RecipePageState extends State<_RecipePage> {
  late var _people = widget.people;
  Dish get dish => widget.dish;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(dish.name)),
    bottomNavigationBar: widget.onPlan == null
        ? null
        : SafeArea(
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: FilledButton(
              onPressed: () => widget.onPlan!(context),
              child: const Text('查看这道菜的安排'),
            ),
          ),
    body: AnimatedBuilder(
      animation: kitchen,
      builder: (context, _) {
        final saved = kitchen.favorites.contains(dish.id);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$_people 人份 · ${dish.kind}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                if (widget.onPlan == null) ...[
                  IconButton(
                    tooltip: '减少份量',
                    onPressed: _people > 1
                        ? () => setState(() => _people--)
                        : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  IconButton(
                    tooltip: '增加份量',
                    onPressed: _people < 16
                        ? () => setState(() => _people++)
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: Icon(saved ? Icons.bookmark : Icons.bookmark_outline),
                label: Text(saved ? '取消收藏' : '收藏这道菜'),
                onPressed: () async {
                  if (saved) {
                    await kitchen.remove('favorites', dish.id);
                  } else {
                    await kitchen.upsert('favorites', {
                      'id': dish.id,
                      'title': dish.name,
                      'date': DateTime.now().toIso8601String(),
                    });
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            RecipeDetails(dish: dish, people: _people),
            const Text(_safeRead),
            const Text('如有过敏，核对所有食材、调料标签和交叉接触情况。'),
          ],
        );
      },
    ),
  );
}

const _liquidSeasonings = {
  'egg': (name: '食用油', ml: 12),
  'fish': (name: '蒸鱼豉油', ml: 20),
  'cucumber': (name: '香醋', ml: 16),
};

class RecipeDetails extends StatelessWidget {
  const RecipeDetails({super.key, required this.dish, required this.people});

  final Dish dish;
  final int people;

  @override
  Widget build(BuildContext context) {
    final seasoning = _liquidSeasonings[dish.id];
    final mlPerSpoon = (kitchen.object('calibration')['ml'] as num?)
        ?.toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '食材',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        for (final item in dish.ingredients)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(item.name),
            trailing: Text('${(item.grams * people / 4).ceil()} 克'),
          ),
        if (seasoning != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${seasoning.name}（调味参考）'),
            trailing: Text(
              mlPerSpoon != null && mlPerSpoon > 0
                  ? '${(seasoning.ml * people / 4 / mlPerSpoon).toStringAsFixed(1)} 平勺'
                  : '${(seasoning.ml * people / 4).toStringAsFixed(0)} mL',
            ),
          ),
        const Divider(),
        const Text(
          '做法',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        for (final (index, step)
            in (recipeDirections[dish.id] ?? <String>[]).indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Text('${index + 1}'),
            title: Text(step),
          ),
      ],
    );
  }
}

Future<String?> editText(
  BuildContext context,
  String title,
  String initial, {
  String label = '内容',
  TextInputType? keyboardType,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 240,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  // The dialog route can still render its exit animation after the result returns.
  Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
  return result;
}

class KitchenNotesPage extends StatefulWidget {
  const KitchenNotesPage({
    super.key,
    this.onRecreate,
    this.initialSection = '偏好',
  });
  final String initialSection;
  final ValueChanged<List<String>>? onRecreate;

  @override
  State<KitchenNotesPage> createState() => _KitchenNotesPageState();
}

class _KitchenNotesPageState extends State<KitchenNotesPage> {
  late String _section = widget.initialSection;

  void _toast(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _preference(String name) async {
    final text = await editText(
      context,
      name,
      kitchen.object('preferences')[name]?.toString() ?? '',
    );
    if (text == null) return;
    final prefs = kitchen.object('preferences');
    if (text.isEmpty) {
      prefs.remove(name);
    } else {
      prefs[name] = text;
    }
    await kitchen.put('preferences', prefs);
  }

  Future<void> _convertSpoon(double milliliters) async {
    final amount = await editText(
      context,
      '液体调味换算',
      '',
      label: '需要多少毫升',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
    if (amount == null || !mounted) return;
    final value = double.tryParse(amount);
    if (value == null || !value.isFinite || value <= 0 || value > 10000) {
      _toast('请输入实际需要的毫升数。');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('用你家的勺量取'),
        content: Text(
          '$value mL 约等于 ${(value / milliliters).toStringAsFixed(2)} 平勺。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _calibrate() async {
    final text = await editText(
      context,
      '校准家用勺',
      kitchen.object('calibration')['ml']?.toString() ?? '',
      label: '量杯实测每平勺毫升数',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
    if (text == null) return;
    final measured = double.tryParse(text);
    if (measured == null ||
        !measured.isFinite ||
        measured < 1 ||
        measured > 500) {
      _toast('请输入 1 至 500 mL 的实测容量。');
      return;
    }
    await kitchen.put('calibration', {
      'ml': measured,
      'date': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _recordMeal() async {
    final name = await editText(context, '记录一餐', '', label: '实际吃了什么？');
    if (name == null || name.isEmpty) return;
    await kitchen.upsert('eaten', {
      'id': newKitchenId(),
      'title': name,
      'date': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _addPhoto(bool camera) async {
    try {
      final path = await kitchenDevice.invokeMethod<String>('photo', {
        'camera': camera,
      });
      if (path == null) return;
      final cooked = kitchen.rows('cooked')
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
      final latest = cooked.firstOrNull;
      final row = {
        'id': newKitchenId(),
        'path': path,
        'title': latest?['title'] ?? '今天的餐桌',
        'session': latest?['id'],
        'dish_ids': latest?['dish_ids'] ?? <String>[],
        'date': DateTime.now().toIso8601String(),
      };
      await kitchen.upsert('photos', row);
    } catch (_) {
      _toast('照片未保存，请打开相机或重选一张照片。');
    }
  }

  Future<void> _photoOptions(Map<String, dynamic> row) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('修改说明'),
              onTap: () => Navigator.pop(sheet, 'edit'),
            ),
            if ((row['dish_ids'] as List?)?.isNotEmpty ?? false)
              ListTile(
                leading: const Icon(Icons.restaurant_outlined),
                title: const Text('再做这桌菜'),
                onTap: () => Navigator.pop(sheet, 'make'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除照片'),
              onTap: () => Navigator.pop(sheet, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (selected == 'edit') {
      final label = await editText(context, '修改照片说明', row['title'] as String);
      if (label != null && label.isNotEmpty) {
        await kitchen.upsert('photos', {...row, 'title': label});
      }
      return;
    }
    if (selected == 'make') {
      widget.onRecreate?.call((row['dish_ids'] as List).cast<String>());
      Navigator.pop(context);
    }
    if (selected == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('删除这张相册照片？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        final removed = await kitchenDevice.invokeMethod<bool>('deletePhoto', {
          'path': row['path'],
        });
        if (removed == true) {
          await kitchen.remove('photos', row['id'] as String);
        } else {
          _toast('照片删除失败，请重试。');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('我的厨房')),
    body: AnimatedBuilder(
      animation: kitchen,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final name in ['偏好', '量具', '记录', '相册'])
                ChoiceChip(
                  label: Text(name),
                  selected: _section == name,
                  onSelected: (_) => setState(() => _section = name),
                ),
            ],
          ),
          const SizedBox(height: 18),
          if (_section == '偏好') ...[
            const Text('下次搭配时会参考你确认的口味。'),
            for (final name in ['咸淡', '辣度', '难度', '饮食目标', '忌口', '自定义口味'])
              ListTile(
                title: Text(name),
                subtitle: Text(
                  kitchen.object('preferences')[name]?.toString() ?? '未设置',
                ),
                onTap: () => _preference(name),
                trailing: IconButton(
                  tooltip: '移除$name',
                  onPressed: kitchen.object('preferences').containsKey(name)
                      ? () async {
                          final prefs = kitchen.object('preferences')
                            ..remove(name);
                          await kitchen.put('preferences', prefs);
                        }
                      : null,
                  icon: const Icon(Icons.clear),
                ),
              ),
            const Divider(),
            const Text('收藏由你主动添加，浏览记录和饮食记录分别保存。'),
          ],
          if (_section == '量具') ...[
            const Text('用量杯量出自家勺子一平勺水的毫升数，录入实测值。该换算用于液体。'),
            const SizedBox(height: 12),
            ListTile(
              title: const Text('家用勺'),
              subtitle: Text(
                kitchen.object('calibration')['ml'] == null
                    ? '尚未校准'
                    : '每平勺 ${kitchen.object('calibration')['ml']} mL',
              ),
            ),
            FilledButton(onPressed: _calibrate, child: const Text('录入实测容量')),
            if (kitchen.object('calibration')['ml'] case final num capacity)
              OutlinedButton(
                onPressed: () => _convertSpoon(capacity.toDouble()),
                child: const Text('液体调味换算'),
              ),
            if (kitchen.object('calibration').containsKey('ml'))
              TextButton(
                onPressed: () => kitchen.put('calibration', null),
                child: const Text('移除校准'),
              ),
          ],
          if (_section == '记录') ...[
            FilledButton(onPressed: _recordMeal, child: const Text('新增饮食记录')),
            for (final (key, name) in [
              ('browsed', '浏览'),
              ('favorites', '收藏'),
              ('planned', '备餐计划'),
              ('cooked', '已完成烹饪'),
              ('eaten', '实际饮食'),
              ('feedback', '反馈'),
            ])
              ExpansionTile(
                title: Text('$name（${kitchen.rows(key).length}）'),
                children: [
                  for (final row in kitchen.rows(key))
                    ListTile(
                      title: Text(row['title']?.toString() ?? name),
                      subtitle: Text(
                        [
                          dayLabel(row['date']?.toString() ?? ''),
                          if (row['note'] != null) row['note'],
                        ].join(' · '),
                      ),
                      onTap: key == 'favorites' || key == 'browsed'
                          ? () {
                              final dish = dishes
                                  .where((d) => d.id == row['id'])
                                  .firstOrNull;
                              if (dish != null) openRecipe(context, dish, 4);
                            }
                          : () async {
                              final note = await editText(
                                context,
                                '纠正$name记录',
                                row['title']?.toString() ?? '',
                              );
                              if (note != null && note.isNotEmpty) {
                                await kitchen.upsert(key, {
                                  ...row,
                                  'title': note,
                                });
                              }
                            },
                      trailing: IconButton(
                        tooltip: '移除$name记录',
                        icon: const Icon(Icons.clear),
                        onPressed: () =>
                            kitchen.remove(key, row['id'] as String),
                      ),
                    ),
                ],
              ),
          ],
          if (_section == '相册') ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => _addPhoto(true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('拍照'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addPhoto(false),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('从手机选择'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (kitchen.rows('photos').isEmpty)
              const Text('添加成品照片后，会按日期和最近完成的烹饪整理。'),
            for (final row
                in kitchen.rows('photos')..sort(
                  (a, b) =>
                      (b['date'] as String).compareTo(a['date'] as String),
                )) ...[
              Text(
                dayLabel(row['date'] as String),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 5),
              GestureDetector(
                onTap: () => _photoOptions(row),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(row['path'] as String),
                    width: double.infinity,
                    height: 176,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      height: 100,
                      child: Center(child: Text('照片暂不可读')),
                    ),
                  ),
                ),
              ),
              ListTile(
                title: Text(row['title'] as String),
                subtitle: Text(row['session'] == null ? '独立照片' : '已关联烹饪会话'),
                trailing: IconButton(
                  tooltip: '照片操作',
                  onPressed: () => _photoOptions(row),
                  icon: const Icon(Icons.more_horiz),
                ),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}
