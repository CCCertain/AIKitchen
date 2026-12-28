part of 'main.dart';

mixin _MealEditing on State<_MealRecipesPage> {
  late MealBrief brief = widget.brief;
  late List<Dish> menu = List.of(widget.menu);
  late List<CookMember> crew = List.of(widget.crew);
  late KitchenEquipment currentEquipment = widget.equipment;
  late ServingPlan preview = widget.preview;
  late DateTime checkedAt = widget.checkedAt;
  late final Timer _clockPulse;
  bool edited = false;

  @override
  void initState() {
    super.initState();
    _clockPulse = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        refreshPreviewIfNeeded();
      }
    });
  }

  @override
  void dispose() {
    _clockPulse.cancel();
    super.dispose();
  }

  // 停留在菜单或从后台返回后，只在跨分钟时重新试排，不改变选菜和分工。
  void refreshPreviewIfNeeded() {
    final now = widget.clock();
    if (now.millisecondsSinceEpoch ~/ minuteMs ==
        checkedAt.millisecondsSinceEpoch ~/ minuteMs) {
      return;
    }
    final plan = _previewFor(brief, menu, now);
    setState(() {
      preview = plan;
      checkedAt = now;
    });
  }

  ServingPlan _previewFor(MealBrief request, List<Dish> selection, DateTime now) =>
      planMealPreview(
        request,
        selection,
        availableFrom: now,
        scheduledAt: _scheduledAt,
        portionBases: kitchen.recipePortionBases,
      );

  DateTime? get _scheduledAt =>
      widget.detectedServeAt ?? (widget.initialScheduled ? brief.serveAt : null);

  String get previewLabel {
    final now = widget.clock();
    final target = _scheduledAt;
    if (target != null && !target.isAfter(now)) return '预约时间已过，请在开饭安排中调整';
    final mode = target == null ? '现在开始' : '预约开饭';
    return '$mode · 预计 ${formatMealDateTime(preview.readyAt, now)} 上桌';
  }

  Map<int, String> get cookNames => CrewRoster.laneNames(crew);

  bool get isManualSplit => brief.dishOwners.isNotEmpty && crew.length >= 2;

  void report(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  int _dishActiveMinutes(Dish dish) => dish.steps
      .where((s) => s.needs.contains('cook'))
      .fold<int>(0, (sum, s) => sum + s.minutes);

  int cookLoad(int lane) {
    if (isManualSplit) {
      return menu
          .where((d) => brief.dishOwners[d.id] == lane)
          .fold<int>(0, (sum, d) => sum + _dishActiveMinutes(d));
    }
    return preview.steps
        .where((step) => step.resources.contains('备餐人 $lane'))
        .fold<int>(0, (sum, step) => sum + step.minutes);
  }

  void _recalculate({
    required MealBrief nextBrief,
    required List<Dish> nextMenu,
    List<CookMember>? nextCrew,
    KitchenEquipment? nextEquipment,
    bool markEdited = true,
  }) {
    final activeCrew = nextCrew ?? crew;
    final activeEquip = nextEquipment ?? currentEquipment;
    final cookCount = math.max(1, activeCrew.length);
    final reconciledOwners =
        nextBrief.dishOwners.isEmpty || cookCount < 2
            ? const <String, int>{}
            : CrewRoster.reconcileDishOwners(
                previousOwners: nextBrief.dishOwners,
                menu: nextMenu,
                cookCount: cookCount,
                previousCrew: crew,
                nextCrew: activeCrew,
                autoFillMissing: true,
              );
    final updated = MealBrief(
      scene: nextBrief.scene,
      people: nextBrief.people,
      count: nextBrief.stapleType != null
          ? nextMenu.where((d) => d.tableRole != TableRole.staple).length
          : nextMenu.length,
      stapleType: nextBrief.stapleType,
      dishOwners: reconciledOwners,
      serveAt: nextBrief.serveAt,
      request: nextBrief.request,
      avoid: nextBrief.avoid,
      cooks: cookCount,
      burners: activeEquip.burners,
      hasWok: activeEquip.wok,
      hasSteamer: activeEquip.steamer,
      hasRiceCooker: activeEquip.riceCooker,
      hasOven: activeEquip.oven,
      hasMicrowave: activeEquip.microwave,
      toolQuantities: activeEquip.toolQuantities,
      cookSkills: CrewRoster.laneSkills(activeCrew),
      inventory: nextBrief.inventory,
      locked: nextBrief.locked,
      favorites: nextBrief.favorites,
      lessLiked: nextBrief.lessLiked,
      cookingHistory: nextBrief.cookingHistory,
      completedRecipeCounts: nextBrief.completedRecipeCounts,
      goal: nextBrief.goal,
      skill: nextBrief.skill,
      savedTaste: nextBrief.savedTaste,
      historyTastes: nextBrief.historyTastes,
      recentSuggestions: nextBrief.recentSuggestions,
      intent: nextBrief.intent,
    );
    try {
      _checkProposal(
        updated,
        widget.candidates,
        nextMenu.map((d) => d.id).toList(),
        fixedCount: updated.count,
      );
      final now = widget.clock();
      final plan = _previewFor(updated, nextMenu, now);
      setState(() {
        checkedAt = now;
        brief = updated;
        menu = nextMenu;
        crew = activeCrew;
        currentEquipment = activeEquip;
        preview = plan;
        if (markEdited) edited = true;
      });
    } on MealProblem catch (e) {
      report(e.message);
    }
  }

  void change(
    List<Dish> next, {
    Set<String>? locks,
    bool keepStaplePlan = false,
  }) {
    final keepPlan = keepStaplePlan && brief.stapleType != null;
    _recalculate(
      nextBrief: brief.copyWith(
        count: keepPlan
            ? next.where((d) => d.tableRole != TableRole.staple).length
            : next.length,
        locked: locks ?? brief.locked,
        clearStapleType: !keepPlan,
      ),
      nextMenu: next,
    );
  }

  void setSplitMode(bool manual) {
    if (crew.length < 2) return;
    final owners = manual
        ? CrewRoster.reconcileDishOwners(
            previousOwners: brief.dishOwners,
            menu: menu,
            cookCount: crew.length,
            autoFillMissing: true,
          )
        : const <String, int>{};
    _recalculate(
      nextBrief: brief.copyWith(dishOwners: owners),
      nextMenu: menu,
      markEdited: false,
    );
  }

  void assignDishOwner(String dishId, int lane) {
    if (lane < 1 || lane > crew.length) return;
    final nextOwners = Map<String, int>.of(brief.dishOwners)..[dishId] = lane;
    _recalculate(
      nextBrief: brief.copyWith(dishOwners: nextOwners),
      nextMenu: menu,
      markEdited: false,
    );
  }

  Future<void> editCrewFromMenu() async {
    final picked = await Navigator.of(context).push<List<CookMember>>(
      MaterialPageRoute(
        builder: (_) => CrewManagementPage(
          initialSelectedIds: crew.map((m) => m.id).toList(),
        ),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final nextEquip = currentEquipment.copyWith(
      cooks: picked.length,
      cookTiers: CrewRoster.laneTiers(picked),
    );
    _recalculate(
      nextBrief: brief,
      nextMenu: menu,
      nextCrew: picked,
      nextEquipment: nextEquip,
      markEdited: false,
    );
  }

  Future<void> pick(int? index) async {
    final kept = List.of(menu);
    if (index != null) kept.removeAt(index);
    final replacingStaple =
        index != null && menu[index].tableRole == TableRole.staple;
    final restrictStapleType = replacingStaple && brief.stapleType != null;
    final options = widget.candidates
        .where(
          (d) =>
              !menu.contains(d) &&
              !kept.any((k) => k.family == d.family) &&
              (!restrictStapleType || d.stapleType == brief.stapleType),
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
                ].join(' ').toLowerCase().contains(query.toLowerCase()),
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
                            '${d.mealCourse.label} · 约 ${d.estimatedMinutes} 分钟',
                          ),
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
    change(kept, keepStaplePlan: restrictStapleType);
  }

  void reroll() {
    final current = menu.map((d) => d.id).toSet();
    final choices = widget.candidates
        .where((d) => brief.locked.contains(d.id) || !current.contains(d.id))
        .toList();
    try {
      change(chooseMenu(brief, choices), keepStaplePlan: true);
    } on MealProblem {
      report('无法整桌替换，请试试单独换菜或减少保留项。');
    }
  }

  Widget editor() {
    final p = WcPalette.of(context);
    return WcCard(
      radius: Wc.radiusLg,
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${brief.people} 人用餐 · ${CrewRoster.summaryNames(crew)} · 约 ${preview.minutes} 分钟',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (i, d) in menu.indexed)
            Builder(
              builder: (context) {
                final kept = brief.locked.contains(d.id);
                final ownerLane = brief.dishOwners[d.id];
                final ownerName =
                    ownerLane != null ? cookNames[ownerLane] : null;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      RecipeThumbnail(dish: d),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                            Text(
                              [
                                d.mealCourse.label,
                                '约 ${d.estimatedMinutes} 分钟',
                                if (ownerName != null) '负责：$ownerName',
                              ].join(' · '),
                              style: TextStyle(
                                fontFamily: Wc.fontSans,
                                fontSize: 12,
                                color: p.inkSoft,
                              ),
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
                          size: 18,
                          color: kept ? p.accent : p.inkSoft,
                        ),
                      ),
                      if (!kept) ...[
                        IconButton(
                          tooltip: '换掉${d.name}',
                          onPressed: () => pick(i),
                          icon: Icon(
                            Icons.swap_horiz_rounded,
                            color: p.inkSoft,
                          ),
                        ),
                        IconButton(
                          tooltip: '移除${d.name}',
                          onPressed: menu.length <= 1
                              ? null
                              : () => change(List.of(menu)..removeAt(i)),
                          icon: Icon(
                            Icons.remove_circle_outline,
                            size: 19,
                            color: p.inkSoft,
                          ),
                        ),
                      ] else
                        Text(
                          '已保留',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.accent,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          Divider(height: 16, color: p.line),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              TextButton.icon(
                onPressed: menu.length >= 8 ? null : () => pick(null),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('加一道'),
              ),
              TextButton.icon(
                onPressed: menu.every((d) => brief.locked.contains(d.id))
                    ? null
                    : reroll,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('换一桌'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 任务 07：统一人员分工卡（1 人自动单人并行，2 人及以上无缝切换智能分工 / 自主分工）
  Widget crewDivisionSection() {
    final p = WcPalette.of(context);
    return WcCard(
      radius: Wc.radiusLg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '备餐分工 · ${CrewRoster.modeLabel(crew.length)}',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      CrewRoster.summaryNames(crew),
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        color: p.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const ValueKey('menu-edit-crew-btn'),
                onPressed: editCrewFromMenu,
                icon: const Icon(Icons.people_outline_rounded, size: 17),
                label: const Text('调整人员'),
              ),
            ],
          ),
          if (crew.length >= 2) ...[
            const SizedBox(height: 12),
            WcLiquidSegmented(
              key: const ValueKey('menu-division-mode-segmented'),
              options: const ['智能分工', '自主分工'],
              index: isManualSplit ? 1 : 0,
              height: 38,
              radius: 20,
              accentActiveText: true,
              onChanged: (i) => setSplitMode(i == 1),
            ),
            const SizedBox(height: 12),
            if (!isManualSplit) ...[
              Text(
                '系统已结合各位专长、厨具数量与并行窗口自动排程：',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 12.5,
                  color: p.inkSoft,
                ),
              ),
              const SizedBox(height: 10),
              for (var lane = 1; lane <= crew.length; lane++) ...[
                if (lane > 1) const SizedBox(height: 8),
                Row(
                  children: [
                    CookAvatarBadge(member: crew[lane - 1], size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        crew[lane - 1].name,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    Text(
                      '预计动手 ${cookLoad(lane)} 分钟',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ] else ...[
              Text(
                '为每道菜指定负责人，系统仍会自动协调锅具冲突与并行时间：',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 12.5,
                  color: p.inkSoft,
                ),
              ),
              const SizedBox(height: 10),
              // 各人员负载概览胶囊
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var lane = 1; lane <= crew.length; lane++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.subtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.line),
                      ),
                      child: Text(
                        '${crew[lane - 1].name} · ${cookLoad(lane)} 分',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              for (final (idx, dish) in menu.indexed) ...[
                if (idx > 0) Divider(height: 14, color: p.line),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        dish.name,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (var lane = 1; lane <= crew.length; lane++)
                          ChoiceChip(
                            key: ValueKey('assign-${dish.id}-$lane'),
                            label: Text(
                              crew[lane - 1].name,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: brief.dishOwners[dish.id] == lane,
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => assignDishOwner(dish.id, lane),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}
