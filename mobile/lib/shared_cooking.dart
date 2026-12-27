part of 'cooking_session.dart';

const _teamColors = [
  Color(0xffefb893),
  Color(0xffb2d9c5),
  Color(0xffb8c2ef),
  Color(0xffe5c07b),
  Color(0xffe0a8b8),
  Color(0xffa6d8e6),
];

class SharedCooking extends StatefulWidget {
  const SharedCooking({
    super.key,
    required this.tasks,
    required this.graph,
    required this.owners,
    required this.menu,
    required this.facts,
    required this.now,
    required this.resources,
    required this.ready,
    required this.act,
    required this.exit,
    this.cookNames = const {},
    this.cooks = 2,
  });
  final List<DishTask> tasks;
  final TableCooking graph;
  final Map<String, int> owners;
  final List<Dish> menu;
  final Map<String, dynamic> facts;
  final int now;
  final Map<String, List<String>> resources;
  final bool Function(DishTask) ready;
  final void Function(DishTask, String) act;
  final VoidCallback exit;
  final Map<int, String> cookNames;
  final int cooks;
  @override
  State<SharedCooking> createState() => _SharedCookingState();
}

class _SharedCookingState extends State<SharedCooking> {
  final _selected = <int, String>{};
  final _frame = <String, int>{};
  final _zoom = <String>{};
  String _cookName(int side) {
    final named = widget.cookNames[side]?.trim();
    if (named != null && named.isNotEmpty) return named;
    return '备餐人 $side';
  }

  Color _cookColor(int side) =>
      _teamColors[(side - 1).clamp(0, 99) % _teamColors.length];

  List<int> get _sides {
    final total = math.max(
      widget.cooks,
      widget.owners.values.fold<int>(2, math.max),
    );
    return [for (var i = 1; i <= total; i++) i];
  }

  String dishId(DishTask t) => widget.graph.dishIds(t).first;
  int owner(DishTask t) => widget.owners[dishId(t)] ?? 1;
  Map? fact(DishTask t) => widget.facts[t.id] as Map?;
  bool active(DishTask t) =>
      const ['running', 'paused'].contains(fact(t)?['status']);
  bool finished(DishTask t) =>
      const ['done', 'cancelled'].contains(fact(t)?['status']);
  int remaining(DishTask t) {
    final f = fact(t)!;
    final ms = f['status'] == 'paused'
        ? f['remaining'] as int
        : (f['deadline'] as int) - widget.now;
    return math.max(0, (ms / 1000).ceil());
  }

  String clock(DishTask t) =>
      remaining(t) == 0 ? '到点检查' : recipeTimerClock(remaining(t));
  List<DishTask> queue(int side) =>
      widget.tasks.where((t) => owner(t) == side && !finished(t)).toList();
  Widget panel(int side) {
    final color = _cookColor(side);
    final list = queue(side);
    if (list.isEmpty) {
      return Center(
        child: Text(
          '${_cookName(side)} · 已完成',
          style: TextStyle(color: color, fontSize: 20),
        ),
      );
    }
    final task =
        list.where((t) => t.id == _selected[side]).firstOrNull ?? list.first;
    final dish = widget.menu.firstWhere((d) => d.id == dishId(task));
    // Navigation covers the whole dish. Previewing a different task cannot
    // start or finish that task, even when it uses the same appliance.
    final actions = <({String taskId, String title, String detail})>[];
    for (final step in widget.graph.tasks.where((t) => dishId(t) == dish.id)) {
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
        dish.profile?.directions
            .where((d) => d.title == action.title)
            .toList() ??
        [];
    final match = originals.where((d) => d.detail == action.detail).firstOrNull;
    final image =
        (match ?? (originals.length == 1 ? originals.first : null))?.image;
    final zoom = _zoom.contains(task.id);
    final paused = fact(task)?['status'] == 'paused';
    final running = active(task);
    final ready = widget.ready(task);
    final needs = task.recipe.needs;
    final blocking = widget.tasks
        .where(
          (t) =>
              active(t) &&
              needs.any(
                (n) =>
                    widget.resources[n]?.any(
                      (lane) => (fact(t)!['lanes'] as List).contains(lane),
                    ) ??
                    false,
              ),
        )
        .firstOrNull;
    final label = preview
        ? "返回当前步骤"
        : running
        ? (paused
              ? '继续计时'
              : widget.graph.handoff(task, widget.facts, widget.resources) != null
              ? '确认并开始计时'
              : remaining(task) == 0
              ? '检查并确认完成'
              : needs.contains('wok') && needsCook(task.recipe)
              ? '出锅并交锅'
              : '确认完成')
        : ready
        ? '开始 · ${task.recipe.minutes} 分钟'
        : blocking == null
        ? '等待前一步'
        : '等待${_cookName(owner(blocking))}完成';
    final heads = <String, DishTask>{};
    for (final t in list) {
      heads.putIfAbsent(dishId(t), () => t);
    }
    final alert = list
        .where((t) => active(t) && remaining(t) == 0 && t.id != task.id)
        .firstOrNull;
    return Container(
      key: ValueKey('team-side-$side'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 9),
      color: const Color(0xff25231f),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    _cookName(side),
                    style: TextStyle(color: color, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: InkWell(
                    onTap: heads.length < 2
                        ? null
                        : () => setState(() {
                            final choices = heads.values.toList();
                            _selected[side] =
                                choices[(choices.indexWhere(
                                              (t) => t.id == task.id,
                                            ) +
                                            1) %
                                        choices.length]
                                    .id;
                          }),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            dish.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (heads.length > 1)
                          const Icon(
                            Icons.swap_horiz,
                            size: 18,
                            color: Colors.white70,
                          ),
                      ],
                    ),
                  ),
                ),
                arrow(side, task, index, -1, actions.length),
                Text(
                  '${index + 1}/${actions.length}',
                  style: const TextStyle(color: Colors.white70),
                ),
                arrow(side, task, index, 1, actions.length),
              ],
            ),
          ),
          if (alert != null)
            InkWell(
              onTap: () => setState(() => _selected[side] = alert.id),
              child: Text(
                '${alert.dish} 到点，点此检查',
                style: TextStyle(color: color),
              ),
            ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 4,
                  child: GestureDetector(
                    key: ValueKey('zoom-$side'),
                    onTap: () => setState(() {
                      if (!_zoom.add(task.id)) _zoom.remove(task.id);
                    }),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: InteractiveViewer(
                            key: ValueKey('${task.id}-$index-$zoom'),
                            panEnabled: zoom,
                            scaleEnabled: zoom,
                            child: image == null
                                ? RecipePhoto(dish: dish)
                                : RecipeImage(dish.id, image),
                          ),
                        ),
                        Positioned(
                          bottom: 4,
                          right: 4,
                          child: ColoredBox(
                            color: Colors.black54,
                            child: Icon(
                              zoom ? Icons.fullscreen_exit : Icons.fullscreen,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (image == null)
                          const Positioned(
                            top: 4,
                            left: 4,
                            child: ColoredBox(
                              color: Colors.black54,
                              child: Text(
                                ' 菜品图 ',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (!zoom) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(
                      key: ValueKey('${task.id}:$index'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preview
                                ? '预览 · ${formatStepTitle(action.title)}'
                                : formatStepTitle(action.title),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            action.detail,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.45,
                              color: Color(0xfff4f1ea),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 7),
          SizedBox(
            height: 46,
            child: Row(
              children: [
                if (running) ...[
                  InkWell(
                    onTap: () => widget.act(task, 'extend'),
                    child: Text(
                      '${clock(task)}\n+5 分钟',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: color, fontSize: 12),
                    ),
                  ),
                  if (!paused)
                    IconButton(
                      tooltip: '暂停',
                      onPressed: () => widget.act(task, 'pause'),
                      icon: const Icon(Icons.pause, color: Colors.white),
                    ),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: FilledButton(
                    key: ValueKey('team-act-$side'),
                    style: FilledButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: const Color(0xff25231f),
                      disabledBackgroundColor: Colors.white12,
                      disabledForegroundColor: Colors.white70,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    onPressed: preview
                        ? () => setState(() => _frame.remove(task.id))
                        : !running && !ready
                        ? null
                        : () {
                            if (running && !paused) _selected.remove(side);
                            widget.act(
                              task,
                              !running
                                  ? 'start'
                                  : paused
                                  ? 'resume'
                                  : 'done',
                            );
                          },
                    child: FittedBox(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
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
      width: 32,
      child: IconButton(
        key: ValueKey('team-$side-$delta'),
        padding: EdgeInsets.zero,
        icon: Icon(delta > 0 ? Icons.chevron_right : Icons.chevron_left),
        color: Colors.white,
        disabledColor: Colors.white24,
        onPressed: next < 0 || next >= count
            ? null
            : () => setState(() => _frame[task.id] = next),
      ),
    );
  }

  Widget tool(String kind, String title, IconData icon) {
    final lanes = widget.resources[kind] ?? [];
    final users = widget.tasks
        .where(
          (t) => active(t) && (fact(t)!['lanes'] as List).any(lanes.contains),
        )
        .toList();
    final current = users.firstOrNull;
    final tint = current == null
        ? Colors.white60
        : _cookColor(owner(current));
    return Expanded(
      child: InkWell(
        onTap: () {
          if (current != null) {
            setState(() => _selected[owner(current)] = current.id);
          }
          final next = widget.tasks
              .where(
                (t) =>
                    !active(t) && !finished(t) && t.recipe.needs.contains(kind),
              )
              .firstOrNull;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 2),
                content: Text(
                  [
                    title,
                    if (users.isEmpty) lanes.isEmpty ? '未配置' : '空闲',
                    for (final t in users)
                      '${_cookName(owner(t))} · ${t.dish} ${clock(t)}',
                    if (next != null) '下一道 ${next.dish}',
                  ].join('  '),
                ),
              ),
            );
        },
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: tint, size: 23),
            const SizedBox(width: 6),
            Flexible(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  FittedBox(
                    child: Text(
                      current == null
                          ? lanes.isEmpty
                                ? '未配置'
                                : '空闲'
                          : '${_cookName(owner(current))} · ${fact(current)?['status'] == 'paused' ? '暂停' : clock(current)}',
                      style: TextStyle(fontSize: 12, color: tint),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final sides = _sides;
    return Scaffold(
      backgroundColor: const Color(0xff1c1b18),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                children: [
                  for (var i = 0; i < sides.length; i++) ...[
                    if (i > 0)
                      SizedBox(width: wide ? 1 : null, height: wide ? null : 1),
                    Expanded(child: panel(sides[i])),
                  ],
                ],
              ),
            ),
            SizedBox(
              height: 58,
              child: Row(
                children: [
                  IconButton(
                    tooltip: '步骤列表',
                    onPressed: widget.exit,
                    icon: const Icon(Icons.list_alt, color: Colors.white70),
                  ),
                  tool('wok', '炒锅', Icons.soup_kitchen_outlined),
                  tool('steamer', '蒸锅', Icons.kitchen_outlined),
                  tool('rice_cooker', '电饭煲', Icons.rice_bowl_outlined),
                  tool('board', '菜板', Icons.cut),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
