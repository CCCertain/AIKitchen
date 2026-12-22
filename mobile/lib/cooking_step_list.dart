import 'package:material_ui/material_ui.dart';

import 'cooking_attention.dart';

const cookingStepLabels = ['现在做', '接下来', '再下一步'];

typedef CookingStepSummary = ({
  String id,
  String title,
  String caption,
  String? station,
  bool urgent,
});

/// The first step shares the station alert priority. Later actions follow the
/// current forecast, including checks that become due while other tasks run.
List<CookingAttentionTask> cookingStepOrder(
  List<CookingAttentionTask> tasks,
  Map<String, dynamic> facts,
  int now,
  CookingCue? cue,
) {
  final pending = tasks
      .where(
        (task) =>
            !const {'done', 'cancelled'}.contains(facts[task.id]?['status']),
      )
      .toList();

  int actionTime(CookingAttentionTask task) {
    final fact = facts[task.id] as Map?;
    return switch (fact?['status']) {
      'running' => fact!['deadline'] as int,
      'paused' => now,
      _ => task.start,
    };
  }

  int priority(CookingAttentionTask task) {
    if (task.id == cue?.id) return 0;
    final fact = facts[task.id] as Map?;
    if (fact?['status'] == 'running' && (fact!['deadline'] as int) <= now) {
      return task.watchedHeat ? 1 : 2;
    }
    return 3;
  }

  pending.sort((a, b) {
    final rank = priority(a).compareTo(priority(b));
    if (rank != 0) return rank;
    final time = actionTime(a).compareTo(actionTime(b));
    return time == 0 ? a.id.compareTo(b.id) : time;
  });
  return pending;
}

class CookingStepRow extends StatelessWidget {
  const CookingStepRow({
    super.key,
    required this.number,
    required this.step,
    required this.onTap,
    this.label,
    this.highlight,
    this.compact = false,
  });

  final int number;
  final CookingStepSummary step;
  final VoidCallback onTap;
  final String? label;
  final bool? highlight;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current =
        (highlight ?? (number == 1 && label != null)) && label != null;
    final tint = step.urgent && current
        ? const Color(0xFFC12B1F)
        : current
        ? const Color(0xFF137D55)
        : colors.onSurfaceVariant;
    final background = step.urgent && current
        ? const Color(0xFFFFF1EE)
        : current
        ? const Color(0xFFEFFAF5)
        : Colors.white;
    final shape = RoundedRectangleBorder(
      side: BorderSide(
        color: current ? tint.withValues(alpha: 0.42) : const Color(0x141E1916),
        width: current ? 1.5 : 1,
      ),
      borderRadius: BorderRadius.circular(18),
    );
    final scale = MediaQuery.textScalerOf(context);
    final titleSize = compact ? 13.0 : 15.0;
    final captionSize = compact ? 11.0 : 12.0;
    final height =
        (compact ? 12.0 : 16.0) +
        2.5 +
        2.5 * scale.scale(titleSize) +
        1.25 * scale.scale(captionSize);
    final row = Padding(
      padding: EdgeInsets.only(bottom: compact ? 4 : 7),
      child: Semantics(
        button: true,
        onTap: onTap,
        liveRegion: current && step.urgent,
        label: '第 $number 步。${label ?? ''} ${step.title}。${step.caption}',
        child: Material(
          color: background,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            child: ExcludeSemantics(
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 11),
                  child: Row(
                    children: [
                      SizedBox(
                        width: compact ? 32 : 38,
                        child: Text(
                          number.toString().padLeft(2, '0'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tint,
                            fontSize: compact ? 15 : 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              [label, step.caption].nonNulls.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tint,
                                fontSize: captionSize,
                                height: 1.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              step.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: titleSize,
                                height: 1.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: tint, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!current || MediaQuery.disableAnimationsOf(context)) return row;
    return TweenAnimationBuilder<double>(
      key: ValueKey(step.id),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) =>
          Transform.translate(offset: Offset(0, (1 - value) * 7), child: child),
      child: row,
    );
  }
}
