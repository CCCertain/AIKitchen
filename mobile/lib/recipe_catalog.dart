import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';
import 'kitchen_notes.dart';
import 'meal_planner.dart';
import 'recipe_cover.dart';
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

export 'recipe_cover.dart' show RecipePhoto, featuredRecipes;

class RecipeCatalogPage extends StatefulWidget {
  const RecipeCatalogPage({super.key, this.initialQuery = '', this.onPlan});
  final String initialQuery;
  final void Function(BuildContext context, List<String> ids)? onPlan;

  @override
  State<RecipeCatalogPage> createState() => _RecipeCatalogPageState();
}

class _RecipeCatalogPageState extends State<RecipeCatalogPage> {
  late final _search = TextEditingController(text: widget.initialQuery);
  var _kind = '全部';
  var _collection = '全部';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final results = _searchDishes(_search.text)
        .where(
          (dish) =>
              (_kind == '全部' || _kind == dish.category) &&
              (_collection == '全部' ||
                  _collection == (dish.profile?.collection ?? 'Wechef 精选')),
        )
        .toList();
    final showGallery =
        _search.text.trim().isEmpty && _kind == '全部' && _collection == '全部';

    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('菜谱库'),
          actions: [
            if (widget.onPlan != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton(
                  onPressed: () async {
                    final ids = await pickDishes(context, const []);
                    if (context.mounted && ids != null && ids.isNotEmpty) {
                      widget.onPlan!(context, ids);
                    }
                  },
                  child: Text(
                    '选菜做计划',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontWeight: FontWeight.w700,
                      color: p.accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
                  sliver: SliverList.list(
                    children: [
                      TextField(
                        cursorHeight: kitchenCaretHeight(context),
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: p.inkSoft,
                          ),
                          suffixIcon: _search.text.isNotEmpty
                              ? IconButton(
                                  tooltip: '清空搜索',
                                  onPressed: () {
                                    _search.clear();
                                    setState(() {});
                                  },
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: p.faint,
                                  ),
                                )
                              : null,
                          hintText: '搜索中英文菜名、食材或国家地区',
                        ),
                      ),
                      if (showGallery) ...[
                        const SizedBox(height: 16),
                        _RecipeGallery(
                          recipes: dishes
                              .where((dish) => featuredRecipes.contains(dish.id))
                              .toList(),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Builder(
                        builder: (context) {
                          final allKinds = dishes.map((d) => d.category).toSet();
                          final orderedKinds = <String>[
                            '全部',
                            if (allKinds.contains('主食')) '主食',
                            ...allKinds.where((k) => k != '主食'),
                          ];
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (var i = 0; i < orderedKinds.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  _buildCategoryChip(p, orderedKinds[i]),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      WcCard(
                        radius: 14,
                        elevated: false,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 2,
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            dropdownColor: p.surface,
                            icon: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: p.inkSoft,
                            ),
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                            value: _collection,
                            onChanged: (value) =>
                                setState(() => _collection = value!),
                            items: [
                              for (final source in {
                                '全部',
                                ...dishes.map(
                                  (dish) =>
                                      dish.profile?.collection ?? 'Wechef 精选',
                                ),
                              })
                                DropdownMenuItem(
                                  value: source,
                                  child: Text(
                                    source == '全部' ? '全部收录合集' : source,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 14, 2, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                results.isEmpty
                                    ? '没找到菜谱，试试换个菜名或食材。'
                                    : '${results.length} 道菜谱',
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.inkSoft,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
                  sliver: SliverList.builder(
                    itemCount: results.length,
                    itemBuilder: (context, index) {
                      final dish = results[index];
                      final meta = [
                        if (dish.profile?.originLabel case final String origin)
                          origin,
                        dish.category,
                        '约 ${dish.estimatedMinutes} 分钟',
                        if (isPublishedRecipe(dish.id) &&
                            recipeCover(dish).asset.isEmpty)
                          '文字菜谱',
                      ].join(' · ');
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: WcCard(
                          padding: const EdgeInsets.all(10),
                          onTap: () => openRecipe(context, dish, 2),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 76,
                                height: 58,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(13),
                                  child: RecipePhoto(dish: dish),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      dish.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      meta,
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
                              const SizedBox(width: 6),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 20,
                                color: p.faint,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChip(WcPalette p, String kind) {
    final selected = _kind == kind;
    return ChoiceChip(
      label: Text(kind),
      selected: selected,
      showCheckmark: false,
      selectedColor: p.isDark ? p.accent : Wc.obsidian,
      backgroundColor: p.surface,
      side: BorderSide(
        color: selected ? Colors.transparent : p.line,
      ),
      labelStyle: TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        // 保持日间选中白字、未选中深墨字（#1E1916），确保高对比与测试一致
        color: selected
            ? (p.isDark ? const Color(0xFF0E0D0C) : Colors.white)
            : (p.isDark ? p.ink : const Color(0xFF1E1916)),
      ),
      onSelected: (_) => setState(() => _kind = kind),
    );
  }
}

class _RecipeGallery extends StatefulWidget {
  const _RecipeGallery({required this.recipes});
  final List<Dish> recipes;

  @override
  State<_RecipeGallery> createState() => _RecipeGalleryState();
}

class _RecipeGalleryState extends State<_RecipeGallery> {
  final _pages = PageController();
  var _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _move(int direction) {
    final index = (_index + direction) % widget.recipes.length;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.recipes.isEmpty) return const SizedBox.shrink();
    final current = widget.recipes[_index];
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: Wc.heroShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 208,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: widget.recipes.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, index) {
                  final dish = widget.recipes[index];
                  return GestureDetector(
                    onTap: () => openRecipe(context, dish, 2),
                    child: Semantics(
                      button: true,
                      label: '查看${dish.name}的做法',
                      child: RecipePhoto(dish: dish),
                    ),
                  );
                },
              ),
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x22141210),
                        Colors.transparent,
                        Color(0xCC141210),
                      ],
                      stops: [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Wc.obsidian.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0x2EE6EEF8),
                      width: 0.7,
                    ),
                  ),
                  child: Text(
                    '${current.estimatedMinutes} 分',
                    style: const TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFF9F5F0),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Wc.obsidian.withValues(alpha: 0.76),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0x2CE6EEF8),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '上一道推荐菜',
                          color: const Color(0xFFF9F5F0),
                          onPressed: widget.recipes.length > 1
                              ? () => _move(-1)
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Expanded(
                          child: Text(
                            '${current.name}  ${_index + 1} / ${widget.recipes.length}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: Wc.fontSans,
                              color: Color(0xFFF9F5F0),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '下一道推荐菜',
                          color: const Color(0xFFF9F5F0),
                          onPressed: widget.recipes.length > 1
                              ? () => _move(1)
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<List<String>?> pickDishes(
  BuildContext context,
  Iterable<String> initial,
) => Navigator.of(context).push<List<String>>(
  MaterialPageRoute(builder: (_) => _DishPicker(initial: initial)),
);

class _DishPicker extends StatefulWidget {
  const _DishPicker({required this.initial});
  final Iterable<String> initial;

  @override
  State<_DishPicker> createState() => _DishPickerState();
}

class _DishPickerState extends State<_DishPicker> {
  late final _selected = widget.initial.toSet();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final options = _searchDishes(_query).toList();
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('选择菜品')),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
                  child: TextField(
                    cursorHeight: kitchenCaretHeight(context),
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: '在全库搜索菜名或食材',
                      prefixIcon: Icon(Icons.search_rounded, color: p.inkSoft),
                    ),
                  ),
                ),
                if (options.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '没有匹配的菜谱',
                      style: TextStyle(color: p.inkSoft),
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                    itemCount: options.length,
                    itemBuilder: (context, index) {
                      final dish = options[index];
                      final picked = _selected.contains(dish.id);
                      final disabled = _selected.length == 8 && !picked;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: WcCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          borderColor: picked
                              ? p.accent.withValues(alpha: 0.45)
                              : null,
                          child: CheckboxListTile(
                            activeColor: p.accent,
                            title: Text(
                              dish.name,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                            subtitle: Text(
                              dish.profile?.originLabel ?? dish.category,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.inkSoft,
                              ),
                            ),
                            secondary: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 54,
                                height: 44,
                                child: RecipePhoto(dish: dish),
                              ),
                            ),
                            value: picked,
                            onChanged: disabled
                                ? null
                                : (checked) => setState(() {
                                    if (checked == true) {
                                      _selected.add(dish.id);
                                    } else {
                                      _selected.remove(dish.id);
                                    }
                                  }),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(18, 8, 18, 14),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: () => Navigator.pop(context, _selected.toList()),
            child: Text('确认选择（${_selected.length}/8）'),
          ),
        ),
      ),
    );
  }
}

Iterable<Dish> _searchDishes(String phrase) {
  final query = normalizeFood(phrase.trim().toLowerCase());
  if (query.isEmpty) return dishes;
  final named = recipeRequest(query).dishes.toSet();
  return dishes.where(
    (dish) =>
        dish.matchesCatalogFilter(query) ??
        (named.contains(dish) ||
        dish.matchesCatalogTag(query) ||
        dish.name.toLowerCase().contains(query) ||
        (dish.profile?.originalName?.toLowerCase().contains(query) ?? false) ||
        (dish.profile?.originLabel?.contains(query) ?? false) ||
        (dish.profile?.amounts.any(
              (item) => item.translatedName?.contains(query) ?? false,
            ) ??
            false) ||
        dish.ingredientNames.any(
          (name) => normalizeFood(name.toLowerCase()).contains(query),
        )),
  );
}
