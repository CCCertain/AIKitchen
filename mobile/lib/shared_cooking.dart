part of 'cooking_session.dart';

/// 同一餐的智能与自主分工共用一套操作。计时、占用、交接全部由
/// CookingPage 执行，组件只保留各人的查看位置与放大状态。
class SharedCooking extends StatefulWidget {
  const SharedCooking._(this._state, {
    required this.tasks,
    required this.graph,
    required this.menu,
    required this.facts,
    required this.now,
    required this.resources,
    required this.windows,
    required this.assignee,
    required this.suggested,
    required this.ready,
    required this.canStartForSide,
    required this.act,
    required this.openTask,
    required this.openSettings,
    required this.openSchedule,
    required this.cookNames,
    required this.cooks,
  });

  final List<DishTask> tasks;
  final TableCooking graph;
  final List<Dish> menu;
  final Map<String, dynamic> facts;
  final int now;
  final Map<String, List<String>> resources;
  final Map<String, ActualWindow> windows;
  final int? Function(DishTask) assignee;
  final bool Function(DishTask) suggested;
  final bool Function(DishTask) ready;
  /// 未开工任务能否由指定工位（side 对应的人手）在当前实际占用下开始。
  final bool Function(DishTask task, int side) canStartForSide;
  final void Function(DishTask, String, int) act;
  final ValueChanged<String> openTask;
  final VoidCallback openSettings;
  final VoidCallback openSchedule;
  final Map<int, String> cookNames;
  final int cooks;
  final _PanelState _state;

  @override
  State<SharedCooking> createState() => _SharedCookingState();
}

int _secondsLeft(Map fact, int now) {
  final ms = fact['status'] == 'paused'
      ? fact['remaining'] as int
      : (fact['deadline'] as int) - now;
  return math.max(0, (ms / _second).ceil());
}

class _PanelState {
  final selected = <int, String>{};
  final frame = <String, int>{};
  final zoom = <String>{};
}

class _SharedCookingState extends State<SharedCooking> {
  Map<int, String> get _selected => widget._state.selected;
  Map<String, int> get _frame => widget._state.frame;
  Set<String> get _zoom => widget._state.zoom;

  String name(int side) => widget.cookNames[side] ?? '备餐人 $side';
  String dishId(DishTask t) => widget.graph.dishIds(t).first;
  Map? fact(DishTask t) => widget.facts[t.id] as Map?;
  bool active(DishTask t) =>
      const {'running', 'paused'}.contains(fact(t)?['status']);
  bool due(DishTask t) =>
      fact(t)?['status'] == 'running' &&
      _secondsLeft(fact(t)!, widget.now) == 0;

  // 有人盯火时不会被同一人的后台倒计时挡住。无人的第一步交给
  // 下一位操作该菜的厨师看管，不把所有被动计时归给一号位。
  int owner(DishTask task) {
    final assigned = widget.assignee(task);
    if (assigned != null) return assigned;
    for (final other in widget.graph.tasks) {
      if (dishId(task) == dishId(other) && needsCook(other.recipe)) {
        final cook = widget.assignee(other);
        if (cook != null) return cook;
      }
    }
    return widget.graph.tasks.indexWhere((t) => t.id == task.id) %
            widget.cooks +
        1;
  }

  int rank(DishTask task) {
    if (due(task)) return 0;
    if (active(task) && needsCook(task.recipe)) return 1;
    if (widget.suggested(task)) return 2;
    if (widget.ready(task)) return 3;
    if (active(task)) return 4;
    return 5;
  }

  String status(DishTask task) {
    if (due(task)) return '到点检查';
    if (fact(task)?['status'] == 'paused') return '已暂停';
    if (active(task)) return '进行中';
    if (widget.ready(task)) return '现在做';
    return '${_time(widget.windows[task.id]!.start)} 计划';
  }

  Future<void> choose(int side, List<DishTask> tasks, DishTask current) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .73,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: Text('${name(side)}的工序')),
              for (final task in tasks)
                ListTile(
                  key: ValueKey('choose-step-${task.id}'),
                  selected: task.id == current.id,
                  title: Text(task.dish),
                  subtitle: Text(
                    '${status(task)} · ${formatStepTitle(task.recipe.title)}',
                  ),
                  trailing: Icon(due(task) ? Icons.alarm : Icons.chevron_right),
                  onTap: () => Navigator.pop(context, task.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && selected != null) setState(() => _selected[side] = selected);
  }

  Widget panel(int side, List<DishTask> tasks, {required bool wide}) {
    final p = WcPalette.of(context);
    final tone = [p.accent, p.success, p.slate, p.brass][(side - 1) % 4];
    final key = ValueKey('team-side-$side');
    if (tasks.isEmpty) {
      return WcCard(
        key: key,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name(side), style: Wc.serifTitle(tone, size: 19)),
              const SizedBox(height: 6),
              Text('暂时没有待做工序', style: TextStyle(color: p.inkSoft)),
            ],
          ),
        ),
      );
    }
    final task =
        tasks.where((t) => t.id == _selected[side]).firstOrNull ?? tasks.first;
    final dish = widget.menu.where((d) => d.id == dishId(task)).firstOrNull;
    final actions = <({String taskId, String title, String detail})>[];
    for (final step in widget.graph.tasks.where(
      (t) => dishId(t) == dishId(task),
    )) {
      final start = actions.length;
      for (final g
          in widget.graph.instructions[step.id] ??
              const <CookingInstruction>[]) {
        if (g.title == '这道菜的用量' || g.title == '接着开始计时') continue;
        actions.add((taskId: step.id, title: g.title, detail: g.detail));
      }
      if (actions.length == start) {
        actions.add((
          taskId: step.id,
          title: step.recipe.title,
          detail: '按菜谱操作，完成后再确认。',
        ));
      }
    }
    final current = actions.indexWhere((a) => a.taskId == task.id);
    final index = (_frame[task.id] ?? current).clamp(0, actions.length - 1);
    final action = actions[index];
    final preview = action.taskId != task.id;
    final originals =
        dish?.profile?.directions
            .where((d) => d.title == action.title)
            .toList() ??
        [];
    final match = originals.where((d) => d.detail == action.detail).firstOrNull;
    final image =
        (match ?? (originals.length == 1 ? originals.first : null))?.image;
    final zoom = _zoom.contains(task.id);
    final paused = fact(task)?['status'] == 'paused';
    final running = active(task);
    final slot = widget.windows[task.id]!;
    final ready = widget.ready(task);
    final otherActive = tasks
        .where((t) => t.id != task.id && active(t))
        .toList()
      ..sort(
        (a, b) =>
            _secondsLeft(fact(a)!, widget.now)
                .compareTo(_secondsLeft(fact(b)!, widget.now)),
      );
    final hasDueAlert = otherActive.any(due);
    final duration = recipeTimerClock(
      math.max(1, (slot.end - slot.start) ~/ _second),
    );
    final clock = running
        ? recipeTimerClock(_secondsLeft(fact(task)!, widget.now))
        : '';
    final label = preview
        ? '返回当前步骤'
        : running
        ? (paused
              ? '继续计时'
              : widget.graph.handoff(task, widget.facts, widget.resources) !=
                    null
              ? '确认并开始计时'
              : due(task)
              ? '检查并确认完成'
              : task.recipe.needs.contains('wok') && needsCook(task.recipe)
              ? '出锅并交锅'
              : '确认完成')
        : ready
        ? (canAutoHandoffOnStart(task, widget.graph)
              ? '开始并自动计时'
              : '开始 · $duration')
        : taskParents(
            task,
            widget.graph.dependencies,
          ).any((id) => widget.facts[id]?['status'] != 'done')
        ? '等待前一步'
        : '等待人手或厨具';
    final urgent = due(task) || hasDueAlert;
    final color = urgent ? p.danger : tone;
    final compact = MediaQuery.sizeOf(context).height < 500;

    Widget buildImage() => GestureDetector(
      key: ValueKey('zoom-$side'),
      onTap: () => setState(() {
        _selected[side] = task.id;
        if (!_zoom.add(task.id)) _zoom.remove(task.id);
      }),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            fit: StackFit.expand,
            children: [
              InteractiveViewer(
                key: ValueKey('${task.id}-$index-$zoom'),
                panEnabled: zoom,
                scaleEnabled: zoom,
                child: dish == null
                    ? Center(child: Icon(Icons.restaurant_menu, color: tone))
                    : image == null
                    ? RecipePhoto(
                        dish: dish,
                        height: constraints.maxHeight.isFinite
                            ? constraints.maxHeight
                            : 140,
                      )
                    : RecipeImage(
                        dish.id,
                        image,
                        height: constraints.maxHeight.isFinite
                            ? constraints.maxHeight
                            : 140,
                      ),
              ),
              Positioned(
                bottom: 5,
                right: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      zoom ? Icons.fullscreen_exit : Icons.fullscreen,
                      size: 21,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              if (image == null)
                const Positioned(
                  top: 5,
                  left: 5,
                  child: ColoredBox(
                    color: Colors.black54,
                    child: Text(
                      ' 菜品图 ',
                      style: TextStyle(fontSize: 11, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    Widget buildText() => InkWell(
      key: ValueKey('live-step-${task.id}'),
      onTap: () => widget.openTask(task.id),
      child: SingleChildScrollView(
        key: ValueKey('${task.id}:$index'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    '${status(task)} · ${name(side)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.suggested(task)) ...[
                  const SizedBox(width: 5),
                  Container(
                    key: ValueKey('parallel-badge-${task.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: p.slate.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '可并行',
                      style: TextStyle(color: p.slate, fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
                Icon(Icons.chevron_right, size: 16, color: p.inkSoft),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '${preview ? '预览 · ' : ''}${formatStepTitle(action.title)}',
              style: Wc.serifTitle(p.ink, size: 17),
            ),
            const SizedBox(height: 4),
            Text(
              action.detail,
              style: TextStyle(fontSize: 14, height: 1.4, color: p.inkSoft),
            ),
          ],
        ),
      ),
    );

    return WcCard(
      key: key,
      padding: EdgeInsets.fromLTRB(10, compact ? 2 : 6, 10, 8),
      radius: 20,
      borderColor: color.withValues(alpha: urgent ? .80 : .28),
      child: Column(
        children: [
          SizedBox(
            height: 42,
            child: Row(
              children: [
                Flexible(
                  flex: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      name(side),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: tone,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 7,
                  child: InkWell(
                    key: ValueKey('team-choose-$side'),
                    onTap: () => choose(side, tasks, task),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            task.dish,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Wc.serifTitle(p.ink, size: 16),
                          ),
                        ),
                        if (tasks.length > 1)
                          Icon(Icons.expand_more, size: 17, color: p.inkSoft),
                      ],
                    ),
                  ),
                ),
                arrow(side, task, index, -1, actions.length),
                Text(
                  '${index + 1}/${actions.length}',
                  style: TextStyle(color: p.inkSoft, fontSize: 12),
                ),
                arrow(side, task, index, 1, actions.length),
              ],
            ),
          ),
          Expanded(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 4, child: buildImage()),
                      if (!zoom) ...[
                        const SizedBox(width: 10),
                        Expanded(flex: 6, child: buildText()),
                      ],
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: zoom ? 10 : 5, child: buildImage()),
                      if (!zoom) ...[
                        const SizedBox(height: 8),
                        Expanded(flex: 6, child: buildText()),
                      ],
                    ],
                  ),
          ),
          if (otherActive.isNotEmpty) ...[
            const SizedBox(height: 4),
            InkWell(
              key: ValueKey('running-timer-strip-$side'),
              onTap: () => setState(() => _selected[side] = otherActive.first.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      hasDueAlert ? Icons.notifications_active : Icons.timer_outlined,
                      size: 15,
                      color: hasDueAlert ? p.danger : p.inkSoft,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        otherActive
                            .take(2)
                            .map(
                              (t) => due(t)
                                  ? '${t.recipe.title} 到点检查 ›'
                                  : '${t.recipe.title} ${recipeTimerClock(_secondsLeft(fact(t)!, widget.now))}',
                            )
                            .join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: hasDueAlert ? p.danger : p.inkSoft,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          SizedBox(
            height: 44,
            child: Row(
              children: [
                if (running && !preview) ...[
                  InkWell(
                    onTap: () => widget.act(task, 'extend', side),
                    child: SizedBox(
                      width: 78,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${due(task)
                              ? '到点检查'
                              : paused
                              ? '暂停 $clock'
                              : clock}\n+5 分钟',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: color, fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                  if (!paused)
                    IconButton(
                      tooltip: '暂停',
                      onPressed: () => widget.act(task, 'pause', side),
                      icon: Icon(Icons.pause, color: color),
                    ),
                ],
                Expanded(
                  child: FilledButton(
                    key: ValueKey('team-act-$side'),
                    style: FilledButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor:
                          ThemeData.estimateBrightnessForColor(color) ==
                              Brightness.dark
                          ? Colors.white
                          : Wc.obsidian,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: preview
                        ? () => setState(() => _frame.remove(task.id))
                        : running || ready
                        ? () => widget.act(
                            task,
                            running ? (paused ? 'resume' : 'done') : 'start',
                            side,
                          )
                        : null,
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget arrow(int side, DishTask task, int i, int delta, int count) {
    final next = i + delta;
    return SizedBox(
      width: 36,
      child: IconButton(
        key: ValueKey('team-$side-$delta'),
        tooltip: delta > 0 ? '下一张' : '上一张',
        padding: EdgeInsets.zero,
        icon: Icon(delta > 0 ? Icons.chevron_right : Icons.chevron_left),
        onPressed: next < 0 || next >= count
            ? null
            : () => setState(() {
                _selected[side] = task.id;
                _frame[task.id] = next;
              }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final groups = List.generate(widget.cooks, (_) => <DishTask>[]);
    final readyLoad = List<int>.filled(widget.cooks, 0);
    // widget.tasks 已按可开工优先级与计划开始时间排序，按此顺序做确定性的动态派单。
    for (final task in widget.tasks) {
      if (const {'done', 'cancelled'}.contains(fact(task)?['status'])) continue;
      final plannedOwner = owner(task).clamp(1, widget.cooks);
      if (active(task)) {
        groups[plannedOwner - 1].add(task);
        continue;
      }
      // 未开工任务只派给一个「当前真能开工」的工位：优先分给手头可开工任务最少的空闲人，
      // 避免两个人同时看到同一张主卡去抢同一道菜，也避免计划负责人正忙时其他人接不了活。
      final startableSides = [
        for (var s = 1; s <= widget.cooks; s++)
          if (widget.canStartForSide(task, s)) s,
      ];
      var targetSide = plannedOwner;
      if (startableSides.isNotEmpty) {
        startableSides.sort((a, b) {
          final loadCmp = readyLoad[a - 1].compareTo(readyLoad[b - 1]);
          if (loadCmp != 0) return loadCmp;
          final aPref = a == plannedOwner ? 0 : 1;
          final bPref = b == plannedOwner ? 0 : 1;
          if (aPref != bPref) return aPref.compareTo(bPref);
          return a.compareTo(b);
        });
        targetSide = startableSides.first;
        readyLoad[targetSide - 1]++;
      }
      groups[targetSide - 1].add(task);
    }
    for (final group in groups) {
      group.sort((a, b) {
        final diff = rank(a) - rank(b);
        return diff == 0
            ? widget.windows[a.id]!.start.compareTo(widget.windows[b.id]!.start)
            : diff;
      });
    }
    return Column(
      children: [
        if (MediaQuery.sizeOf(context).height >= 500)
          SizedBox(
            height: 36,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Flexible(
                  child: TextButton.icon(
                    onPressed: widget.openSchedule,
                    icon: Icon(Icons.schedule, size: 16, color: p.inkSoft),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('按时间看'),
                    ),
                  ),
                ),
                Flexible(
                  child: TextButton.icon(
                    key: const ValueKey('meal-settings-tile'),
                    onPressed: widget.openSettings,
                    icon: Icon(
                      Icons.restaurant_menu,
                      size: 16,
                      color: p.inkSoft,
                    ),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('菜单与本餐设置'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 560 && box.maxWidth > box.maxHeight;
              final length = wide ? box.maxWidth : box.maxHeight;
              final count = groups.length;
              final extent = math.max(
                wide ? 286.0 : (count == 1 ? 380.0 : 310.0),
                (length - 8) / count,
              );
              return SingleChildScrollView(
                scrollDirection: wide ? Axis.horizontal : Axis.vertical,
                padding: const EdgeInsets.all(4),
                child: Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  children: [
                    for (var i = 0; i < count; i++)
                      SizedBox(
                        width: wide ? extent : box.maxWidth - 8,
                        height: wide
                            ? math.max(160, box.maxHeight - 8)
                            : extent,
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: panel(i + 1, groups[i], wide: wide),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 每个真实工位只出现一次。计划只能决定空闲时可定位的下一步，
/// 运行、暂停和到点一律依据实际占用，不能把到点当作空闲。
class _EquipmentRail extends StatelessWidget {
  const _EquipmentRail({
    required this.tasks,
    required this.resources,
    required this.windows,
    required this.facts,
    required this.now,
    required this.assignee,
    required this.cookNames,
    required this.onOpen,
  });
  final List<DishTask> tasks;
  final Map<String, List<String>> resources;
  final Map<String, ActualWindow> windows;
  final Map<String, dynamic> facts;
  final int now;
  final int? Function(DishTask) assignee;
  final Map<int, String> cookNames;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final lanes = {
      for (final entry in resources.entries)
        if (entry.key != 'cook' && !entry.key.startsWith('owner_'))
          for (final lane in entry.value) lane: entry.key,
    };
    if (lanes.isEmpty) return const SizedBox.shrink();
    final active = <String, DishTask>{};
    final next = <String, DishTask>{};
    for (final task in tasks) {
      final fact = facts[task.id] as Map?;
      if (fact == null) {
        for (final lane in windows[task.id]!.lanes) {
          if (!next.containsKey(lane) ||
              windows[task.id]!.start < windows[next[lane]!.id]!.start) {
            next[lane] = task;
          }
        }
      } else if (fact['status'] == 'running' || fact['status'] == 'paused') {
        for (final lane in (fact['lanes'] as List).whereType<String>()) {
          active[lane] = task;
        }
      }
    }
    int rank(String lane) {
      final task = active[lane];
      if (task == null) return next[lane] == null ? 3 : 2;
      final fact = facts[task.id] as Map;
      return fact['status'] == 'running' && _secondsLeft(fact, now) == 0
          ? 0
          : 1;
    }

    final order = lanes.keys.toList();
    final sorted = order.toList()
      ..sort((a, b) {
        final diff = rank(a) - rank(b);
        return diff == 0 ? order.indexOf(a) - order.indexOf(b) : diff;
      });
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    Widget tile(String lane) {
      final kind = lanes[lane]!;
      final task = active[lane];
      final fact = task == null ? null : facts[task.id] as Map;
      final paused = fact?['status'] == 'paused';
      final seconds = fact == null ? 0 : _secondsLeft(fact, now);
      final due = fact != null && seconds == 0 && !paused;
      final color = due
          ? p.danger
          : paused
          ? p.brass
          : task != null
          ? p.success
          : p.inkSoft;
      final assigned = task == null ? null : assignee(task);
      final user = assigned == null
          ? ''
          : cookNames[assigned] ?? '备餐人 $assigned';
      final status = task == null
          ? '空闲'
          : due
          ? '到点检查'
          : '${paused ? '已暂停' : '使用中'} ${recipeTimerClock(seconds)}';
      final dish = task == null
          ? ''
          : [if (user.isNotEmpty) user, task.dish].join(' · ');
      final target = task ?? next[lane];
      final icon = switch (kind) {
        'sink' => Icons.water_drop_outlined,
        'prep_bowl' => Icons.rice_bowl_outlined,
        'air_fryer' => Icons.air,
        'frying_pan' => Icons.local_dining_outlined,
        'pressure_cooker' => Icons.av_timer,
        'blender' => Icons.blender_outlined,
        'kettle' => Icons.coffee_outlined,
        _ => null,
      };
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: fact == null ? p.glass : color.withValues(alpha: .11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: fact == null ? p.glassEdge : color.withValues(alpha: .45),
            ),
          ),
          child: InkWell(
            key: ValueKey('cookware-$lane'),
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              if (target != null) {
                onOpen(target.id);
              } else {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text('$lane 空闲，本餐暂无后续安排。')));
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null)
                    Icon(icon, color: color, size: 26)
                  else
                    CustomPaint(
                      size: const Size.square(31),
                      painter: _CookwareLogoPainter(
                        kind: kind,
                        active: fact != null,
                        expired: due,
                        isDark: p.isDark,
                        accent: color,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lane,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (task != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: 142 * scale),
                          child: Text(
                            dish,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.inkSoft,
                              fontSize: 12,
                              height: 1.25,
                            ),
                          ),
                        ),
                      Text(
                        status,
                        key: due ? ValueKey('cookware-alert-$lane') : null,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          height: 1.25,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SizedBox(
        height: math.max(62, 48 * scale + 18),
        child: SingleChildScrollView(
          key: const ValueKey('cookware-rail'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final lane in sorted) tile(lane)],
          ),
        ),
      ),
    );
  }
}
