import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'cooking_attention.dart';
import 'step_title_formatter.dart';
import 'wechef_theme.dart';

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
    this.translucent = false,
    this.progress,
  });

  final int number;
  final CookingStepSummary step;
  final VoidCallback onTap;
  final String? label;
  final bool? highlight;
  final bool compact;
  final bool translucent;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final current =
        (highlight ?? (number == 1 && label != null)) && label != null;
    final urgentActive = step.urgent && current;
    final tint = urgentActive
        ? p.danger
        : current
        ? p.accent
        : p.inkSoft;
    final scale = MediaQuery.textScalerOf(context);
    final titleSize = compact ? 14.0 : 15.5;
    final captionSize = compact ? 11.5 : 12.5;
    final height =
        (compact ? 14.0 : 18.0) +
        4.0 +
        2.3 * scale.scale(titleSize) +
        1.25 * scale.scale(captionSize);
    final radius = compact ? 18.0 : 22.0;

    // 连续通透丝玻璃层：3D 厨房悬浮模式下进一步提高通透度，让厨具与灶台清晰透出
    final cardDecoration = current
        ? BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: translucent
                  ? (p.isDark
                        ? (urgentActive
                              ? const [Color(0x6E3B2022), Color(0x5227171B)]
                              : const [Color(0x66312531), Color(0x4C211A23)])
                        : (urgentActive
                              ? const [Color(0x8AFFF9F6), Color(0x6EFDEEE8)]
                              : const [Color(0x8AFFFDFB), Color(0x6EFFF5EE)]))
                  : (p.isDark
                        ? (urgentActive
                              ? const [Color(0x963B2022), Color(0x7A27171B)]
                              : const [Color(0x8C312531), Color(0x74211A23)])
                        : (urgentActive
                              ? const [Color(0xECFFF9F6), Color(0xDCFDEEE8)]
                              : const [Color(0xECFFFDFB), Color(0xDEFFF5EE)])),
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: tint.withValues(alpha: p.isDark ? 0.42 : 0.30),
              width: 0.9,
            ),
            boxShadow: translucent
                ? null
                : [
                    BoxShadow(
                      color: (p.isDark ? Colors.black : tint).withValues(
                        alpha: p.isDark ? 0.22 : 0.06,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
          )
        : BoxDecoration(
            color: translucent
                ? (p.isDark
                      ? const Color(0x44161A22)
                      : const Color(0x52FFFFFF))
                : p.glass.withValues(alpha: p.isDark ? 0.56 : 0.72),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: translucent
                  ? (p.isDark
                        ? const Color(0x2AE6EEF8)
                        : const Color(0x70FFFFFF))
                  : p.glassEdge,
              width: 0.8,
            ),
          );
    final ringSize = compact ? 38.0 : 42.0;
    return Padding(
      padding: EdgeInsets.only(bottom: (compact && translucent) ? 5 : compact ? 7 : 9),
      child: Semantics(
        button: true,
        onTap: onTap,
        liveRegion: current && step.urgent,
        label: '第 $number 步。${label ?? ''} ${step.title}。${step.caption}',
        child: DecoratedBox(
          decoration: cardDecoration,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              excludeFromSemantics: true,
              child: ExcludeSemantics(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: height.clamp(52.0, 144.0),
                  ),
                  child: Stack(
                    children: [
                      if (current)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: const Alignment(0.92, -0.85),
                                  radius: 1.25,
                                  colors: [
                                    tint.withValues(
                                      alpha: p.isDark
                                          ? (urgentActive ? 0.18 : 0.14)
                                          : (urgentActive ? 0.11 : 0.08),
                                    ),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 12 : 14,
                          vertical: compact ? 8 : 10,
                        ),
                        child: Row(
                          children: [
                            if (current)
                              Container(
                                width: ringSize,
                                height: ringSize,
                                margin: const EdgeInsets.only(right: 12),
                                child: CustomPaint(
                                  painter: _StepTimepieceRingPainter(
                                    progress:
                                        progress ?? (urgentActive ? 1.0 : 0.72),
                                    activeColor: tint,
                                    accentEnd: urgentActive
                                        ? p.danger
                                        : (p.isDark ? Wc.copper : Wc.brass),
                                    trackColor: (p.isDark
                                            ? Colors.white
                                            : tint)
                                        .withValues(
                                          alpha: p.isDark ? 0.14 : 0.14,
                                        ),
                                    innerFill: (p.isDark
                                            ? Colors.white
                                            : Colors.white)
                                        .withValues(
                                          alpha: p.isDark ? 0.05 : 0.62,
                                        ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      number.toString().padLeft(2, '0'),
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontFamily: Wc.fontSans,
                                        color: p.ink,
                                        fontSize: compact ? 12.5 : 13.5,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              Container(
                                width: compact ? 30 : 34,
                                height: compact ? 30 : 34,
                                margin: const EdgeInsets.only(right: 10),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: number == 2
                                      ? p.accentSoft
                                      : p.subtle,
                                  border: Border.all(
                                    color: number == 2
                                        ? p.accent.withValues(alpha: 0.24)
                                        : p.glassEdge,
                                    width: 0.85,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  number.toString().padLeft(2, '0'),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: Wc.fontSans,
                                    color: number == 2 ? p.accent : p.inkSoft,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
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
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: Wc.fontSans,
                                      color: current ? tint : p.inkSoft,
                                      fontSize: captionSize,
                                      height: 1.25,
                                      fontWeight: current
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      letterSpacing: current ? 0.15 : 0,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2.5),
                                  Text(
                                    formatStepTitle(step.title),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: Wc.fontSans,
                                      color: p.ink,
                                      fontSize: titleSize,
                                      height: 1.28,
                                      fontWeight: current
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: current ? tint.withValues(alpha: 0.72) : p.faint,
                              size: 19,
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
        ),
      ),
    );
  }
}

class _StepTimepieceRingPainter extends CustomPainter {
  const _StepTimepieceRingPainter({
    required this.progress,
    required this.activeColor,
    required this.accentEnd,
    required this.trackColor,
    required this.innerFill,
  });

  final double progress;
  final Color activeColor;
  final Color accentEnd;
  final Color trackColor;
  final Color innerFill;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 4.0) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 温润瓷釉内底
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = innerFill,
    );
    // 极细瓷环底轨
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    // 柔和火候弧光
    final sweep = (progress.clamp(0.08, 1.0)) * math.pi * 2;
    final arcPaint = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [accentEnd, activeColor, activeColor],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _StepTimepieceRingPainter old) =>
      old.progress != progress ||
      old.activeColor != activeColor ||
      old.accentEnd != accentEnd ||
      old.trackColor != trackColor ||
      old.innerFill != innerFill;
}
