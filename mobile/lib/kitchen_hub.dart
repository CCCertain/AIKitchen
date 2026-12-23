import 'package:material_ui/material_ui.dart';

import 'api_settings.dart';
import 'cooking_session.dart';
import 'kitchen_notes.dart';
import 'kitchen_store.dart';
import 'kitchen_topics.dart';
import 'meal_calendar.dart';
import 'meal_planner.dart';
import 'personal_kitchen.dart';
import 'recipe_catalog.dart';
import 'sample_meal.dart';
import 'wechef_brand.dart';
import 'wechef_theme.dart';

const _terracotta = Color(0xFF9C5A3C);
const _card = Color(0xFFFFFFFF);
const _border = Color(0x3DA88A66);
const _muted = Color(0xFF8C857C);
const _espresso = Color(0xFF1C1A18);
const _mint = Color(0xFF3E5846);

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
      leadingWidth: _tab == 0 ? 58 : null,
      leading: _tab == 0
          ? Center(
              child: Image.asset(
                wechefLogoAsset,
                width: 34,
                height: 34,
                excludeFromSemantics: true,
              ),
            )
          : null,
      title: _tab == 0
          ? const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'wechef',
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.8,
                      height: 1,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: Icon(Icons.circle, size: 6, color: Wc.accent),
                  ),
                  SizedBox(width: 10),
                  Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: Text(
                      '微厨 · 智能配餐',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1,
                        color: Wc.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Text(
              [appDisplayName, '三餐搭配', '厨房动态', '我的', '个性化厨房'][_tab],
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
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
              onArrange: (page, ids) => widget.onArrange(page, ids, null),
              onCalendar: () =>
                  _open(context, MealCalendarPage(onArrange: widget.onArrange)),
              onTopics: () => _change(2),
              onProfile: () => _change(3),
            ),
            _MealDesign(onCustom: widget.onDesign, onArrange: widget.onArrange),
            const KitchenTopicsPage(),
            _Profile(onArrange: widget.onArrange),
            const PersonalKitchenPage(),
          ],
        ),
      ),
    ),
    bottomNavigationBar: ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: _border)),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _change,
          backgroundColor: const Color(0xF5FFFFFF),
          height: 64,
          indicatorColor: const Color(0xFFFFF2EB),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded, color: _terracotta),
              label: '首页',
            ),
            NavigationDestination(
              icon: Icon(Icons.restaurant_menu_outlined),
              selectedIcon: Icon(Icons.restaurant_menu, color: _terracotta),
              label: '搭配',
            ),
            NavigationDestination(
              icon: Icon(Icons.forum_outlined),
              selectedIcon: Icon(Icons.forum_rounded, color: _terracotta),
              label: '动态',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded, color: _terracotta),
              label: '我的',
            ),
            NavigationDestination(
              icon: Icon(Icons.kitchen_outlined),
              selectedIcon: Icon(Icons.kitchen_rounded, color: _terracotta),
              label: '个性化厨房',
            ),
          ],
        ),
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
    required this.onProfile,
  });
  final VoidCallback onDesign;
  final void Function(BuildContext, List<String>) onArrange;
  final VoidCallback onCalendar;
  final VoidCallback onTopics;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recipes = featuredRecipes.map(recipeById).whereType<Dish>();
    void openCatalog() => _open(context, RecipeCatalogPage(onPlan: onArrange));
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const WcLargeTitle('今天吃什么', caption: '今天 · 晚上好'),
          WcReveal(
            child: _SupperCover(onPlan: () => onArrange(context, const [])),
          ),
          const SizedBox(height: 14),
          WcReveal(
            index: 1,
            child: Material(
              color: Wc.fill,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: openCatalog,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 10,
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        color: Wc.muted,
                        size: 20,
                      ),
                      Expanded(
                        child: Text(
                          '搜索菜谱、食材或菜名',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: _muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          AnimatedBuilder(
            animation: kitchen,
            builder: (context, _) => kitchen.object('active_meal').isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: _espresso,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        onTap: () => openCooking(context),
                        borderRadius: BorderRadius.circular(20),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            spacing: 10,
                            children: [
                              Icon(
                                Icons.timer_outlined,
                                color: Color(0xFF27D191),
                                size: 20,
                              ),
                              Expanded(
                                child: Text(
                                  '继续上次做菜',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF8BF3CB),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          const SavedMeals(),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final columns = constraints.maxWidth >= 305 * scale ? 4 : 2;
              final width = (constraints.maxWidth / columns).floorToDouble();
              return Wrap(
                alignment: WrapAlignment.center,
                runSpacing: 12,
                children: [
                  _HomeLink(
                    width: width,
                    title: '三餐搭配',
                    icon: Icons.restaurant_menu_outlined,
                    tint: const Color(0xFFFFF1E8),
                    iconColor: _terracotta,
                    onTap: onDesign,
                  ),
                  _HomeLink(
                    width: width,
                    title: '膳食计划',
                    icon: Icons.calendar_month_outlined,
                    tint: const Color(0xFFE7FAF1),
                    iconColor: _mint,
                    onTap: onCalendar,
                  ),
                  _HomeLink(
                    width: width,
                    title: '我的',
                    icon: Icons.person_outline_rounded,
                    tint: const Color(0xFFFDF6E6),
                    iconColor: const Color(0xFFA8620C),
                    onTap: onProfile,
                  ),
                  _HomeLink(
                    width: width,
                    title: '厨房动态',
                    icon: Icons.forum_outlined,
                    tint: const Color(0xFFF3EEFF),
                    iconColor: const Color(0xFF6B46C1),
                    onTap: onTopics,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _SectionTitle(title: '家常菜谱', action: '查看全部', onTap: openCatalog),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 12.0;
              final width = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: 14,
                children: [
                  for (final dish in recipes)
                    SizedBox(
                      width: width,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: _card,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _border),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x101E1916),
                              blurRadius: 16,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => openRecipe(context, dish, 2),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AspectRatio(
                                  aspectRatio: 1.32,
                                  child: RecipePhoto(dish: dish),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    12,
                                    12,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        dish.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${dish.kind} · 约 ${dish.estimatedMinutes} 分钟',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(color: _muted),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SupperCover extends StatelessWidget {
  const _SupperCover({required this.onPlan});

  final VoidCallback onPlan;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      boxShadow: const [
        BoxShadow(
          color: Color(0x281E1916),
          blurRadius: 28,
          offset: Offset(0, 12),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              wechefHomeCoverAsset,
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              semanticLabel: '阳光照进家庭厨房',
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [
                    Color(0xD91C1410),
                    Color(0x8A1C1410),
                    Color(0x181C1410),
                  ],
                  stops: [0.0, 0.48, 1.0],
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 224),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 44, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    wechefLogoAsset,
                    width: 44,
                    height: 44,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    appDisplayName,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '统筹一桌菜的备菜、火候与开饭时间',
                    style: TextStyle(color: Color(0xE8FFF8F2), fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: onPlan,
                    icon: const Icon(Icons.schedule_outlined, size: 18),
                    label: const Text('开始安排这顿饭'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _HomeLink extends StatelessWidget {
  const _HomeLink({
    required this.width,
    required this.title,
    required this.icon,
    required this.tint,
    required this.iconColor,
    required this.onTap,
  });
  final double width;
  final String title;
  final IconData icon;
  final Color tint;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0D1E1916),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(icon, size: 22, color: iconColor),
            ),
            const SizedBox(height: 7),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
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
      MealSlot.breakfast => (
        '燕麦与茶叶蛋',
        [
          'htc_0f850528c9848307d3',
          'htc_c75ae014f76e19cdf4',
          'htc_f5e44764c05423961b',
        ],
      ),
      MealSlot.lunch => (
        '家常米饭搭配',
        ['htc_65d4c06a5b4800be6a', 'kung_pao', 'htc_92f286f58f84ff0a18'],
      ),
      MealSlot.dinner => (
        '白灼虾与时蔬',
        [
          'htc_65d4c06a5b4800be6a',
          'htc_61ffbcb05ceb03ee31',
          'htc_92f286f58f84ff0a18',
        ],
      ),
    };
    final example = ids.map(recipeById).whereType<Dish>().toList();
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
        if (example.length == ids.length)
          Card(
            color: _card,
            elevation: 0,
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 126, child: RecipePhoto(dish: example.first)),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      for (final dish in example)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          title: Text(dish.name),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openRecipe(context, dish, 2),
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
      (
        Icons.cloud_outlined,
        'API 配置',
        '配置推荐服务地址、访问口令和模型密钥',
        () => _open(context, const ApiSettingsPage()),
      ),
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
