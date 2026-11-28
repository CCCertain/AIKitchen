import 'package:material_ui/material_ui.dart';

import 'kitchen_notes.dart';
import 'meal_planner.dart';

const featuredRecipes = ['egg', 'fish', 'noodle', 'cucumber'];

class RecipePhoto extends StatelessWidget {
  const RecipePhoto({super.key, required this.dish});
  final Dish dish;

  @override
  Widget build(BuildContext context) => featuredRecipes.contains(dish.id)
      ? Image.asset('assets/recipe-${dish.id}.jpg', fit: BoxFit.cover)
      : const ColoredBox(
          color: Color(0xFFEAE3D4),
          child: Center(
            child: Icon(Icons.restaurant_outlined, color: Color(0xFF625A4A)),
          ),
        );
}

class RecipeCatalogPage extends StatefulWidget {
  const RecipeCatalogPage({super.key, this.initialQuery = ''});
  final String initialQuery;

  @override
  State<RecipeCatalogPage> createState() => _RecipeCatalogPageState();
}

class _RecipeCatalogPageState extends State<RecipeCatalogPage> {
  late final _search = TextEditingController(text: widget.initialQuery);
  var _kind = '全部';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final named = query.isEmpty ? const <Dish>[] : recipeRequest(query).dishes;
    final results = dishes.where(
      (dish) =>
          (_kind == '全部' || _kind == dish.kind) &&
          (query.isEmpty ||
              named.contains(dish) ||
              dish.name.contains(query) ||
              dish.ingredients.any(
                (ingredient) =>
                    normalizeFood(ingredient.name)
                        .contains(normalizeFood(query)),
              )),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('菜谱查询')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '搜索菜名或食材',
            ),
          ),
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
          if (results.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('菜谱库暂时没有找到匹配的菜，试试用食材搜索。'),
            ),
          for (final dish in results)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(
                width: 60,
                height: 48,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: RecipePhoto(dish: dish),
                ),
              ),
              title: Text(dish.name),
              subtitle: Text(dish.kind),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openRecipe(context, dish, 2),
            ),
        ],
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('选择菜品')),
    body: ListView(
      children: [
        for (final dish in dishes)
          CheckboxListTile(
            title: Text(dish.name),
            subtitle: Text(dish.kind),
            value: _selected.contains(dish.id),
            onChanged: _selected.length == 8 && !_selected.contains(dish.id)
                ? null
                : (checked) => setState(() {
                    if (checked == true) {
                      _selected.add(dish.id);
                    } else {
                      _selected.remove(dish.id);
                    }
                  }),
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
