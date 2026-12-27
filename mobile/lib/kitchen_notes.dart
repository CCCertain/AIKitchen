import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';
import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'recipe_cooking.dart';
import 'recipe_cooking_steps.dart';
import 'recipe_cover.dart';
import 'recipe_step_visual.dart';
import 'step_title_formatter.dart';
import 'taste_insights.dart';
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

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
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(dish.name)),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(18, 8, 18, 12),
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
                  child: Text(
                    '查看这道菜的安排',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
                    ),
                  ),
                ),
            ],
          ),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: AnimatedBuilder(
              animation: kitchen,
              builder: (context, _) {
                final saved = kitchen.favorites.contains(dish.id);
                final less = kitchen.lessLiked.contains(dish.id);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                  children: [
                    // 杂志级菜品封面图
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: Wc.heroShadow,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Stack(
                          children: [
                            RecipePhoto(dish: dish, height: 224),
                            Positioned.fill(
                              child: const IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Color(0x28141210),
                                        Color(0xBD141210),
                                      ],
                                      stops: [0.45, 0.7, 1.0],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 14,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (dish.profile?.originLabel
                                      case final String origin)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: WcTag(
                                        origin,
                                        onDark: true,
                                        positive: true,
                                      ),
                                    ),
                                  Text(
                                    widget.portionFactor == 1
                                        ? '$_people 人份 · ${dish.category}'
                                        : '$_people 人共享 · ${dish.category}',
                                    style: Wc.serifTitle(
                                      const Color(0xFFF9F5F0),
                                      size: 21,
                                    ).copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  if (dish.profile?.originalName
                                      case final String name)
                                    if (name != dish.name)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          '（$name）',
                                          style: const TextStyle(
                                            fontFamily: Wc.fontSans,
                                            fontSize: 12,
                                            color: Color(0xFFD5CCC4),
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _CoverCredit(cover: recipeCover(dish)),
                    const SizedBox(height: 8),

                    // 份量调节与收藏动作条
                    WcCard(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '用餐人数',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '减少份量',
                                onPressed: _people > 1
                                    ? () => setState(() => _people--)
                                    : null,
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                              Container(
                                constraints: const BoxConstraints(minWidth: 34),
                                alignment: Alignment.center,
                                child: Text(
                                  '$_people',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: p.ink,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '增加份量',
                                onPressed: _people < 16
                                    ? () => setState(() => _people++)
                                    : null,
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
                          ),
                          if (widget.portionFactor != 1)
                            Padding(
                              padding: const EdgeInsets.only(top: 4, bottom: 6),
                              child: Text(
                                mealPortionLabel(
                                  dish,
                                  _people,
                                  widget.portionFactor,
                                  kitchen.recipePortionBases,
                                ),
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 12,
                                  color: p.inkSoft,
                                ),
                              ),
                            ),
                          Divider(height: 14, thickness: 0.6, color: p.line),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                icon: Icon(
                                  saved
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_outline_rounded,
                                  size: 18,
                                  color: saved ? p.accent : p.ink,
                                ),
                                label: Text(saved ? '取消收藏' : '收藏这道菜'),
                                onPressed: () async {
                                  if (saved) {
                                    await kitchen.remove('favorites', dish.id);
                                  } else {
                                    if (less) {
                                      await kitchen.remove(
                                        'less_liked',
                                        dish.id,
                                      );
                                    }
                                    await kitchen.upsert('favorites', {
                                      'id': dish.id,
                                      'title': dish.name,
                                      'date': DateTime.now().toIso8601String(),
                                    });
                                  }
                                },
                              ),
                              TextButton(
                                onPressed: () async {
                                  if (less) {
                                    await kitchen.remove('less_liked', dish.id);
                                  } else {
                                    if (saved) {
                                      await kitchen.remove(
                                        'favorites',
                                        dish.id,
                                      );
                                    }
                                    await kitchen.upsert('less_liked', {
                                      'id': dish.id,
                                    });
                                  }
                                },
                                child: Text(
                                  less ? '撤销少推荐' : '少推荐这道菜',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    color: p.inkSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    RecipeDetails(
                      dish: dish,
                      people: _people,
                      portionFactor: widget.portionFactor,
                      showGuideButton: false,
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _safeRead,
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12,
                              color: p.faint,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '如有过敏，核对所有食材、调料标签和交叉接触情况。',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12,
                              color: p.faint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverCredit extends StatelessWidget {
  const _CoverCredit({required this.cover});
  final RecipeCover cover;

  Future<void> _open(BuildContext context, String url) async {
    try {
      await kitchenDevice.invokeMethod<void>('recipeSource', {'url': url});
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时无法打开图片来源。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4, left: 4, right: 4),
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
            style: TextStyle(
              fontFamily: Wc.fontSans,
              fontSize: 11.5,
              color: p.faint,
            ),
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
}

class _GuideButton extends StatelessWidget {
  const _GuideButton({required this.dish, required this.people});
  final Dish dish;
  final num people;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: kitchen,
    builder: (context, _) => FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
      icon: const Icon(Icons.restaurant_menu_outlined, size: 19),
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
    final p = WcPalette.of(context);
    final peopleForRecipe = portionFactor == 1
        ? people
        : people * portionFactor;
    final seasoning = recipeLiquidSeasonings[dish.id];
    final mlPerSpoon = (kitchen.object('calibration')['ml'] as num?)?.toDouble();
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
        Text(
          '食材',
          style: Wc.serifTitle(
            p.ink,
            size: 19,
          ).copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        WcGroup(
          children: [
            for (final item in dish.ingredients)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 2,
                ),
                title: Text(
                  item.name,
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                trailing: Text(
                  recipeQuantity(item.grams * peopleForRecipe / 4, '克'),
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontWeight: FontWeight.w700,
                    color: p.accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            if (seasoning != null)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 2,
                ),
                title: Text(
                  '${seasoning.name}（调味参考）',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                trailing: Text(
                  mlPerSpoon != null && mlPerSpoon > 0
                      ? '${(seasoning.ml * peopleForRecipe / 4 / mlPerSpoon).toStringAsFixed(1)} 平勺'
                      : recipeQuantity(seasoning.ml * peopleForRecipe / 4, 'mL'),
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontWeight: FontWeight.w700,
                    color: p.brass,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          '做法',
          style: Wc.serifTitle(
            p.ink,
            size: 19,
          ).copyWith(fontWeight: FontWeight.w700),
        ),
        for (final (index, step) in recipeCookingSteps(
          dish,
          peopleForRecipe,
          4,
        ).indexed)
          _RecipeStepCard(dishId: dish.id, index: index, step: step),
        if (showGuideButton)
          Padding(
            padding: const EdgeInsets.only(top: 14),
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

  Widget _amount(WcPalette p, RecipeAmount amount) {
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
      title: Text(
        label == null && !needsOriginal ? amount.displayRaw : amount.displayName,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontWeight: FontWeight.w600,
          color: p.ink,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12,
                color: p.inkSoft,
              ),
            ),
      trailing: label == null
          ? null
          : Text(
              label,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontWeight: FontWeight.w700,
                color: p.accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请填入 1–40 之间的原方人数。')));
      return;
    }
    await kitchen.upsert('recipe_portion_bases', {
      'id': dish.id,
      'people': people,
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final tools = dish.steps.expand((step) => step.needs).toSet()
      ..removeAll({'cook', 'burner'});
    final mainItems = profile.amounts.where((item) => !item.seasoning).toList();
    final seasonings = profile.amounts.where((item) => item.seasoning).toList();
    final titleStyle = Wc.serifTitle(
      p.ink,
      size: 19,
    ).copyWith(fontWeight: FontWeight.w700);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WcCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('开做前准备', style: titleStyle),
              const SizedBox(height: 8),
              Text(
                '厨具 · ${tools.isEmpty ? '刀板、碗盘' : tools.map((tool) => kitchenResourceNames[tool]).join('、')}',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13.5,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '任务合计约 ${dish.estimatedMinutes} 分钟 · 排程估算',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13,
                  color: p.inkSoft,
                ),
              ),
              if (profile.servings == null) ...[
                const SizedBox(height: 6),
                Text(
                  sourcePeople == null
                      ? '原谱未写适合几人。设定原方人数后即可换算。'
                      : '按你设置的原方 $sourcePeople 人份换算。',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 12.5,
                    color: p.inkSoft,
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _editPortionBase(context),
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: const Text('设置原方人数'),
                  ),
                ),
              ],
              if (profile.amounts.any((amount) => amount.quantity == null))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '适量、少许或无法明确换算的用量保留原方写法。',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      color: p.faint,
                    ),
                  ),
                ),
              if (profile.originalName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '中文译文供参考，可展开核对原文。使用烤箱或处理生食时请核对原方。',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      color: p.faint,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('主要食材', style: titleStyle),
        const SizedBox(height: 10),
        if (mainItems.isNotEmpty)
          WcGroup(
            children: [for (final amount in mainItems) _amount(p, amount)],
          ),
        if (seasonings.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('调味料', style: titleStyle),
          const SizedBox(height: 10),
          WcGroup(
            children: [for (final amount in seasonings) _amount(p, amount)],
          ),
        ],
        if (profile.originalName != null) ...[
          const SizedBox(height: 12),
          WcCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            elevated: false,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(
                '查看英文食材原文',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.inkSoft,
                ),
              ),
              children: [
                for (final amount in profile.amounts)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        amount.raw ?? amount.name,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12.5,
                          color: p.inkSoft,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text('一步一步做', style: titleStyle),
        const SizedBox(height: 6),
        if (!profile.illustrated &&
            sourcePeople != null &&
            sourcePeople != people)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '按当前人数查看食材表用量。步骤中的温度、火候和时间沿用原方。',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12.5,
                color: p.inkSoft,
              ),
            ),
          ),
        for (final (index, step) in recipeCookingSteps(
          dish,
          people,
          sourcePeople,
        ).indexed)
          _RecipeStepCard(dishId: dish.id, index: index, step: step),
        if (showGuideButton)
          Padding(
            padding: const EdgeInsets.only(top: 14),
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
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: WcCard(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    (index + 1).toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: p.accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      formatStepTitle(step.title),
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (step.image case final int frame) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: RecipeImage(dishId, frame),
              ),
            ] else if (!isPublishedRecipe(dishId))
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: RecipeStepVisual(action: step.action),
              ),
            const SizedBox(height: 10),
            Text(
              step.originalOnly ? '中文操作提示\n${step.detail}' : step.detail,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 14,
                height: 1.55,
                color: p.inkSoft,
              ),
            ),
            if (step.original case final String original)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  '查看英文原文',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.faint,
                  ),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      original,
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        color: p.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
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

  Widget _sectionChip(WcPalette p, String name) {
    final selected = _section == name;
    return ChoiceChip(
      label: Text(name),
      selected: selected,
      showCheckmark: false,
      selectedColor: p.isDark ? p.accent : Wc.obsidian,
      backgroundColor: p.surface,
      side: BorderSide(color: selected ? Colors.transparent : p.line),
      labelStyle: TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: selected
            ? (p.isDark ? const Color(0xFF0E0D0C) : Colors.white)
            : (p.isDark ? p.ink : const Color(0xFF1E1916)),
      ),
      onSelected: (_) => setState(() => _section = name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('我的')),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: AnimatedBuilder(
              animation: kitchen,
              builder: (context, _) {
                final completed = kitchen.rows('cooked');
                final hasTasteInsights =
                    kitchen.object('taste_clues').isNotEmpty ||
                    cookingTasteClues(completed).isNotEmpty ||
                    cookingHistoryFor(
                      '不知道吃什么',
                      completed,
                    ).any((entry) => entry.meals >= 2);
                return ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final name in ['偏好', '量具', '记录', '相册'])
                        _sectionChip(p, name),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (_section == '偏好') ...[
                    WcGroup(
                      children: [
                        for (final name in [
                          '咸淡',
                          '辣度',
                          '难度',
                          '饮食目标',
                          '忌口',
                          '自定义口味',
                        ])
                          Builder(
                            builder: (context) {
                              final isSet = kitchen
                                  .object('preferences')
                                  .containsKey(name);
                              return ListTile(
                                title: Text(
                                  name,
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink,
                                  ),
                                ),
                                subtitle: Text(
                                  kitchen
                                          .object('preferences')[name]
                                          ?.toString() ??
                                      '未设置',
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 12.5,
                                    color: isSet ? p.accent : p.faint,
                                  ),
                                ),
                                onTap: () => _preference(name),
                                trailing: isSet
                                    ? IconButton(
                                        tooltip: '移除$name',
                                        onPressed: () async {
                                          final prefs = kitchen.object(
                                            'preferences',
                                          )..remove(name);
                                          await kitchen.put(
                                            'preferences',
                                            prefs,
                                          );
                                        },
                                        icon: Icon(
                                          Icons.clear_rounded,
                                          size: 19,
                                          color: p.inkSoft,
                                        ),
                                      )
                                    : Icon(
                                        Icons.chevron_right_rounded,
                                        size: 20,
                                        color: p.inkSoft,
                                      ),
                              );
                            },
                          ),
                      ],
                    ),
                    if (hasTasteInsights) ...[
                      const SizedBox(height: 16),
                      const WcCard(
                        padding: EdgeInsets.all(16),
                        child: TasteInsights(),
                      ),
                    ],
                  ],
                  if (_section == '量具') ...[
                    WcHeroSurface(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '家用勺容量校准',
                            style: Wc.microEyebrow(p.heroAccent),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            kitchen.object('calibration')['ml'] == null
                                ? '尚未校准'
                                : '${kitchen.object('calibration')['ml']} mL',
                            style: Wc.heroClock(p.heroInk, size: 36),
                          ),
                          if (kitchen.object('calibration')['ml'] != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '每平勺 ${kitchen.object('calibration')['ml']} mL',
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 13,
                                color: p.heroMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    WcCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '用量杯量出自家勺子一平勺水的毫升数，录入实测值。该换算用于液体。',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 13.5,
                              height: 1.5,
                              color: p.inkSoft,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _calibrate,
                            child: const Text('录入实测容量'),
                          ),
                          if (kitchen.object('calibration')['ml']
                              case final num capacity) ...[
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () =>
                                  _convertSpoon(capacity.toDouble()),
                              child: const Text('液体调味换算'),
                            ),
                          ],
                          if (kitchen.object('calibration').containsKey('ml')) ...[
                            const SizedBox(height: 4),
                            TextButton(
                              onPressed: () => kitchen.put('calibration', null),
                              child: Text(
                                '移除校准',
                                style: TextStyle(color: p.danger),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (_section == '记录') ...[
                    FilledButton.icon(
                      onPressed: _recordMeal,
                      icon: const Icon(Icons.add_rounded, size: 19),
                      label: const Text('新增饮食记录'),
                    ),
                    const SizedBox(height: 14),
                    for (final (key, name) in [
                      ('browsed', '浏览'),
                      ('favorites', '收藏'),
                      ('planned', '备餐计划'),
                      ('cooked', '已完成烹饪'),
                      ('eaten', '实际饮食'),
                      ('feedback', '反馈'),
                    ]) ...[
                      WcCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          title: Text(
                            '$name（${kitchen.rows(key).length}）',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          children: [
                            for (final row in kitchen.rows(key))
                              ListTile(
                                title: Text(row['title']?.toString() ?? name),
                                subtitle: Text(
                                  [
                                    dayLabel(row['date']?.toString() ?? ''),
                                    if (row['cook_names'] is Map &&
                                        (row['cook_names'] as Map).isNotEmpty)
                                      '备餐：${((row['cook_names'] as Map).entries.toList()..sort((a, b) => (int.tryParse('${a.key}') ?? 0).compareTo(int.tryParse('${b.key}') ?? 0))).map((e) => '${e.value}').join('、')}',
                                    if (row['note'] != null) row['note'],
                                  ].where((s) => '$s'.isNotEmpty).join(' · '),
                                ),
                                onTap: key == 'favorites' || key == 'browsed'
                                    ? () {
                                        final dish = recipeById(
                                          row['id'].toString(),
                                        );
                                        if (dish != null) {
                                          openRecipe(context, dish, 4);
                                        }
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
                                  icon: Icon(
                                    Icons.clear_rounded,
                                    size: 19,
                                    color: p.inkSoft,
                                  ),
                                  onPressed: () =>
                                      kitchen.remove(key, row['id'] as String),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (_section == '相册') ...[
                    Wrap(
                      spacing: 10,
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
                      WcCard(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '暂无照片',
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 13.5,
                            color: p.inkSoft,
                          ),
                        ),
                      ),
                    for (final row
                        in kitchen.rows('photos')..sort(
                          (a, b) => (b['date'] as String).compareTo(
                            a['date'] as String,
                          ),
                        )) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, left: 2),
                        child: Text(
                          dayLabel(row['date'] as String),
                          style: Wc.serifTitle(
                            p.ink,
                            size: 17,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      WcCard(
                        padding: EdgeInsets.zero,
                        onTap: () => _photoOptions(row),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(Wc.radius - 0.5),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Image.file(
                                File(row['path'] as String),
                                width: double.infinity,
                                height: 184,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => SizedBox(
                                  height: 108,
                                  child: Center(
                                    child: Text(
                                      '照片暂不可读',
                                      style: TextStyle(color: p.inkSoft),
                                    ),
                                  ),
                                ),
                              ),
                              ListTile(
                                title: Text(
                                  row['title'] as String,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                                subtitle: Text(
                                  row['session'] == null ? '独立照片' : '已关联烹饪会话',
                                ),
                                trailing: IconButton(
                                  tooltip: '照片操作',
                                  onPressed: () => _photoOptions(row),
                                  icon: Icon(
                                    Icons.more_horiz_rounded,
                                    color: p.inkSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],
                ],
              );
              },
            ),
          ),
        ),
      ),
    );
  }
}
