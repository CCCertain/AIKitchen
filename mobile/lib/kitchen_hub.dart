import 'package:material_ui/material_ui.dart';

import 'cooking_session.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'kitchen_topics.dart';
import 'meal_calendar.dart';
import 'meal_planner.dart';
import 'model_connection.dart';
import 'recipe_catalog.dart';
import 'sample_meal.dart';

const _terracotta = Color(0xFF913E2C);
const _card = Color(0xFFFFFCF6);
const _border = Color(0xFFE9DFD3);

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

class KitchenHub extends StatefulWidget {
  const KitchenHub({
    super.key,
    required this.onDesign,
    required this.onArrange,
    required this.onEquipment,
  });
  final void Function(BuildContext context, MealSlot slot) onDesign;
  final OpenArrangement onArrange;
  final void Function(BuildContext) onEquipment;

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
        ['知味厨房', '三餐搭配', '厨房动态', '我的厨房'][_tab],
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    body: IndexedStack(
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
        _Profile(
          onArrange: widget.onArrange,
          onEquipment: () => widget.onEquipment(context),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: _change,
      backgroundColor: _card,
      height: 66,
      indicatorColor: const Color(0xFFF1E4D8),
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
      ],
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
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 26),
    children: [
      Material(
        color: _card,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: _border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ListTile(
          visualDensity: VisualDensity.compact,
          leading: const Icon(Icons.search),
          title: const Text('搜索菜谱'),
          subtitle: const Text('输入菜名或你手头的食材'),
          onTap: () => _open(context, const RecipeCatalogPage()),
        ),
      ),
      const SizedBox(height: 16),
      _SupperCover(onTap: onArrange),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: _HomeLink(
              title: '三餐搭配',
              subtitle: '早餐、午餐、晚餐',
              icon: Icons.restaurant_menu,
              tint: const Color(0xFFF0E2D0),
              onTap: onDesign,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _HomeLink(
              title: '膳食计划',
              subtitle: '按日安排自己的三餐',
              icon: Icons.calendar_month_outlined,
              tint: const Color(0xFFE8E9DC),
              onTap: onCalendar,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _HomeLink(
        title: '热门话题',
        subtitle: '看看别人怎么做，记录自己的一餐',
        icon: Icons.forum_outlined,
        tint: const Color(0xFFF3E3DD),
        onTap: onTopics,
      ),
      AnimatedBuilder(
        animation: kitchen,
        builder: (context, _) => kitchen.object('active_meal').isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  onPressed: () => openCooking(context),
                  icon: const Icon(Icons.timer_outlined),
                  label: const Text('继续上次做菜'),
                ),
              ),
      ),
      const SizedBox(height: 18),
      _SectionTitle(
        title: '家常菜谱',
        action: '查看全部',
        onTap: () => _open(context, const RecipeCatalogPage()),
      ),
      const SizedBox(height: 3),
      SizedBox(
        height: 146,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: featuredRecipes.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, index) {
            final dish = dishes.firstWhere(
              (dish) => dish.id == featuredRecipes[index],
            );
            return SizedBox(
              width: 148,
              child: InkWell(
                onTap: () => openRecipe(context, dish, 2),
                borderRadius: BorderRadius.circular(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 105,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: RecipePhoto(dish: dish),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      dish.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

class _SupperCover extends StatelessWidget {
  const _SupperCover({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    color: const Color(0xFF30291F),
    child: InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/supper-table.jpg',
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              excludeFromSemantics: true,
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xF0262019),
                    Color(0x9E262019),
                    Color(0x12262019),
                  ],
                  stops: [0, .55, 1],
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 26, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '做饭安排',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '排备菜、占锅和上桌顺序',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
                SizedBox(height: 17),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '安排一桌菜',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(width: 7),
                    Icon(Icons.arrow_forward, size: 15, color: Colors.white),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _HomeLink extends StatelessWidget {
  const _HomeLink({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tint,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: _card,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: _border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 19),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF685B50),
                    ),
                  ),
                ],
              ),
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
              ?.copyWith(fontWeight: FontWeight.w800),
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
                height: 165,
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
  const _Profile({required this.onArrange, required this.onEquipment});
  final OpenArrangement onArrange;
  final VoidCallback onEquipment;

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
      (Icons.soup_kitchen_outlined, '定制厨具', '锅具、灶口和下厨人数', onEquipment),
      (Icons.straighten_outlined, '家用量具', '校准勺子容量，换算调味料用量', () => notes('量具')),
      (Icons.tune, '自定义口味', '咸淡、辣度、忌口和饮食目标', () => notes('偏好')),
      (
        Icons.calendar_month_outlined,
        '我的膳食计划',
        '按天查看和调整三餐',
        () => _open(context, MealCalendarPage(onArrange: onArrange)),
      ),
      (Icons.bookmark_outline, '做饭记录与收藏', '菜谱收藏、做过的菜和饮食记录', () => notes('记录')),
      (Icons.photo_library_outlined, '美食相册', '整理做好的饭菜照片', () => notes('相册')),
      (
        Icons.settings_outlined,
        '联网推荐设置',
        '管理菜单推荐的连接',
        () => _open(context, const ModelConnectionPage()),
      ),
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
