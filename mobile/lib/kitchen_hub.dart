import 'package:material_ui/material_ui.dart';

import 'cooking_session.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'kitchen_topics.dart';
import 'meal_calendar.dart';
import 'meal_planner.dart';
import 'personal_kitchen.dart';
import 'recipe_catalog.dart';
import 'sample_meal.dart';

const _terracotta = Color(0xFF913E2C);
const _card = Color(0xFFFFFFFF);
const _border = Color(0xFFEBE6DF);
const _muted = Color(0xFF665C55);

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

enum _KitchenShortcut {
  taste('自定义口味', '设置口味与忌口', Icons.tune, '偏好'),
  measure('家用量具', '校准勺子容量', Icons.straighten_outlined, '量具');

  const _KitchenShortcut(this.title, this.subtitle, this.icon, this.section);

  final String title;
  final String subtitle;
  final IconData icon;
  final String section;

  void open(BuildContext context) =>
      _open(context, KitchenNotesPage(initialSection: section));
}

class KitchenHub extends StatefulWidget {
  const KitchenHub({
    super.key,
    required this.onDesign,
    required this.onArrange,
  });
  final void Function(BuildContext context, MealSlot slot) onDesign;
  final OpenArrangement onArrange;

  @override
  State<KitchenHub> createState() => _KitchenHubState();
}

class _KitchenHubState extends State<KitchenHub> {
  var _tab = 0;

  @override
  void initState() {
    super.initState();
    kitchen.load();
  }

  void _change(int index) => setState(() => _tab = index);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        ['知味厨房', '三餐搭配', '厨房动态', '我的厨房', '个性化厨房'][_tab],
        style: TextStyle(
          fontSize: _tab == 0 ? 24 : 20,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    body: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: IndexedStack(
          index: _tab,
          children: [
            _Home(
              onDesign: () => _change(1),
              onArrange: () => widget.onArrange(context, const [], null),
              onCalendar: () =>
                  _open(context, MealCalendarPage(onArrange: widget.onArrange)),
              onTopics: () => _change(2),
            ),
            _MealDesign(onCustom: widget.onDesign, onArrange: widget.onArrange),
            const KitchenTopicsPage(),
            _Profile(onArrange: widget.onArrange),
            const PersonalKitchenPage(),
          ],
        ),
      ),
    ),
    bottomNavigationBar: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _border)),
      ),
      child: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _change,
        backgroundColor: _card,
        height: 61,
        indicatorColor: Colors.transparent,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_filled, color: _terracotta),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            selectedIcon: Icon(Icons.restaurant_menu, color: _terracotta),
            label: '设计',
          ),
          NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum, color: _terracotta),
            label: '动态',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: _terracotta),
            label: '我的',
          ),
          NavigationDestination(
            icon: Icon(Icons.kitchen_outlined),
            selectedIcon: Icon(Icons.kitchen, color: _terracotta),
            label: '个性化厨房',
          ),
        ],
      ),
    ),
  );
}

class _Home extends StatelessWidget {
  const _Home({
    required this.onDesign,
    required this.onArrange,
    required this.onCalendar,
    required this.onTopics,
  });
  final VoidCallback onDesign;
  final VoidCallback onArrange;
  final VoidCallback onCalendar;
  final VoidCallback onTopics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byId = {for (final dish in dishes) dish.id: dish};
    final recipes = [
      for (final id in ['kung_pao', 'sichuan_beef', ...featuredRecipes])
        if (byId[id] case final Dish dish) dish,
    ];
    void openCatalog() => _open(context, const RecipeCatalogPage());
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        Material(
          color: const Color(0xFFF0EEEA),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: openCatalog,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                spacing: 9,
                children: [
                  const Icon(Icons.search, color: _muted),
                  Expanded(
                    child: Text(
                      '搜索菜谱',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _SupperCover(onTap: onArrange),
        AnimatedBuilder(
          animation: kitchen,
          builder: (context, _) => kitchen.object('active_meal').isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: TextButton.icon(
                    onPressed: () => openCooking(context),
                    icon: const Icon(Icons.timer_outlined),
                    label: const Text('继续上次做菜'),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
            final columns = constraints.maxWidth >= 305 * scale ? 5 : 3;
            final width = (constraints.maxWidth / columns).floorToDouble();
            return Wrap(
              alignment: WrapAlignment.center,
              runSpacing: 10,
              children: [
                _HomeLink(
                  width: width,
                  title: '三餐搭配',
                  icon: Icons.restaurant_menu_outlined,
                  onTap: onDesign,
                ),
                _HomeLink(
                  width: width,
                  title: '膳食计划',
                  icon: Icons.calendar_month_outlined,
                  onTap: onCalendar,
                ),
                for (final shortcut in _KitchenShortcut.values)
                  _HomeLink(
                    width: width,
                    title: shortcut.title,
                    icon: shortcut.icon,
                    onTap: () => shortcut.open(context),
                  ),
                _HomeLink(
                  width: width,
                  title: '热门话题',
                  icon: Icons.forum_outlined,
                  onTap: onTopics,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        _SectionTitle(title: '家常菜谱', action: '查看全部', onTap: openCatalog),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final width = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: 16,
              children: [
                for (final dish in recipes)
                  SizedBox(
                    width: width,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => openRecipe(context, dish, 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AspectRatio(
                            aspectRatio: 1.4,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: RecipePhoto(dish: dish),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            dish.name,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SupperCover extends StatelessWidget {
  const _SupperCover({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFF0E3D8),
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final theme = Theme.of(context);
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final showPhoto = constraints.maxWidth >= 280 * scale;
          final pictureWidth = showPhoto ? constraints.maxWidth * .42 : 0.0;
          return Stack(
            children: [
              if (showPhoto)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: pictureWidth,
                  child: Image.asset(
                    'assets/supper-table.jpg',
                    fit: BoxFit.cover,
                    alignment: const Alignment(.18, 0),
                    excludeFromSemantics: true,
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, 14, pictureWidth + 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '做饭计划',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF3F2D23),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '备菜、占锅和上桌顺序',
                      style: theme.textTheme.bodySmall?.copyWith(color: _muted),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      spacing: 4,
                      children: [
                        Flexible(
                          child: Text(
                            '安排一桌菜',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: _terracotta,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward,
                          color: _terracotta,
                          size: 18,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _HomeLink extends StatelessWidget {
  const _HomeLink({
    required this.width,
    required this.title,
    required this.icon,
    required this.onTap,
  });
  final double width;
  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF2ECE6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 22, color: _terracotta),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(fontSize: 12, letterSpacing: 0),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
        ),
      ),
      TextButton(onPressed: onTap, child: Text(action)),
    ],
  );
}

class _MealDesign extends StatefulWidget {
  const _MealDesign({required this.onCustom, required this.onArrange});
  final void Function(BuildContext, MealSlot) onCustom;
  final OpenArrangement onArrange;

  @override
  State<_MealDesign> createState() => _MealDesignState();
}

class _MealDesignState extends State<_MealDesign> {
  var _slot = MealSlot.dinner;

  @override
  Widget build(BuildContext context) {
    final (title, ids) = switch (_slot) {
      MealSlot.breakfast => ('家常早饭', ['noodle', 'egg']),
      MealSlot.lunch => ('两人家常午餐', ['egg', 'greens', 'rice']),
      MealSlot.dinner => ('清蒸鱼晚餐', ['fish', 'cucumber', 'rice']),
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: [
        SegmentedButton<MealSlot>(
          showSelectedIcon: false,
          selected: {_slot},
          onSelectionChanged: (selection) =>
              setState(() => _slot = selection.single),
          segments: [
            for (final slot in MealSlot.values)
              ButtonSegment(value: slot, label: Text(slot.label)),
          ],
        ),
        const SizedBox(height: 18),
        FilledButton.tonalIcon(
          onPressed: () => widget.onCustom(context, _slot),
          icon: const Icon(Icons.tune),
          label: Text('定制${_slot.label}'),
        ),
        const SizedBox(height: 22),
        Text(
          '现成搭配',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Card(
          color: _card,
          elevation: 0,
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 126,
                child: RecipePhoto(
                  dish: dishes.firstWhere((dish) => dish.id == ids.first),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    for (final id in ids)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        title: Text(
                          dishes.firstWhere((dish) => dish.id == id).name,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => openRecipe(
                          context,
                          dishes.firstWhere((dish) => dish.id == id),
                          2,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton(
                          onPressed: () =>
                              widget.onArrange(context, ids, _slot),
                          child: const Text('安排这餐'),
                        ),
                        OutlinedButton(
                          onPressed: () =>
                              addToMealCalendar(context, ids, slot: _slot),
                          child: const Text('加入膳食计划'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Profile extends StatelessWidget {
  const _Profile({required this.onArrange});
  final OpenArrangement onArrange;

  @override
  Widget build(BuildContext context) {
    void notes(String section) => _open(
      context,
      KitchenNotesPage(
        initialSection: section,
        onRecreate: (ids) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) onArrange(context, ids, null);
          });
        },
      ),
    );
    final settings = [
      for (final shortcut in _KitchenShortcut.values)
        (
          shortcut.icon,
          shortcut.title,
          shortcut.subtitle,
          () => shortcut.open(context),
        ),
      (
        Icons.calendar_month_outlined,
        '我的膳食计划',
        '按天查看和调整三餐',
        () => _open(context, MealCalendarPage(onArrange: onArrange)),
      ),
      (Icons.bookmark_outline, '做饭记录与收藏', '菜谱收藏、做过的菜和饮食记录', () => notes('记录')),
      (Icons.photo_library_outlined, '美食相册', '整理做好的饭菜照片', () => notes('相册')),
      (
        Icons.fact_check_outlined,
        '三菜示例',
        '体验一口锅和电饭锅的协作',
        () => _open(context, const SampleMealPage()),
      ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
      itemCount: settings.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final (icon, title, subtitle, action) = settings[index];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: action,
        );
      },
    );
  }
}
