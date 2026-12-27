import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart' show recipeById, isPublishedRecipe;
import 'recipe_step_visual.dart' show RecipeImage;
import 'serving_plan.dart';
import 'step_title_formatter.dart';
import 'table_cooking.dart';
import 'wechef_theme.dart';

/// Only the person actually assigned to a step goes in this person's list.
/// An automatic timer always stays in a separate, shared list.
class CookJob {
  const CookJob({
    required this.id,
    required this.dish,
    required this.action,
    required this.window,
    required this.status,
    this.urgent = false,
    this.inProgress = false,
    this.ready = false,
  });

  final String id;
  final String dish;
  final String action;
  final ActualWindow window;
  final String status;
  final bool urgent;
  final bool inProgress;
  final bool ready;

  String? get cook =>
      window.lanes.where((s) => s.startsWith('备餐人 ')).firstOrNull;
  String get tools => window.lanes.where((s) => s != cook).join(' · ');
  int get _priority => urgent
      ? 0
      : inProgress
      ? 1
      : ready
      ? 2
      : 3;

  static int compare(CookJob a, CookJob b) {
    final priority = a._priority.compareTo(b._priority);
    if (priority != 0) return priority;
    final start = a.window.start.compareTo(b.window.start);
    return start == 0 ? a.id.compareTo(b.id) : start;
  }
}

Iterable<CookingInstruction> _actions(List<CookingInstruction> guide) =>
    guide.where((s) => s.title != '这道菜的用量' && s.title != '接着开始计时');

int viewedAction(BuildContext context, String id) =>
    PageStorage.maybeOf(context)
            ?.readState(context, identifier: 'guide-position-$id')
        as int? ??
    0;

String cookingAction(
  String fallback,
  List<CookingInstruction>? guide, {
  int index = 0,
}) {
  final first = guide == null
      ? null
      : _actions(guide).elementAtOrNull(index) ?? guide.firstOrNull;
  if (first == null) return formatStepTitle(fallback);
  if (!const {
    '用锅烹调',
    '备菜与处理',
    '清洗切配',
    '切配食材',
    '隔水蒸制',
    '混合拌匀',
    '电饭锅烹调',
  }.contains(first.title)) {
    return formatStepTitle(first.title);
  }
  final line = first.detail.trim().split(RegExp('[。；\\n]')).first.trim();
  return line.isEmpty ? formatStepTitle(fallback) : formatStepTitle(line);
}

String cookClock(int millis) {
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}';
}

String cookInterval(ActualWindow slot) {
  final start = DateTime.fromMillisecondsSinceEpoch(slot.start);
  final end = DateTime.fromMillisecondsSinceEpoch(slot.end);
  final tomorrow = start.day != end.day ? '次日 ' : '';
  return '${cookClock(slot.start)}–$tomorrow${cookClock(slot.end)}';
}

class CookAssignments extends StatelessWidget {
  const CookAssignments({
    super.key,
    required this.cooks,
    required this.displayName,
    required this.jobs,
    required this.openStep,
    this.preview = false,
  });
  final List<String> cooks;
  final String Function(String) displayName;
  final List<CookJob> jobs;
  final ValueChanged<String> openStep;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final groups = <String?, List<CookJob>>{};
    for (final job in jobs) {
      (groups[job.cook] ??= []).add(job);
    }
    for (final group in groups.values) {
      group.sort(CookJob.compare);
    }
    final waits = groups[null] ?? const [];
    final visibleWaits = waits
        .where((job) => job.inProgress || job.ready)
        .toList();
    if (visibleWaits.isEmpty && waits.isNotEmpty) visibleWaits.add(waits.first);
    final orderedCooks = List<String>.of(cooks);
    if (preview) {
      // 预览「每个人从哪一步开始」时，把最早开工的备餐人排在最前，确保当前立即可开工的步骤第一时间可见。
      orderedCooks.sort((a, b) {
        final aStart = groups[a]?.firstOrNull?.window.start;
        final bStart = groups[b]?.firstOrNull?.window.start;
        if (aStart == null && bStart == null) return 0;
        if (aStart == null) return 1;
        if (bStart == null) return -1;
        final cmp = aStart.compareTo(bStart);
        return cmp != 0 ? cmp : cooks.indexOf(a).compareTo(cooks.indexOf(b));
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (preview)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '每个人从哪一步开始',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 17,
                color: p.ink,
              ),
            ),
          ),
        for (final lane in orderedCooks)
          if (groups[lane] case final work?)
            _card(
              p,
              work.first,
              owner: displayName(lane),
              next: work.elementAtOrNull(1),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Text(
                '${displayName(lane)} · 暂无待做工序',
                style: TextStyle(color: p.inkSoft),
              ),
            ),
        if (!preview && waits.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 5, bottom: 8),
            child: Text(
              '等待计时 · 不占人手',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.inkSoft,
              ),
            ),
          ),
          for (final timer in visibleWaits) _card(p, timer),
        ],
      ],
    );
  }

  Widget _card(WcPalette p, CookJob job, {String? owner, CookJob? next}) {
    final tint = job.urgent
        ? p.danger
        : job.inProgress
        ? p.warm
        : job.ready
        ? p.slate
        : p.accent;
    final label = [job.status, ?owner].where((v) => v.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: job.urgent
            ? p.danger.withValues(alpha: p.isDark ? 0.18 : 0.09)
            : p.glass,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: job.urgent || job.ready
                ? tint.withValues(alpha: p.isDark ? 0.52 : 0.38)
                : p.glassEdge,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: job.urgent || job.ready,
              child: InkWell(
                key: ValueKey(
                  '${preview ? 'meal-preview' : 'live-step'}-${job.id}',
                ),
                onTap: () => openStep(job.id),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: tint.withValues(
                                alpha: p.isDark ? 0.18 : 0.11,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: tint,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            '${cookInterval(job.window)}${job.inProgress && !job.urgent && job.status == '进行中' ? ' 检查' : ''}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.inkSoft,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              job.dish,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: p.ink,
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right, color: tint, size: 20),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        job.action,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: p.inkSoft,
                        ),
                      ),
                      if (job.tools.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            job.tools,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.slate,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (!preview && next != null) ...[
              Divider(
                height: 1,
                indent: 14,
                endIndent: 14,
                color: p.line,
              ),
              InkWell(
                key: ValueKey('cook-next-${next.id}'),
                onTap: () => openStep(next.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Text(
                    '下一步  ${cookClock(next.window.start)}  ${next.dish} · ${next.action}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: p.inkSoft,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class CookFilter extends StatelessWidget {
  const CookFilter({
    super.key,
    required this.cooks,
    required this.displayName,
    required this.selected,
    required this.onSelected,
    required this.hasWaits,
  });
  final List<String> cooks;
  final String Function(String) displayName;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final bool hasWaits;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final lane in <String?>[null, ...cooks, if (hasWaits) ''])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: ValueKey('schedule-filter-${lane ?? 'all'}'),
                label: Text(
                  lane == null
                      ? '全桌'
                      : lane.isEmpty
                      ? '等待计时'
                      : displayName(lane),
                ),
                showCheckmark: false,
                selected: selected == lane,
                selectedColor: p.accent,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected == lane ? p.onAccent : p.inkSoft,
                ),
                onSelected: (_) => onSelected(lane == selected ? null : lane),
              ),
            ),
        ],
      ),
    );
  }
}

bool matchesCook(Iterable<String> lanes, String? filter) =>
    filter == null ||
    (filter.isEmpty
        ? !lanes.any((s) => s.startsWith('备餐人 '))
        : lanes.contains(filter));

/// Read directions at the pace of the cook, independent of the timer and facts.
class CookingDirections extends StatefulWidget {
  const CookingDirections({
    super.key,
    required this.id,
    required this.guide,
    this.elapsedMs,
  });
  final int? elapsedMs;
  final String id;
  final List<CookingInstruction> guide;
  @override
  State<CookingDirections> createState() => _CookingDirectionsState();
}

class _CookingDirectionsState extends State<CookingDirections> {
  int? _index;
  String get _positionKey => 'guide-position-${widget.id}';

  void _move(int index) {
    PageStorage.maybeOf(context)
        ?.writeState(context, index, identifier: _positionKey);
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final actions = _actions(widget.guide).toList();
    final portions = widget.guide.where((s) => s.title == '这道菜的用量').firstOrNull;
    final reminder = widget.guide.where((s) => s.title == '接着开始计时').firstOrNull;
    if (actions.isEmpty) actions.addAll(widget.guide);
    if (actions.isEmpty) return const SizedBox.shrink();
    final saved = _index ?? viewedAction(context, widget.id);
    final i = saved.clamp(0, actions.length - 1);
    final action = actions[i];
    // Restored plans may use an older recipe. Only show a unique text match,
    // never infer an image from the merged task number.
    final dishId = taskDishId(widget.id);
    final source = isPublishedRecipe(dishId)
        ? recipeById(dishId)?.profile?.directions
        : null;
    final estimates = [
      for (final item in actions.take(i + 1))
        () {
          final matches = source
              ?.where((s) => s.title == item.title && s.detail == item.detail)
              .toList();
          return matches?.length == 1 ? matches!.single : null;
        }(),
    ];
    final frame = estimates.last?.image;
    final minutes = estimates.last?.minutes;
    final check =
        i + 1 < actions.length &&
        widget.elapsedMs != null &&
        estimates.every((step) => step != null) &&
        widget.elapsedMs! >=
            estimates.fold<int>(0, (sum, step) => sum + step!.minutes) *
                minuteMs;
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Material(
        color: p.glass,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.glassEdge),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '本步做法与用量',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: p.slate,
                      ),
                    ),
                  ),
                  if (actions.length > 1)
                    Text(
                      '${i + 1} / ${actions.length}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.warm,
                      ),
                    ),
                ],
              ),
              if (actions.length > 1)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(
                    value: (i + 1) / actions.length,
                    color: p.warm,
                    backgroundColor: p.line,
                  ),
                ),
              if (minutes != null && actions.length > 1)
                Text(
                  '这条做法约 $minutes 分钟',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: p.slate,
                  ),
                ),
              if (frame != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Semantics(
                    image: true,
                    label: '当前做法示意图',
                    child: RecipeImage(dishId, frame, height: 144),
                  ),
                ),
              if (action.title != widget.guide.first.title &&
                  action.title != '用锅烹调' &&
                  action.title != '备菜与处理')
                Text(
                  formatStepTitle(action.title),
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    action.detail,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: p.ink,
                    ),
                  ),
                ),
              ),
              if (check)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '已到这条做法的参考时间，检查后再继续。',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: p.warm,
                    ),
                  ),
                ),
              if (reminder != null)
                Text(
                  reminder.detail,
                  style: TextStyle(
                    color: p.warm,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (actions.length > 1)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: i == 0 ? null : () => _move(i - 1),
                      child: const Text('上一条'),
                    ),
                    if (i + 1 < actions.length)
                      OutlinedButton(
                        onPressed: () => _move(i + 1),
                        child: const Text('下一条做法'),
                      )
                    else
                      Text(
                        '本步最后一条',
                        style: TextStyle(
                          color: p.slate,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              if (portions != null)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '这道菜的用量',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  children: [Text(portions.detail)],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
