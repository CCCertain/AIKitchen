import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'meal_calendar.dart' show MealSlot;
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

/// Wechef 100% 原创烹饪几何图标体系
enum WechefIconKind {
  table, // 餐桌收敛时序
  pairing, // 三餐挑菜
  stove3d, // 3D 灶台空间
  archive, // 我的厨房档案
  day, // 丝瓷日间
  night, // 曜石夜间
  topics, // 动态手记
  calendar, // 膳食日历
  flame, // 占灶开火
  clock, // 开饭倒计时
  tableArrange, // 自定义整桌排程
}

class WechefIcon extends StatelessWidget {
  const WechefIcon(
    this.kind, {
    super.key,
    this.size = 22,
    this.color,
    this.active = false,
    this.semanticLabel,
  });

  final WechefIconKind kind;
  final double size;
  final Color? color;
  final bool active;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).iconTheme.color ?? Wc.ink;
    final paint = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WechefIconPainter(kind: kind, color: c, active: active),
      ),
    );
    if (semanticLabel == null) {
      return ExcludeSemantics(child: paint);
    }
    return Semantics(label: semanticLabel, image: true, child: paint);
  }
}

class _WechefIconPainter extends CustomPainter {
  const _WechefIconPainter({
    required this.kind,
    required this.color,
    required this.active,
  });

  final WechefIconKind kind;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseWidth = (w * 0.08).clamp(1.5, 2.0);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = baseWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color.withValues(alpha: active ? 0.16 : 0.0)
      ..style = PaintingStyle.fill;

    switch (kind) {
      case WechefIconKind.table:
        // 三条并行工序收束至右侧“开饭时刻”标尺（Wechef 独有符号）
        canvas.drawLine(
          Offset(w * 0.15, h * 0.27),
          Offset(w * 0.63, h * 0.27),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.27, h * 0.50),
          Offset(w * 0.63, h * 0.50),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.19, h * 0.73),
          Offset(w * 0.63, h * 0.73),
          stroke,
        );
        final axisPaint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = (w * 0.095).clamp(1.75, 2.3)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(w * 0.79, h * 0.17),
          Offset(w * 0.79, h * 0.83),
          axisPaint,
        );
        if (active) {
          canvas.drawCircle(
            Offset(w * 0.79, h * 0.50),
            w * 0.085,
            Paint()..color = color,
          );
        }
      case WechefIconKind.pairing:
        // 釉瓷餐盘与斜箸
        final plate = Rect.fromCenter(
          center: Offset(w * 0.45, h * 0.54),
          width: w * 0.60,
          height: h * 0.60,
        );
        if (active) canvas.drawOval(plate, fill);
        canvas.drawOval(plate, stroke);
        canvas.drawArc(
          plate.deflate(w * 0.14),
          math.pi * 0.18,
          math.pi * 1.05,
          false,
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.69, h * 0.16),
          Offset(w * 0.86, h * 0.35),
          stroke,
        );
      case WechefIconKind.stove3d:
        // 等距 3D 灶台空间立方体
        final hex = Path()
          ..moveTo(w * 0.50, h * 0.12)
          ..lineTo(w * 0.84, h * 0.31)
          ..lineTo(w * 0.84, h * 0.69)
          ..lineTo(w * 0.50, h * 0.88)
          ..lineTo(w * 0.16, h * 0.69)
          ..lineTo(w * 0.16, h * 0.31)
          ..close();
        if (active) canvas.drawPath(hex, fill);
        canvas.drawPath(hex, stroke);
        canvas.drawLine(
          Offset(w * 0.16, h * 0.31),
          Offset(w * 0.50, h * 0.50),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.84, h * 0.31),
          Offset(w * 0.50, h * 0.50),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.50),
          Offset(w * 0.50, h * 0.88),
          stroke,
        );
      case WechefIconKind.archive:
        final head = Offset(w * 0.50, h * 0.34);
        if (active) canvas.drawCircle(head, w * 0.15, fill);
        canvas.drawCircle(head, w * 0.15, stroke);
        final shoulder = Path()
          ..moveTo(w * 0.21, h * 0.82)
          ..quadraticBezierTo(w * 0.50, h * 0.56, w * 0.79, h * 0.82);
        canvas.drawPath(shoulder, stroke);
      case WechefIconKind.day:
        final center = Offset(w * 0.5, h * 0.5);
        if (active) canvas.drawCircle(center, w * 0.18, fill);
        canvas.drawCircle(center, w * 0.18, stroke);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawLine(
            center + Offset(math.cos(a) * w * 0.31, math.sin(a) * h * 0.31),
            center + Offset(math.cos(a) * w * 0.42, math.sin(a) * h * 0.42),
            stroke,
          );
        }
      case WechefIconKind.night:
        final path = Path()
          ..moveTo(w * 0.64, h * 0.18)
          ..arcToPoint(
            Offset(w * 0.78, h * 0.68),
            radius: Radius.circular(w * 0.34),
            clockwise: false,
            largeArc: true,
          )
          ..arcToPoint(
            Offset(w * 0.64, h * 0.18),
            radius: Radius.circular(w * 0.26),
            clockwise: true,
          );
        if (active) canvas.drawPath(path, fill);
        canvas.drawPath(path, stroke);
      case WechefIconKind.topics:
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, h * 0.20, w * 0.68, h * 0.56),
          Radius.circular(w * 0.15),
        );
        if (active) canvas.drawRRect(rect, fill);
        canvas.drawRRect(rect, stroke);
        canvas.drawLine(
          Offset(w * 0.30, h * 0.40),
          Offset(w * 0.70, h * 0.40),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.30, h * 0.56),
          Offset(w * 0.56, h * 0.56),
          stroke,
        );
      case WechefIconKind.calendar:
        final box = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, h * 0.22, w * 0.68, h * 0.62),
          Radius.circular(w * 0.15),
        );
        if (active) canvas.drawRRect(box, fill);
        canvas.drawRRect(box, stroke);
        canvas.drawLine(
          Offset(w * 0.16, h * 0.42),
          Offset(w * 0.84, h * 0.42),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.34, h * 0.14),
          Offset(w * 0.34, h * 0.28),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.66, h * 0.14),
          Offset(w * 0.66, h * 0.28),
          stroke,
        );
      case WechefIconKind.flame:
        final flame = Path()
          ..moveTo(w * 0.50, h * 0.14)
          ..quadraticBezierTo(w * 0.80, h * 0.44, w * 0.72, h * 0.70)
          ..arcToPoint(
            Offset(w * 0.28, h * 0.70),
            radius: Radius.circular(w * 0.26),
          )
          ..quadraticBezierTo(w * 0.20, h * 0.44, w * 0.50, h * 0.14);
        if (active) canvas.drawPath(flame, fill);
        canvas.drawPath(flame, stroke);
      case WechefIconKind.clock:
        final center = Offset(w * 0.5, h * 0.54);
        if (active) canvas.drawCircle(center, w * 0.31, fill);
        canvas.drawCircle(center, w * 0.31, stroke);
        canvas.drawLine(center, Offset(w * 0.64, h * 0.42), stroke);
        canvas.drawLine(
          Offset(w * 0.40, h * 0.14),
          Offset(w * 0.60, h * 0.14),
          stroke,
        );
      case WechefIconKind.tableArrange:
        // 原创整桌排程图标：两枚器皿轨迹向右汇聚至开饭刻线 + 左上添菜星点
        final plateTop = Offset(w * 0.30, h * 0.34);
        final plateBottom = Offset(w * 0.36, h * 0.68);
        if (active) {
          canvas.drawCircle(plateTop, w * 0.14, fill);
          canvas.drawCircle(plateBottom, w * 0.13, fill);
        }
        canvas.drawCircle(plateTop, w * 0.14, stroke);
        canvas.drawCircle(plateBottom, w * 0.13, stroke);
        canvas.drawLine(
          Offset(w * 0.48, h * 0.34),
          Offset(w * 0.72, h * 0.34),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.53, h * 0.68),
          Offset(w * 0.72, h * 0.68),
          stroke,
        );
        // 右侧齐桌收口标尺与交点
        final axisPaint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = (w * 0.095).clamp(1.7, 2.3)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(w * 0.82, h * 0.20),
          Offset(w * 0.82, h * 0.80),
          axisPaint,
        );
        canvas.drawCircle(
          Offset(w * 0.82, h * 0.50),
          w * 0.068,
          Paint()..color = color,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _WechefIconPainter old) =>
      old.kind != kind || old.color != color || old.active != active;
}

/// Wechef 100% 原创极简雕塑感主视觉：温润瓷盘与炉火微澜（WechefHearthAura）
/// 零黑框、零进度条、零甘特图，直接悬浮于晨光桃瓷或暮色绒靛的大气渐变中：
/// - 柔和多层暖色径向光晕
/// - 三道极细同心瓷盘/余温微澜细环
/// - 两缕柔和上浮的丝绸热气曲线（真机轻缓呼吸，测试环境保持静帧）
/// - 中心仅悬浮一个克制等宽时刻数字与一行轻语说明
class WechefHearthAura extends StatefulWidget {
  const WechefHearthAura({
    super.key,
    required this.timeLabel,
    this.caption = '',
    this.delayedTimeLabel,
    this.size = 216,
    this.isDelayed = false,
  });

  final String timeLabel;
  final String? delayedTimeLabel;
  final String caption;
  final double size;
  final bool isDelayed;

  @override
  State<WechefHearthAura> createState() => _WechefHearthAuraState();
}

class _WechefHearthAuraState extends State<WechefHearthAura>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breathCtrl;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    _syncAnimation();
  }

  void _syncAnimation() {
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (!wechefMood.reduceMotion && !isTestBinding) {
      if (!_breathCtrl.isAnimating) {
        _breathCtrl.repeat(reverse: true);
      }
    } else {
      _breathCtrl.stop();
      _breathCtrl.value = 0.32;
    }
  }

  @override
  void didUpdateWidget(covariant WechefHearthAura oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final isDark = p.isDark;
    final d = widget.size;
    final hasDelay = widget.delayedTimeLabel != null;

    return SizedBox(
      width: d,
      height: d,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _breathCtrl,
                builder: (context, _) => CustomPaint(
                  painter: _HearthAuraPainter(
                    breath: _breathCtrl.value,
                    isDark: isDark,
                    isDelayed: widget.isDelayed || hasDelay,
                    accent: p.accent,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: d * 0.19),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.caption.isNotEmpty) SizedBox(height: d * 0.04),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: hasDelay
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              widget.timeLabel,
                              style: Wc.heroClock(
                                p.faint,
                                size: d * 0.105,
                              ).copyWith(
                                fontWeight: FontWeight.w400,
                                decoration: TextDecoration.lineThrough,
                                decorationColor: p.faint,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '→ ${widget.delayedTimeLabel!}',
                              style: Wc.heroClock(
                                p.accent,
                                size: d * 0.16,
                              ).copyWith(fontWeight: FontWeight.w300),
                            ),
                          ],
                        )
                      : Text(
                          widget.timeLabel,
                          style: Wc.heroClock(
                            p.ink,
                            size: widget.caption.isEmpty
                                ? d * 0.225
                                : d * 0.21,
                          ).copyWith(fontWeight: FontWeight.w300),
                        ),
                ),
                if (widget.caption.isNotEmpty) ...[
                  SizedBox(height: d * 0.032),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.caption,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: (d * 0.056).clamp(11.0, 12.5),
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.6,
                        color: hasDelay ? p.accent : p.inkSoft,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HearthAuraPainter extends CustomPainter {
  const _HearthAuraPainter({
    required this.breath,
    required this.isDark,
    required this.isDelayed,
    required this.accent,
  });

  final double breath;
  final bool isDark;
  final bool isDelayed;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.52);
    final r = math.min(size.width, size.height) * 0.5;
    final pulse = math.sin(breath * math.pi); // 0 -> 1 -> 0 smooth wave

    // 1. 柔和多层暖色径向光晕（直接融入大气渐变，无硬边、无卡片）
    final outerGlowR = r * (0.98 + pulse * 0.04);
    final warmTint = isDelayed
        ? (isDark ? const Color(0xFFEF8259) : const Color(0xFFE37852))
        : (isDark ? const Color(0xFFF09460) : const Color(0xFFF2AA7E));
    canvas.drawCircle(
      c,
      outerGlowR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            warmTint.withValues(alpha: isDark ? 0.28 : 0.26),
            warmTint.withValues(alpha: isDark ? 0.11 : 0.10),
            Colors.transparent,
          ],
          stops: const [0.0, 0.54, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: outerGlowR)),
    );

    // 2. 内层温润瓷光核（丝白柔光，承托焦点数）
    final coreR = r * (0.65 + pulse * 0.02);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.22, -0.28),
          radius: 0.95,
          colors: isDark
              ? [
                  const Color(0x28FFE7D6),
                  const Color(0x12F2A472),
                  Colors.transparent,
                ]
              : [
                  const Color(0xA6FFFFFF),
                  const Color(0x52FFF7F1),
                  const Color(0x00FFF3EA),
                ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: coreR)),
    );

    // 3. 三道极细同心瓷盘/余温微澜细环（手工陶器开口留白韵味）
    final outerRingR = r * (0.91 + pulse * 0.014);
    final midRingR = r * (0.77 + pulse * 0.011);
    final innerRingR = r * 0.64;

    // 外环：带顶部蒸汽开口的温润细弧
    final outerRect = Rect.fromCircle(center: c, radius: outerRingR);
    canvas.drawArc(
      outerRect,
      -math.pi * 0.34,
      math.pi * 1.68,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..strokeCap = StrokeCap.round
        ..color = isDark
            ? const Color(0x2BFFEAD9)
            : const Color(0x30C7825E),
    );

    // 中环：微光泽完整瓷环 + 暖色渐隐高光弧
    canvas.drawCircle(
      c,
      midRingR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = isDark
            ? const Color(0x24F2A472)
            : const Color(0x88FFFFFF),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: midRingR),
      -math.pi * 0.18 + pulse * 0.14,
      math.pi * 0.72,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round
        ..color = warmTint.withValues(alpha: isDark ? 0.52 : 0.45),
    );

    // 内环：极克制釉瓷细边
    canvas.drawCircle(
      c,
      innerRingR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = isDark
            ? const Color(0x29FFEAD9)
            : const Color(0xB8FFFFFF),
    );

    // 中环一粒轻盈余温光点（象征齐桌节拍指针）
    final dotAngle = -math.pi * 0.18 + pulse * 0.14;
    final dotPos = Offset(
      c.dx + math.cos(dotAngle) * midRingR,
      c.dy + math.sin(dotAngle) * midRingR,
    );
    canvas.drawCircle(
      dotPos,
      4.5,
      Paint()..color = accent.withValues(alpha: isDark ? 0.28 : 0.18),
    );
    canvas.drawCircle(
      dotPos,
      2.1,
      Paint()..color = isDark ? const Color(0xFFFFD8BE) : accent,
    );

    // 4. 两缕极轻柔上浮丝绸热气曲线（Wechef 独有温暖烟火呼吸意象）
    void drawSteamArc({
      required double xOffsetFrac,
      required double heightFrac,
      required double sway,
      required double alpha,
    }) {
      final baseX = c.dx + r * xOffsetFrac;
      final startY = c.dy - r * 0.64;
      final endY = startY - r * heightFrac;
      final midY = (startY + endY) * 0.5;
      final path = Path()
        ..moveTo(baseX, startY)
        ..cubicTo(
          baseX - r * (0.07 + sway),
          startY - r * heightFrac * 0.34,
          baseX + r * (0.08 - sway),
          midY - r * heightFrac * 0.16,
          baseX + r * (0.02 + sway * 0.6),
          endY,
        );
      final steamRect = Rect.fromLTRB(
        baseX - r * 0.15,
        endY,
        baseX + r * 0.15,
        startY,
      );
      final baseColor = isDark
          ? const Color(0xFFFFDFC8)
          : const Color(0xFFD67B52);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              baseColor.withValues(alpha: 0.0),
              baseColor.withValues(alpha: alpha),
              baseColor.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(steamRect),
      );
    }

    drawSteamArc(
      xOffsetFrac: -0.09,
      heightFrac: 0.34,
      sway: (pulse - 0.5) * 0.03,
      alpha: isDark ? 0.42 : 0.34,
    );
    drawSteamArc(
      xOffsetFrac: 0.10,
      heightFrac: 0.28,
      sway: (0.5 - pulse) * 0.03,
      alpha: isDark ? 0.32 : 0.26,
    );
  }

  @override
  bool shouldRepaint(covariant _HearthAuraPainter old) =>
      old.breath != breath ||
      old.isDark != isDark ||
      old.isDelayed != isDelayed ||
      old.accent != accent;
}

/// Wechef 独有品牌徽章：烟铁雕琢底座 + 暖香槟微边 + 三道火候收敛色带（零外部图片）
class WechefBrandMark extends StatelessWidget {
  const WechefBrandMark({super.key, this.size = 54});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _WechefBrandMarkPainter(
            persimmon: p.isDark ? Wc.copper : Wc.brass,
            saffron: p.isDark ? const Color(0xFFEBB04E) : const Color(0xFFE5B567),
            slate: const Color(0xFF7CA0BA),
            isDark: p.isDark,
          ),
        ),
      ),
    );
  }
}

class _WechefBrandMarkPainter extends CustomPainter {
  const _WechefBrandMarkPainter({
    required this.persimmon,
    required this.saffron,
    required this.slate,
    required this.isDark,
  });

  final Color persimmon;
  final Color saffron;
  final Color slate;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final r = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.28));

    // 深烟铁雕塑感底面
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF25201D), Color(0xFF141110)]
              : const [Color(0xFF1E1A18), Color(0xFF12100F)],
        ).createShader(rect),
    );

    // 暖香槟细边框
    canvas.drawRRect(
      r.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0x36FFEAD6),
    );

    // 三条火候轨迹收束至右侧开饭刻线
    final tracks = [
      (0.20, 0.70, 0.30, persimmon),
      (0.30, 0.70, 0.50, saffron),
      (0.24, 0.70, 0.70, slate),
    ];
    for (final (x1, x2, y, c) in tracks) {
      canvas.drawLine(
        Offset(w * x1, h * y),
        Offset(w * x2, h * y),
        Paint()
          ..color = c
          ..strokeWidth = h * 0.088
          ..strokeCap = StrokeCap.round,
      );
    }

    // 右侧香槟白开饭收敛轴与节点
    canvas.drawLine(
      Offset(w * 0.79, h * 0.21),
      Offset(w * 0.79, h * 0.79),
      Paint()
        ..color = const Color(0xFFFAF4EC)
        ..strokeWidth = w * 0.052
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(w * 0.79, h * 0.50),
      w * 0.056,
      Paint()..color = persimmon,
    );
  }

  @override
  bool shouldRepaint(covariant _WechefBrandMarkPainter old) =>
      old.isDark != isDark ||
      old.persimmon != persimmon ||
      old.saffron != saffron;
}

/// Wechef 独有交互视觉：多菜并行的「开饭时序收敛图（Convergence Score）」
/// 用真实工序比例展示：洗切备菜（青瓷靛）→ 占灶开火（漆柿红）→ 焖炖/电饭锅（蜜金），共同收敛至右端开饭刻线。
/// 同时支持浅瓷卡片（onDark: false）与烟铁暗灶焦点卡（onDark: true）。
typedef ConvergenceTrack = ({
  String dishName,
  String laneTag,
  double startFrac, // 0..1
  double prepEndFrac,
  double endFrac,
  bool usesBurner,
});

class WechefConvergenceChart extends StatelessWidget {
  const WechefConvergenceChart({
    super.key,
    required this.tracks,
    required this.targetLabel,
    this.delayedTargetLabel,
    this.isTight = false,
    this.onDark = false,
    this.progressFrac,
  });

  final List<ConvergenceTrack> tracks;
  final String targetLabel;
  final String? delayedTargetLabel;
  final bool isTight;
  final bool onDark;
  final double? progressFrac;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final useDark = onDark || p.isDark;
    final inkColor = onDark ? p.heroInk : p.ink;
    final mutedColor = onDark ? p.heroMuted : p.inkSoft;
    final faintColor = onDark
        ? p.heroMuted.withValues(alpha: 0.72)
        : p.faint;
    final railBg = onDark ? const Color(0x18FFF0E0) : p.subtle;
    final rulerLine = onDark ? const Color(0x26FFEAD6) : p.line;
    final prepColor = useDark ? const Color(0xFF7EA3BD) : p.slate;
    final burnerStart = useDark ? const Color(0xFFE05A32) : Wc.brass;
    final burnerEnd = useDark ? Wc.copper : const Color(0xFFD99A4E);
    final simmerStart = useDark ? const Color(0xFFD99832) : Wc.brass;
    final simmerEnd = useDark
        ? const Color(0xFFF0BD63)
        : const Color(0xFFEBA83C);
    final finishColor = isTight
        ? (useDark ? const Color(0xFFFF8D75) : p.danger)
        : (useDark ? Wc.copper : p.accent);
    final allowGlow = useDark && !wechefMood.reduceMotion;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final track in tracks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8.5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        track.dishName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: inkColor,
                          height: 1.25,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 112),
                        child: Text(
                          track.laneTag,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: track.usesBurner ? burnerEnd : simmerEnd,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                SizedBox(
                  height: 12,
                  child: CustomPaint(
                    painter: _TrackBarPainter(
                      track: track,
                      bg: railBg,
                      tickColor: rulerLine,
                      prepColor: prepColor,
                      heatStart: track.usesBurner ? burnerStart : simmerStart,
                      heatEnd: track.usesBurner ? burnerEnd : simmerEnd,
                      finishColor: finishColor,
                      allowGlow: allowGlow,
                      progressFrac: progressFrac,
                    ),
                  ),
                ),
              ],
            ),
          ),
        // 精准起止时序标尺
        Padding(
          padding: const EdgeInsets.only(top: 1, bottom: 6),
          child: Row(
            children: [
              Text(
                '开火起点',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 10.5,
                  color: faintColor,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    height: 6,
                    child: CustomPaint(
                      painter: _RulerPainter(
                        lineColor: rulerLine,
                        accentColor: finishColor,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                isTight ? '顺延收口' : '齐桌收口',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: finishColor,
                ),
              ),
            ],
          ),
        ),
        // 底部图例与齐桌时间（Wrap 响应式布局，320px + 1.4x 绝不溢出）
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                _LegendDot(
                  color: prepColor,
                  label: '洗切',
                  textColor: mutedColor,
                ),
                _LegendDot(
                  color: burnerEnd,
                  label: '占灶',
                  textColor: mutedColor,
                ),
                _LegendDot(
                  color: simmerEnd,
                  label: '电锅/焖',
                  textColor: mutedColor,
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: delayedTargetLabel != null
                    ? finishColor.withValues(alpha: useDark ? 0.20 : 0.12)
                    : (onDark ? const Color(0x16FFF0E0) : p.subtle),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                delayedTargetLabel != null
                    ? '$targetLabel → $delayedTargetLabel'
                    : '齐桌 $targetLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: delayedTargetLabel != null ? finishColor : inkColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    required this.textColor,
  });

  final Color color;
  final String label;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: Wc.fontSans,
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({required this.lineColor, required this.accentColor});

  final Color lineColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), linePaint);
    for (final frac in const [0.0, 0.25, 0.5, 0.75]) {
      final x = size.width * frac;
      canvas.drawLine(Offset(x, midY - 2), Offset(x, midY + 2), linePaint);
    }
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width, size.height),
      Paint()
        ..color = accentColor
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) =>
      old.lineColor != lineColor || old.accentColor != accentColor;
}

class _TrackBarPainter extends CustomPainter {
  const _TrackBarPainter({
    required this.track,
    required this.bg,
    required this.tickColor,
    required this.prepColor,
    required this.heatStart,
    required this.heatEnd,
    required this.finishColor,
    required this.allowGlow,
    required this.progressFrac,
  });

  final ConvergenceTrack track;
  final Color bg;
  final Color tickColor;
  final Color prepColor;
  final Color heatStart;
  final Color heatEnd;
  final Color finishColor;
  final bool allowGlow;
  final double? progressFrac;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rail = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(h / 2),
    );
    canvas.drawRRect(rail, Paint()..color = bg);

    // 微妙四分刻度参考点
    final tickPaint = Paint()
      ..color = tickColor
      ..strokeWidth = 0.8;
    for (final q in const [0.25, 0.5, 0.75]) {
      final x = w * q;
      canvas.drawLine(Offset(x, 2.5), Offset(x, h - 2.5), tickPaint);
    }

    final s = track.startFrac.clamp(0.0, 0.96) * w;
    final m = track.prepEndFrac.clamp(track.startFrac, 0.98) * w;
    final e = track.endFrac.clamp(track.prepEndFrac, 1.0) * w;

    if (m - s > 2) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(s, 1.5, m, h - 1.5),
          Radius.circular((h - 3) / 2),
        ),
        Paint()..color = prepColor.withValues(alpha: 0.9),
      );
    }

    if (e - m > 2) {
      final heatRect = Rect.fromLTRB(m, 1.5, e, h - 1.5);
      final capsule = RRect.fromRectAndRadius(
        heatRect,
        Radius.circular((h - 3) / 2),
      );
      if (allowGlow) {
        canvas.drawRRect(
          capsule,
          Paint()
            ..color = heatEnd.withValues(alpha: 0.34)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
        );
      }
      canvas.drawRRect(
        capsule,
        Paint()
          ..shader = LinearGradient(
            colors: [heatStart, heatEnd],
          ).createShader(heatRect),
      );
    }

    // 可选实时进度游标线
    if (progressFrac != null) {
      final px = progressFrac!.clamp(0.0, 1.0) * w;
      canvas.drawLine(
        Offset(px, 0),
        Offset(px, h),
        Paint()
          ..color = const Color(0xE6FFFFFF)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }

    // 右端开饭收敛轴与高光出锅落点
    canvas.drawLine(
      Offset(w - 2.0, 0),
      Offset(w - 2.0, h),
      Paint()
        ..color = finishColor.withValues(alpha: 0.8)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    if (track.endFrac >= 0.92) {
      if (allowGlow) {
        canvas.drawCircle(
          Offset(w - 2.0, h / 2),
          4.2,
          Paint()..color = finishColor.withValues(alpha: 0.28),
        );
      }
      canvas.drawCircle(
        Offset(w - 2.0, h / 2),
        2.7,
        Paint()..color = finishColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrackBarPainter old) =>
      old.track != track ||
      old.heatStart != heatStart ||
      old.heatEnd != heatEnd ||
      old.bg != bg ||
      old.finishColor != finishColor ||
      old.progressFrac != progressFrac ||
      old.allowGlow != allowGlow;
}

/// Wechef 100% 原创三餐身份纹章（晨光 / 正午 / 落日）
/// 统一几何线描笔法，在纯灰度下也能一眼区分三餐形态：
/// - 早餐（晨光）：水平地平线 + 升起半日穹顶 + 上方五道晨曦放射线
/// - 午餐（正午）：正中满日双环 + 八方长短交替经纬光芒（无地平线）
/// - 晚餐（落日）：柔弧暮色地平线 + 沉落低日弧 + 右上弯月与暮星
class WechefMealEmblem extends StatelessWidget {
  const WechefMealEmblem({
    super.key,
    required this.slot,
    this.size = 24,
    this.color,
    this.semanticLabel,
  });

  final MealSlot slot;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = color ?? WcPalette.of(context).ink;
    final art = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WechefMealEmblemPainter(slot: slot, color: c),
      ),
    );
    if (semanticLabel == null) {
      return ExcludeSemantics(child: art);
    }
    return Semantics(label: semanticLabel, image: true, child: art);
  }
}

class _WechefMealEmblemPainter extends CustomPainter {
  const _WechefMealEmblemPainter({required this.slot, required this.color});

  final MealSlot slot;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sw = (w * 0.082).clamp(1.45, 2.2);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final thin = Paint()
      ..color = color.withValues(alpha: 0.62)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (sw * 0.72).clamp(1.0, 1.55)
      ..strokeCap = StrokeCap.round;

    switch (slot) {
      case MealSlot.breakfast:
        // 晨光：地平线 + 升起半轮朝阳 + 五道扇形晨光
        final horizonY = h * 0.70;
        final cx = w * 0.50;
        canvas.drawLine(
          Offset(w * 0.12, horizonY),
          Offset(w * 0.88, horizonY),
          stroke,
        );
        // 半日升起
        final sunR = w * 0.22;
        canvas.drawArc(
          Rect.fromCircle(center: Offset(cx, horizonY), radius: sunR),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        // 五道晨曦放射线（-152°, -121°, -90°, -59°, -28°）
        for (final deg in const [-152.0, -121.0, -90.0, -59.0, -28.0]) {
          final rad = deg * math.pi / 180.0;
          final inner = sunR + w * 0.095;
          final outer = deg == -90.0 ? sunR + w * 0.22 : sunR + w * 0.18;
          canvas.drawLine(
            Offset(cx + math.cos(rad) * inner, horizonY + math.sin(rad) * inner),
            Offset(cx + math.cos(rad) * outer, horizonY + math.sin(rad) * outer),
            stroke,
          );
        }
        // 地平线下轻柔晨雾微光短线
        canvas.drawLine(
          Offset(w * 0.30, h * 0.84),
          Offset(w * 0.70, h * 0.84),
          thin,
        );
      case MealSlot.lunch:
        // 正午：正中满日几何 + 八方长短交替经纬光芒
        final c = Offset(w * 0.50, h * 0.50);
        final r = w * 0.19;
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = color.withValues(alpha: 0.14)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(c, r, stroke);
        canvas.drawCircle(c, r * 0.44, thin);
        for (var i = 0; i < 8; i++) {
          final angle = i * math.pi / 4;
          final cardinal = i.isEven;
          final inner = r + w * 0.095;
          final outer = cardinal ? r + w * 0.25 : r + w * 0.18;
          canvas.drawLine(
            c + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
            c + Offset(math.cos(angle) * outer, math.sin(angle) * outer),
            cardinal ? stroke : thin,
          );
        }
      case MealSlot.dinner:
        // 落日：微弯暮色弧线 + 偏左低落晚霞弧 + 右上弯月与一点晚星
        final horizon = Path()
          ..moveTo(w * 0.12, h * 0.77)
          ..quadraticBezierTo(w * 0.50, h * 0.67, w * 0.88, h * 0.77);
        canvas.drawPath(horizon, stroke);
        // 低沉日弧
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(w * 0.38, h * 0.73),
            width: w * 0.36,
            height: h * 0.26,
          ),
          math.pi * 1.06,
          math.pi * 0.88,
          false,
          stroke,
        );
        // 右上细弯月（暮色标识）
        final moon = Path()
          ..moveTo(w * 0.72, h * 0.17)
          ..arcToPoint(
            Offset(w * 0.84, h * 0.44),
            radius: Radius.circular(w * 0.19),
            clockwise: false,
            largeArc: true,
          )
          ..arcToPoint(
            Offset(w * 0.72, h * 0.17),
            radius: Radius.circular(w * 0.14),
            clockwise: true,
          );
        canvas.drawPath(moon, stroke);
        // 左上微光暮星点
        canvas.drawCircle(
          Offset(w * 0.26, h * 0.29),
          (w * 0.042).clamp(1.2, 2.2),
          Paint()..color = color,
        );
        // 下方轻暮水纹
        canvas.drawLine(
          Offset(w * 0.28, h * 0.86),
          Offset(w * 0.58, h * 0.86),
          thin,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _WechefMealEmblemPainter old) =>
      old.slot != slot || old.color != color;
}

/// Wechef 100% 原创陶瓷器皿占位图（当菜谱暂无真实成品图时使用，绝不拿洗菜/切菜图冒充成菜）
class WechefDishVessel extends StatelessWidget {
  const WechefDishVessel({
    super.key,
    required this.kind,
    this.dishName,
    this.height,
  });

  final String kind;
  final String? dishName;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      image: true,
      label: dishName == null ? '$kind器皿示意' : '$dishName器皿示意',
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _WechefDishVesselPainter(
            kind: kind,
            dishName: dishName ?? '',
            isDark: isDark,
          ),
        ),
      ),
    );
  }
}

class _WechefDishVesselPainter extends CustomPainter {
  const _WechefDishVesselPainter({
    required this.kind,
    required this.dishName,
    required this.isDark,
  });

  final String kind;
  final String dishName;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final isSoup = kind.contains('汤') || dishName.contains('汤') || dishName.contains('羹');
    final isStaple =
        kind.contains('主食') ||
        dishName.contains('饭') ||
        dishName.contains('粥') ||
        dishName.contains('面');
    final isVeg = kind.contains('蔬') || kind.contains('素') || kind.contains('凉');
    final isBreakfast = kind.contains('早') || dishName.contains('燕麦') || dishName.contains('蛋');

    final (bgStart, bgEnd, tint) = isSoup
        ? (
            isDark ? const Color(0xFF28201E) : const Color(0xFFF6ECE3),
            isDark ? const Color(0xFF1C1617) : const Color(0xFFECDDD0),
            isDark ? const Color(0xFFE6A578) : const Color(0xFFB86B43),
          )
        : isStaple
        ? (
            isDark ? const Color(0xFF24211E) : const Color(0xFFF7F2EA),
            isDark ? const Color(0xFF191716) : const Color(0xFFEDE4D6),
            isDark ? const Color(0xFFD9C09C) : const Color(0xFF8B7355),
          )
        : isVeg
        ? (
            isDark ? const Color(0xFF1D2421) : const Color(0xFFEEF3EC),
            isDark ? const Color(0xFF141A18) : const Color(0xFFE0E9DD),
            isDark ? const Color(0xFF91BDA5) : const Color(0xFF4B7760),
          )
        : isBreakfast
        ? (
            isDark ? const Color(0xFF27211C) : const Color(0xFFF8F1E5),
            isDark ? const Color(0xFF1B1715) : const Color(0xFFEEE2CD),
            isDark ? const Color(0xFFE8BE78) : const Color(0xFFB88332),
          )
        : (
            isDark ? const Color(0xFF271F21) : const Color(0xFFF7EEE9),
            isDark ? const Color(0xFF1B1519) : const Color(0xFFEDDFD6),
            isDark ? const Color(0xFFEB9B73) : const Color(0xFFC45C3B),
          );

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bgStart, bgEnd],
        ).createShader(rect),
    );

    final cx = size.width * 0.5;
    final cy = size.height * 0.54;
    final unit = math.min(size.width, size.height);
    final sw = (unit * 0.038).clamp(1.2, 2.2);

    // 柔和釉面环境光晕
    canvas.drawCircle(
      Offset(cx, cy),
      unit * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [tint.withValues(alpha: isDark ? 0.16 : 0.13), Colors.transparent],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: unit * 0.42)),
    );

    final stroke = Paint()
      ..color = tint
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final softStroke = Paint()
      ..color = tint.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (sw * 0.7).clamp(0.9, 1.5)
      ..strokeCap = StrokeCap.round;
    final glaze = Paint()
      ..color = isDark ? tint.withValues(alpha: 0.12) : const Color(0x88FFFFFF)
      ..style = PaintingStyle.fill;

    if (isSoup) {
      // 砂锅 / 汤盅
      final body = Rect.fromCenter(
        center: Offset(cx, cy + unit * 0.05),
        width: unit * 0.52,
        height: unit * 0.36,
      );
      final pot = Path()
        ..moveTo(body.left, body.top + unit * 0.04)
        ..quadraticBezierTo(body.left, body.bottom, cx, body.bottom)
        ..quadraticBezierTo(body.right, body.bottom, body.right, body.top + unit * 0.04)
        ..close();
      canvas.drawPath(pot, glaze);
      canvas.drawPath(pot, stroke);
      // 锅盖微弧与顶钮
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx, body.top + unit * 0.04),
          width: unit * 0.54,
          height: unit * 0.22,
        ),
        math.pi,
        math.pi,
        false,
        stroke,
      );
      canvas.drawCircle(Offset(cx, body.top - unit * 0.095), unit * 0.032, stroke);
      // 锅耳
      canvas.drawLine(
        Offset(body.left - unit * 0.06, body.top + unit * 0.08),
        Offset(body.left, body.top + unit * 0.08),
        stroke,
      );
      canvas.drawLine(
        Offset(body.right, body.top + unit * 0.08),
        Offset(body.right + unit * 0.06, body.top + unit * 0.08),
        stroke,
      );
    } else if (isStaple) {
      // 深瓷饭碗 + 筷箸 + 轻蒸汽
      final bowlTop = cy - unit * 0.04;
      final bowlW = unit * 0.54;
      final bowl = Path()
        ..moveTo(cx - bowlW * 0.5, bowlTop)
        ..quadraticBezierTo(cx - bowlW * 0.44, cy + unit * 0.24, cx, cy + unit * 0.24)
        ..quadraticBezierTo(cx + bowlW * 0.44, cy + unit * 0.24, cx + bowlW * 0.5, bowlTop)
        ..close();
      canvas.drawPath(bowl, glaze);
      canvas.drawPath(bowl, stroke);
      // 碗足
      canvas.drawLine(
        Offset(cx - unit * 0.12, cy + unit * 0.28),
        Offset(cx + unit * 0.12, cy + unit * 0.28),
        stroke,
      );
      // 轻蒸汽两缕
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx - unit * 0.08, bowlTop - unit * 0.12),
          width: unit * 0.08,
          height: unit * 0.14,
        ),
        math.pi * 0.6,
        math.pi * 0.85,
        false,
        softStroke,
      );
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx + unit * 0.08, bowlTop - unit * 0.14),
          width: unit * 0.08,
          height: unit * 0.16,
        ),
        math.pi * 0.6,
        math.pi * 0.85,
        false,
        softStroke,
      );
    } else if (isVeg) {
      // 浅釉瓷盘（俯视双环 + 轻叶纹）
      final r = unit * 0.30;
      canvas.drawCircle(Offset(cx, cy), r, glaze);
      canvas.drawCircle(Offset(cx, cy), r, stroke);
      canvas.drawCircle(Offset(cx, cy), r * 0.66, softStroke);
      // 简约箸影
      canvas.drawLine(
        Offset(cx + r * 0.42, cy - r * 0.92),
        Offset(cx + r * 1.02, cy - r * 0.34),
        softStroke,
      );
    } else {
      // 椭圆长瓷盘（热菜/荤菜）
      final outer = Rect.fromCenter(
        center: Offset(cx, cy),
        width: unit * 0.68,
        height: unit * 0.42,
      );
      canvas.drawOval(outer, glaze);
      canvas.drawOval(outer, stroke);
      canvas.drawOval(outer.deflate(unit * 0.075), softStroke);
      // 底部瓷盘托影
      canvas.drawLine(
        Offset(cx - unit * 0.16, cy + unit * 0.28),
        Offset(cx + unit * 0.16, cy + unit * 0.28),
        softStroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WechefDishVesselPainter old) =>
      old.kind != kind || old.dishName != dishName || old.isDark != isDark;
}
