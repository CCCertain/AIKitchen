import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'recipe_cover.dart';
import 'recipe_cooking.dart';
import 'recipe_cooking_steps.dart';
import 'recipe_step_visual.dart';
import 'taste_insights.dart';

const _safeRead = '用量和计时供备餐参考，实际熟度需检查。';

Future<void> openRecipe(
  BuildContext context,
  Dish dish,
  int people, {
  void Function(BuildContext, int)? onPlan,
  double portionFactor = 1,
}) {
  kitchen.upsert('browsed', {
    'id': dish.id,
    'title': dish.name,
    'date': DateTime.now().toIso8601String(),
  });
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _RecipePage(
        dish: dish,
        people: people,
        onPlan: onPlan,
        portionFactor: portionFactor,
      ),
    ),
  );
}

class _RecipePage extends StatefulWidget {
  const _RecipePage({
    required this.dish,
    required this.people,
    required this.portionFactor,
    this.onPlan,
  });
  final double portionFactor;
  final Dish dish;
  final int people;
  final void Function(BuildContext, int)? onPlan;

  @override
  State<_RecipePage> createState() => _RecipePageState();
}

class _RecipePageState extends State<_RecipePage> {
  late var _people = widget.people;
  Dish get dish => widget.dish;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(dish.name)),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GuideButton(
            dish: dish,
            people: widget.portionFactor == 1
                ? _people
                : _people * widget.portionFactor,
          ),
          if (widget.onPlan case final onPlan?)
            TextButton(
              onPressed: () => onPlan(context, _people),
              child: const Text('查看这道菜的安排'),
            ),
        ],
      ),
    ),
    body: AnimatedBuilder(
      animation: kitchen,
      builder: (context, _) {
        final saved = kitchen.favorites.contains(dish.id);
        final less = kitchen.lessLiked.contains(dish.id);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.portionFactor == 1
                        ? '$_people 人份 · ${dish.kind}'
                        : '$_people 人共享 · ${dish.kind}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                ...[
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
                    if (less) await kitchen.remove('less_liked', dish.id);
                    await kitchen.upsert('favorites', {
                      'id': dish.id,
                      'title': dish.name,
                      'date': DateTime.now().toIso8601String(),
                    });
                  }
                },
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  if (less) {
                    await kitchen.remove('less_liked', dish.id);
                  } else {
                    if (saved) await kitchen.remove('favorites', dish.id);
                    await kitchen.upsert('less_liked', {'id': dish.id});
                  }
                },
                child: Text(less ? '撤销少推荐' : '少推荐这道菜'),
              ),
            ),
            if (widget.portionFactor != 1)
              Text(
                mealPortionLabel(
                  dish,
                  _people,
                  widget.portionFactor,
                  kitchen.recipePortionBases,
                ),
              ),
            const SizedBox(height: 16),
            if (dish.profile?.originLabel case final String origin)
              Text(origin, style: Theme.of(context).textTheme.titleSmall),
            if (dish.profile?.originalName case final String name)
              if (name != dish.name)
                Padding(
                  padding: const EdgeInsets.only(top: 3, bottom: 10),
                  child: Text(
                    '（$name）',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: RecipePhoto(dish: dish, height: 206),
            ),
            _CoverCredit(cover: recipeCover(dish)),
            RecipeDetails(
              dish: dish,
              people: _people,
              portionFactor: widget.portionFactor,
              showGuideButton: false,
            ),
            const Text(_safeRead),
            const Text('如有过敏，核对所有食材、调料标签和交叉接触情况。'),
          ],
        );
      },
    ),
  );
}

class _CoverCredit extends StatelessWidget {
  const _CoverCredit({required this.cover});
  final RecipeCover cover;

  Future<void> _open(BuildContext context, String url) async {
    try {
      await kitchenDevice.invokeMethod<void>('recipeSource', {'url': url});
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂时无法打开图片来源。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 5, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            cover.caption,
            if (cover.author case final String author when author.isNotEmpty)
              author,
            if (cover.license case final String license) license,
            if (cover.source != null) '已缩放，封面显示时裁切',
          ].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (cover.source case final String source)
          Wrap(
            children: [
              TextButton(
                onPressed: () => _open(context, source),
                child: Text('图片来源 · ${cover.title ?? 'Wikimedia Commons'}'),
              ),
              if (cover.licenseUrl case final String license)
                TextButton(
                  onPressed: () => _open(context, license),
                  child: const Text('图片许可'),
                ),
            ],
          ),
      ],
    ),
  );
}

class _GuideButton extends StatelessWidget {
  const _GuideButton({required this.dish, required this.people});
  final Dish dish;
  final num people;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: kitchen,
    builder: (context, _) => FilledButton.icon(
      icon: const Icon(Icons.restaurant_menu_outlined),
      label: Text(recipeCookingDraft(dish.id) == null ? '开始跟做' : '继续跟做'),
      onPressed: () => openRecipeCooking(context, dish, people),
    ),
  );
}

class RecipeDetails extends StatelessWidget {
  const RecipeDetails({
    super.key,
    required this.dish,
    required this.people,
    this.showGuideButton = true,
    this.portionFactor = 1,
  });

  final Dish dish;
  final int people;
  final double portionFactor;
  final bool showGuideButton;

  @override
  Widget build(BuildContext context) {
    final peopleForRecipe = portionFactor == 1
        ? people
        : people * portionFactor;
    final seasoning = recipeLiquidSeasonings[dish.id];
    final mlPerSpoon = (kitchen.object('calibration')['ml'] as num?)
        ?.toDouble();
    final profile = dish.profile;
    if (profile != null) {
      return AnimatedBuilder(
        animation: kitchen,
        builder: (context, _) => _ImportedRecipe(
          dish: dish,
          profile: profile,
          people: peopleForRecipe,
          spoonMl: mlPerSpoon,
          sourcePeople: profile.servings ?? kitchen.recipePortionBases[dish.id],
          showGuideButton: showGuideButton,
        ),
      );
    }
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
            trailing: Text(
              recipeQuantity(item.grams * peopleForRecipe / 4, '克'),
            ),
          ),
        if (seasoning != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${seasoning.name}（调味参考）'),
            trailing: Text(
              mlPerSpoon != null && mlPerSpoon > 0
                  ? '${(seasoning.ml * peopleForRecipe / 4 / mlPerSpoon).toStringAsFixed(1)} 平勺'
                  : recipeQuantity(seasoning.ml * peopleForRecipe / 4, 'mL'),
            ),
          ),
        const Divider(),
        const Text(
          '做法',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        for (final (index, step) in recipeCookingSteps(
          dish,
          peopleForRecipe,
          4,
        ).indexed)
          _RecipeStepCard(dishId: dish.id, index: index, step: step),
        if (showGuideButton)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _GuideButton(dish: dish, people: peopleForRecipe),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _ImportedRecipe extends StatelessWidget {
  const _ImportedRecipe({
    required this.dish,
    required this.profile,
    required this.people,
    required this.sourcePeople,
    required this.showGuideButton,
    this.spoonMl,
  });
  final Dish dish;
  final RecipeProfile profile;
  final num people;
  final double? spoonMl;
  final int? sourcePeople;
  final bool showGuideButton;

  Widget _amount(RecipeAmount amount) {
    final label = amount.scaled(people, sourcePeople);
    final spoon =
        label != null &&
            amount.unit == 'mL' &&
            spoonMl != null &&
            spoonMl! > 0 &&
            amount.seasoning
        ? '约 ${recipeQuantity(amount.quantity! * people / sourcePeople! / spoonMl!, '平勺', maximum: amount.maximum == null ? null : amount.maximum! * people / sourcePeople! / spoonMl!)}'
        : null;
    final needsOriginal =
        label == null &&
        amount.translatedRaw == null &&
        amount.translatedName != null;
    final subtitle = needsOriginal ? amount.raw ?? amount.name : spoon;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        label == null && !needsOriginal
            ? amount.displayRaw
            : amount.displayName,
      ),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: label == null ? null : Text(label),
    );
  }

  Future<void> _editPortionBase(BuildContext context) async {
    final value = await editText(
      context,
      '设置原方人数',
      sourcePeople?.toString() ?? '',
      label: '原菜谱的用量够几人吃？',
      keyboardType: TextInputType.number,
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      await kitchen.remove('recipe_portion_bases', dish.id);
      return;
    }
    final people = int.tryParse(value);
    if (people == null || people < 1 || people > 40) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填入 1–40 之间的原方人数。')));
      return;
    }
    await kitchen.upsert('recipe_portion_bases', {
      'id': dish.id,
      'people': people,
    });
  }

  @override
  Widget build(BuildContext context) {
    final tools = dish.steps.expand((step) => step.needs).toSet()
      ..removeAll({'cook', 'burner'});
    final seasonings = profile.amounts.where((item) => item.seasoning);
    final titleStyle = Theme.of(context).textTheme.titleLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text('开做前准备', style: titleStyle),
        const SizedBox(height: 6),
        Text(
          '厨具 · ${tools.isEmpty ? '刀板、碗盘' : tools.map((tool) => kitchenResourceNames[tool]).join('、')}',
        ),
        Text('任务合计约 ${dish.estimatedMinutes} 分钟 · 排程估算'),
        if (profile.servings == null) ...[
          Text(
            sourcePeople == null
                ? '原谱未写适合几人。设定原方人数后即可换算。'
                : '按你设置的原方 $sourcePeople 人份换算。',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _editPortionBase(context),
              icon: const Icon(Icons.tune),
              label: const Text('设置原方人数'),
            ),
          ),
        ],
        if (profile.amounts.any((amount) => amount.quantity == null))
          const Text('适量、少许或无法明确换算的用量保留原方写法。'),
        if (profile.originalName != null)
          const Text('中文译文供参考，可展开核对原文。使用烤箱或处理生食时请核对原方。'),
        const SizedBox(height: 18),
        Text('主要食材', style: titleStyle),
        for (final amount in profile.amounts.where((item) => !item.seasoning))
          _amount(amount),
        if (seasonings.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('调味料', style: titleStyle),
          for (final amount in seasonings) _amount(amount),
        ],
        if (profile.originalName != null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('查看英文食材原文'),
            children: [
              for (final amount in profile.amounts)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(amount.raw ?? amount.name),
                  ),
                ),
            ],
          ),
        const Divider(),
        Text('一步一步做', style: titleStyle),
        const SizedBox(height: 6),
        if (!profile.illustrated &&
            sourcePeople != null &&
            sourcePeople != people)
          const Text('按当前人数查看食材表用量。步骤中的温度、火候和时间沿用原方。'),
        for (final (index, step) in recipeCookingSteps(
          dish,
          people,
          sourcePeople,
        ).indexed)
          _RecipeStepCard(dishId: dish.id, index: index, step: step),
        if (showGuideButton)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _GuideButton(dish: dish, people: people),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _RecipeStepCard extends StatelessWidget {
  const _RecipeStepCard({
    required this.dishId,
    required this.index,
    required this.step,
  });
  final String dishId;
  final int index;
  final RecipeCookingStep step;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${index + 1}. ${step.title}',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (step.image case final int frame) ...[
              RecipeImage(dishId, frame),
              Text('制作示意图', style: Theme.of(context).textTheme.labelSmall),
            ] else
              RecipeStepVisual(action: step.action),
            const SizedBox(height: 8),
            Text(step.originalOnly ? '中文操作提示\n${step.detail}' : step.detail),
            if (step.original case final String original)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('查看英文原文'),
                children: [
                  Align(alignment: Alignment.centerLeft, child: Text(original)),
                ],
              ),
          ],
        ),
      ),
    ),
  );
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
        cursorHeight: kitchenCaretHeight(context),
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
            const TasteInsights(),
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
