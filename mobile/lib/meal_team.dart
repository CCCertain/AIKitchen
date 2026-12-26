part of 'main.dart';

String _mealTime(DateTime value) {
  final today = DateTime.now();
  final day = DateTime(
    value.year,
    value.month,
    value.day,
  ).difference(DateTime(today.year, today.month, today.day)).inDays;
  return '${day == 0
      ? ''
      : day == 1
      ? '明天 '
      : '${value.month}月${value.day}日 '}${_clock(value)}';
}

mixin _MealEditing on State<_MealRecipesPage> {
  late MealBrief brief = widget.brief;
  late List<Dish> menu = List.of(widget.menu);
  late ServingPlan preview = widget.preview;
  bool edited = false;
  void report(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  void change(List<Dish> next, {Set<String>? locks}) {
    final updated = brief.copyWith(
      count: next.length,
      locked: locks ?? brief.locked,
    );
    try {
      _checkProposal(
        updated,
        widget.candidates,
        next.map((d) => d.id).toList(),
        fixedCount: next.length,
      );
      final plan = planTableForServing(
        updated,
        next,
        availableFrom: DateTime.now(),
        portionBases: kitchen.recipePortionBases,
      );
      setState(() {
        brief = updated;
        menu = next;
        preview = plan;
        edited = true;
      });
    } on MealProblem catch (e) {
      report(e.message);
    }
  }

  Future<void> pick(int? index) async {
    final kept = List.of(menu);
    if (index != null) kept.removeAt(index);
    final remaining =
        brief.budgetCents -
        kept.fold<int>(0, (sum, d) => sum + d.costCents(brief.people));
    final options = widget.candidates
        .where(
          (d) =>
              !menu.contains(d) &&
              !kept.any((k) => k.family == d.family) &&
              d.costCents(brief.people) <= remaining,
        )
        .toList();
    final ranked = shortlistRecipes(brief, options, 26);
    final choices = {...ranked, ...options}.toList();
    String query = '';
    final dish = await showModalBottomSheet<Dish>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (ctx, refresh) {
          final filtered = choices
              .where(
                (d) => [
                  d.name,
                  ...d.tags,
                  ...d.ingredientNames,
                ].join(' ').contains(query),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .69,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: TextField(
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: index == null
                            ? '加一道 · 搜菜名、食材或菜系'
                            : '替换${menu[index].name} · 搜索菜谱',
                      ),
                      onChanged: (value) => refresh(() => query = value.trim()),
                    ),
                  ),
                  if (filtered.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('当前条件下没有匹配的菜'),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final d = filtered[i];
                        return ListTile(
                          leading: RecipeThumbnail(dish: d),
                          title: Text(d.name),
                          subtitle: Text(
                            '${d.mealCourse.label} · ${d.estimatedMinutes} 分钟',
                          ),
                          trailing: Text(_dishPrice(d, brief.people)),
                          onTap: () => Navigator.pop(ctx, d),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (dish == null || !mounted) return;
    kept.insert(index ?? kept.length, dish);
    change(kept);
  }

  void reroll() {
    final current = menu.map((d) => d.id).toSet();
    final choices = widget.candidates
        .where((d) => brief.locked.contains(d.id) || !current.contains(d.id))
        .toList();
    try {
      change(chooseMenu(brief, choices));
    } on MealProblem {
      report('无法整桌替换，请试试单独换菜或减少保留项。');
    }
  }

  Widget editor() => WcCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${brief.people} 人吃 · ${brief.cooks} 人做 · 预计 ${_mealTime(preview.readyAt)} 上桌',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final (i, d) in menu.indexed)
          Builder(
            builder: (context) {
              final kept = brief.locked.contains(d.id);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    RecipeThumbnail(dish: d),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${d.estimatedMinutes} 分钟 · ${_dishPrice(d, brief.people)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: kept ? '取消保留' : '保留这道菜',
                      onPressed: () {
                        final locks = Set.of(brief.locked);
                        if (!locks.add(d.id)) locks.remove(d.id);
                        setState(() => brief = brief.copyWith(locked: locks));
                      },
                      icon: Icon(
                        kept ? Icons.lock_rounded : Icons.lock_open_rounded,
                        size: 19,
                      ),
                    ),
                    if (!kept) ...[
                      IconButton(
                        tooltip: '换掉${d.name}',
                        onPressed: () => pick(i),
                        icon: const Icon(Icons.swap_horiz),
                      ),
                      IconButton(
                        tooltip: '移除${d.name}',
                        onPressed: menu.length <= 1
                            ? null
                            : () => change(List.of(menu)..removeAt(i)),
                        icon: const Icon(Icons.remove_circle_outline, size: 19),
                      ),
                    ] else
                      const Text('已保留'),
                  ],
                ),
              );
            },
          ),
        const Divider(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            TextButton.icon(
              onPressed: menu.length >= 8 ? null : () => pick(null),
              icon: const Icon(Icons.add),
              label: const Text('加一道'),
            ),
            TextButton.icon(
              onPressed: menu.every((d) => brief.locked.contains(d.id))
                  ? null
                  : reroll,
              icon: const Icon(Icons.refresh),
              label: const Text('换一桌'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _TeamOwners extends StatefulWidget {
  const _TeamOwners({
    required this.brief,
    required this.menu,
    required this.scheduled,
  });
  final MealBrief brief;
  final List<Dish> menu;
  final bool scheduled;
  @override
  State<_TeamOwners> createState() => _TeamOwnersState();
}

class _TeamOwnersState extends State<_TeamOwners> {
  final owners = <String, int>{};
  late bool scheduled = widget.scheduled;
  late MealBrief brief;
  late ServingPlan plan;
  bool busy = false;
  int load(int side) => widget.menu
      .where((d) => owners[d.id] == side)
      .fold(
        0,
        (sum, d) =>
            sum +
            d.steps
                .where((s) => s.needs.contains('cook'))
                .fold<int>(0, (t, s) => t + s.minutes),
      );
  @override
  void initState() {
    super.initState();
    final dishes = List.of(widget.menu)
      ..sort((a, b) => b.estimatedMinutes.compareTo(a.estimatedMinutes));
    for (final (index, d) in dishes.indexed) {
      owners[d.id] = index < 2
          ? index + 1
          : load(1) <= load(2)
          ? 1
          : 2;
    }
    refresh();
  }

  void refresh() {
    final now = DateTime.now();
    brief = widget.brief.copyWith(
      cooks: 2,
      dishOwners: Map.of(owners),
      serveAt: scheduled
          ? widget.brief.serveAt
          : now.add(const Duration(minutes: 1)),
    );
    ServingPlan calculate() => planTableForServing(
      brief,
      widget.menu,
      availableFrom: now,
      portionBases: kitchen.recipePortionBases,
    );
    plan = calculate();
    if (!scheduled) {
      brief = brief.copyWith(serveAt: plan.readyAt);
      plan = calculate();
    }
  }

  Future<void> start() async {
    if (busy) return;
    setState(refresh);
    if (plan.status != ServingStatus.feasible) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认上桌安排'),
          content: Text(
            '${planOutcome(plan)}\n预计 ${_mealTime(plan.readyAt)} 上桌。\n${plan.freshness.join("\n")}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('调整分工'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('按这桌开始'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    setState(() => busy = true);
    try {
      await openCooking(
        context,
        brief: brief,
        menu: List.of(widget.menu),
        useKitchenView: false,
        preview: plan.steps,
        previewBegin: plan.begin,
        cookSkills: brief.cookSkills,
        cookNames: const {1: '我', 2: '搭档'},
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('双人分工')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          WcHeroSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${brief.people} 人吃 · 2 人做 · ${widget.menu.length} 道菜',
                  style: TextStyle(color: p.heroMuted),
                ),
                Text(
                  '预计 ${_mealTime(plan.readyAt)} 上桌',
                  style: Wc.serifDisplay(p.heroInk, size: 24),
                ),
                Text(
                  '建议 ${_mealTime(plan.begin)} 开工 · ${plan.minutes} 分钟',
                  style: TextStyle(color: p.heroInk),
                ),
                Text(planOutcome(plan), style: TextStyle(color: p.heroAccent)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('现在做'),
                selected: !scheduled,
                onSelected: (_) => setState(() {
                  scheduled = false;
                  refresh();
                }),
              ),
              ChoiceChip(
                label: Text('预约 ${_mealTime(widget.brief.serveAt)}'),
                selected: scheduled,
                onSelected: (_) => setState(() {
                  scheduled = true;
                  refresh();
                }),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('整道菜由一人负责', style: Wc.serifTitle(p.ink, size: 21)),
          const SizedBox(height: 6),
          for (final side in [1, 2])
            WcCard(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${side == 1 ? "我" : "搭档"} · 预计动手 ${load(side)} 分钟',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: p.accent,
                      fontSize: 16,
                    ),
                  ),
                  for (final d in widget.menu.where(
                    (d) => owners[d.id] == side,
                  ))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: RecipeThumbnail(dish: d),
                      title: Text(d.name),
                      subtitle: Text(
                        '${d.steps.length} 步 · ${d.estimatedMinutes} 分钟',
                      ),
                      trailing: TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                owners[d.id] = 3 - side;
                                refresh();
                              }),
                        child: Text(side == 1 ? '交给搭档' : '交给我'),
                      ),
                    ),
                  if (!owners.containsValue(side)) const Text('请从另一侧分一道菜过来'),
                ],
              ),
            ),
          const Text('横放手机左右跟做，竖屏上下跟做。点菜名切换手头的菜，计时到点后请检查并确认。'),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: busy || owners.values.toSet().length != 2 ? null : start,
          child: const Text('开始双人跟做'),
        ),
      ),
    );
  }
}
