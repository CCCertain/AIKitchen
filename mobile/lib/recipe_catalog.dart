import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';

import 'kitchen_notes.dart';
import 'meal_planner.dart';
import 'recipe_cover.dart';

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
    final results = _searchDishes(_search.text)
        .where(
          (dish) =>
              (_kind == '全部' || _kind == dish.kind) &&
              (_collection == '全部' ||
                  _collection == (dish.profile?.collection ?? '微厨精选')),
        )
        .toList();
    final showGallery =
        _search.text.trim().isEmpty && _kind == '全部' && _collection == '全部';
    return Scaffold(
      appBar: AppBar(
        title: const Text('菜谱库'),
        actions: [
          if (widget.onPlan != null)
            TextButton(
              onPressed: () async {
                final ids = await pickDishes(context, const []);
                if (context.mounted && ids != null && ids.isNotEmpty) {
                  widget.onPlan!(context, ids);
                }
              },
              child: const Text('选菜做计划'),
            ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            sliver: SliverList.list(
              children: [
                TextField(
                  cursorHeight: kitchenCaretHeight(context),
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜索中英文菜名、食材或国家地区',
                  ),
                ),
                if (showGallery) ...[
                  const SizedBox(height: 12),
                  _RecipeGallery(
                    recipes: dishes
                        .where((dish) => featuredRecipes.contains(dish.id))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final kind in [
                      '全部',
                      ...dishes.map((dish) => dish.kind).toSet(),
                    ])
                      ChoiceChip(
                        label: Text(kind),
                        selected: _kind == kind,
                        onSelected: (_) => setState(() => _kind = kind),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _collection,
                  onChanged: (value) => setState(() => _collection = value!),
                  items: [
                    for (final source in {
                      '全部',
                      ...dishes.map(
                        (dish) => dish.profile?.collection ?? '微厨精选',
                      ),
                    })
                      DropdownMenuItem(value: source, child: Text(source)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    results.isEmpty
                        ? '没找到菜谱，试试换个菜名或食材。'
                        : '${results.length} 道菜谱',
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            sliver: SliverList.builder(
              itemCount: results.length,
              itemBuilder: (context, index) {
                final dish = results[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      leading: SizedBox(
                        width: 68,
                        height: 52,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: RecipePhoto(dish: dish),
                        ),
                      ),
                      title: Text(
                        dish.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          if (dish.profile?.originLabel
                              case final String origin)
                            origin,
                          dish.kind,
                          '约 ${dish.estimatedMinutes} 分钟',
                          if (isPublishedRecipe(dish.id) &&
                              recipeCover(dish).asset.isEmpty)
                            '文字菜谱',
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => openRecipe(context, dish, 2),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 196,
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
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Material(
                  color: const Color(0xEBFFFFFF),
                  borderRadius: BorderRadius.circular(999),
                  elevation: 3,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: '上一道推荐菜',
                        color: const Color(0xFF1E1916),
                        onPressed: widget.recipes.length > 1
                            ? () => _move(-1)
                            : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Text(
                          '${widget.recipes[_index].name}  ${_index + 1} / ${widget.recipes.length}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF1E1916),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '下一道推荐菜',
                        color: const Color(0xFF1E1916),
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
    final options = _searchDishes(_query).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('选择菜品')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              cursorHeight: kitchenCaretHeight(context),
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                hintText: '在全库搜索菜名或食材',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          if (options.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('没有匹配的菜谱')),
          Expanded(
            child: ListView.builder(
              itemCount: options.length,
              itemBuilder: (context, index) {
                final dish = options[index];
                return CheckboxListTile(
                  title: Text(dish.name),
                  subtitle: Text(dish.profile?.originLabel ?? dish.kind),
                  secondary: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 52,
                      height: 44,
                      child: RecipePhoto(dish: dish),
                    ),
                  ),
                  value: _selected.contains(dish.id),
                  onChanged:
                      _selected.length == 8 && !_selected.contains(dish.id)
                      ? null
                      : (checked) => setState(() {
                          if (checked == true) {
                            _selected.add(dish.id);
                          } else {
                            _selected.remove(dish.id);
                          }
                        }),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: FilledButton(
          onPressed: () => Navigator.pop(context, _selected.toList()),
          child: Text('确认选择（${_selected.length}/8）'),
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
        named.contains(dish) ||
        dish.name.toLowerCase().contains(query) ||
        (dish.profile?.originalName?.toLowerCase().contains(query) ?? false) ||
        (dish.profile?.originLabel?.contains(query) ?? false) ||
        (dish.profile?.amounts.any(
              (item) => item.translatedName?.contains(query) ?? false,
            ) ??
            false) ||
        dish.ingredientNames.any(
          (name) => normalizeFood(name.toLowerCase()).contains(query),
        ),
  );
}
