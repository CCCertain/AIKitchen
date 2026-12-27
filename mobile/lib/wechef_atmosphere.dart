import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_calendar.dart' show MealSlot;

/// Wechef 全局日夜氛围模式：自动跟随本机时间，或手动切换日间丝瓷 / 夜间暖曜石。
/// 手动切换仅改变视觉氛围与细微措辞，绝不改写时间事实、餐次或进行中的任务。
enum WechefMoodMode {
  auto('自动'),
  day('日间'),
  night('夜间');

  const WechefMoodMode(this.label);
  final String label;
}

/// 液态玻璃 2.0 反光风格预设：
/// - soft（默认）：亮边带一点环境色，适合日常使用
/// - subtle：更克制的丝缎微光边，安静低眩光
/// - crystal：更清晰的高光弧与曲率折射，凸显通透厚晶感
enum WechefGlassStyle {
  soft('柔和', '亮边带一点环境色，适合日常使用', 0.65),
  subtle('微光', '丝缎微边，安静低眩光', 0.35),
  crystal('晶莹', '清晰高光弧与通透折射边缘', 0.92);

  const WechefGlassStyle(this.label, this.description, this.defaultGloss);
  final String label;
  final String description;
  final double defaultGloss;
}

class WechefMoodController extends ChangeNotifier {
  static const _storageKey = 'appearance';

  /// 液态玻璃反光档位全局固定为「微光」，日间与夜间所有页面统一生效。
  static const WechefGlassStyle fixedGlassStyle = WechefGlassStyle.subtle;

  WechefMoodMode _mode = WechefMoodMode.auto;

  WechefMoodMode get mode => _mode;
  WechefGlassStyle get glassStyle => fixedGlassStyle;
  double get glassGloss => fixedGlassStyle.defaultGloss;
  bool get reduceMotion => false;

  bool isNightFor(DateTime now) => switch (_mode) {
    WechefMoodMode.day => false,
    WechefMoodMode.night => true,
    WechefMoodMode.auto => now.hour < 6 || now.hour >= 18,
  };

  ThemeMode themeModeFor(DateTime now) =>
      isNightFor(now) ? ThemeMode.dark : ThemeMode.light;

  /// 从本地存储恢复主题偏好（仅恢复日间/夜间/自动模式；任何历史保存的非微光反光档位均统一忽略并锁定为「微光」）。
  void hydrateFromStore() {
    final stored = kitchen.object(_storageKey);
    final rawMode =
        (stored['theme_mode'] ?? stored['mood_mode'] ?? stored['mode'])
            as String?;
    final parsed = switch (rawMode) {
      'day' => WechefMoodMode.day,
      'night' => WechefMoodMode.night,
      'auto' => WechefMoodMode.auto,
      _ => null,
    };
    if (parsed != null && _mode != parsed) {
      _mode = parsed;
      notifyListeners();
    }
  }

  void toggleDayNight([DateTime? now]) {
    final current = isNightFor(now ?? DateTime.now());
    setMode(current ? WechefMoodMode.day : WechefMoodMode.night);
  }

  void setMode(WechefMoodMode next, {bool persist = true}) {
    if (_mode != next) {
      _mode = next;
      notifyListeners();
    }
    if (persist) {
      unawaited(
        kitchen.put(_storageKey, {
          'theme_mode': _mode.name,
          'glass_style': fixedGlassStyle.name,
        }),
      );
    }
  }

  /// 保留兼容方法签名但不允许偏离「微光」档位。
  void setGlassStyle(WechefGlassStyle _) {}

  /// 保留兼容方法签名但不允许偏离「微光」折射光泽。
  void setGlassGloss(double _) {}

  /// 保留兼容方法签名；原有页面动效按项目现有实现与系统无障碍设置运行。
  void setReduceMotion(bool _) {}

  @visibleForTesting
  void resetForTest() {
    _mode = WechefMoodMode.auto;
    notifyListeners();
  }
}

final wechefMood = WechefMoodController();

/// 日夜与语境文案引擎（主标题 <= 7 字杜绝窄屏孤字换行，严格遵循时间与任务事实）
typedef WechefCopy = ({
  String eyebrow,
  String headline,
  String subtitle,
  MealSlot suggestedSlot,
  bool isTomorrow,
});

class WechefContextCopy {
  WechefContextCopy._();

  static WechefCopy resolve({
    DateTime? now,
    MealSlot? selectedSlot,
    DateTime? selectedDate,
    bool isCooking = false,
    String? activeTaskTitle,
    int? remainingMinutes,
    int? activeStationsCount,
    bool isNightTheme = false,
  }) {
    final t = now ?? DateTime.now();
    final hour = t.hour;
    final today = DateTime(t.year, t.month, t.day);
    final chosenDay = selectedDate == null
        ? today
        : DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final isTomorrowDate = chosenDay.isAfter(today);

    // 1. 做饭中：优先呈现真实进度，省略寒暄；缺少可靠工位数时不伪造数字
    if (isCooking) {
      final eyebrow = (activeStationsCount != null && activeStationsCount > 1)
          ? '$activeStationsCount 个工位并行'
          : '实时灶台进行中';
      final rem = remainingMinutes == null
          ? '按当前节拍推进即可'
          : remainingMinutes <= 1
          ? '即将出锅，留意火候'
          : '约 $remainingMinutes 分钟后上桌';
      return (
        eyebrow: eyebrow,
        headline: activeTaskTitle == null || activeTaskTitle.isEmpty
            ? '正在推进本餐工序'
            : activeTaskTitle,
        subtitle: rem,
        suggestedSlot: selectedSlot ?? _defaultSlotForHour(hour),
        isTomorrow: false,
      );
    }

    final slot = selectedSlot ?? defaultSlotFor(t);
    final isLateNight = hour >= 22 || hour < 5;
    final isMorning = hour >= 5 && hour < 10;
    final isNoon = hour >= 10 && hour < 14;
    final isAfternoon = hour >= 14 && hour < 17;
    final isEvening = hour >= 17 && hour < 22;

    // 2. 跨日或夜间规划次日早餐：明确表达明天，绝不自动改成晚餐
    if (isTomorrowDate ||
        (selectedSlot == MealSlot.breakfast && (isEvening || isLateNight))) {
      return (
        eyebrow: '明天 · ${slot.label}',
        headline: '${slot.label}搭配',
        subtitle: '',
        suggestedSlot: slot,
        isTomorrow: true,
      );
    }

    // 3. 明确选中餐次时，餐次始终优先于本地时段（早晨选午餐绝不出现早安问候，夜间选早/午绝不改晚餐）
    if (selectedSlot != null) {
      final period = isMorning
          ? '上午'
          : isNoon
          ? '午间'
          : isAfternoon
          ? '午后'
          : isEvening
          ? '傍晚'
          : '深夜';
      final defaultSlot = defaultSlotFor(t);
      final eyebrow = selectedSlot == defaultSlot
          ? '$period · ${selectedSlot.label}'
          : selectedSlot == MealSlot.dinner &&
                (isMorning || isNoon || isAfternoon)
          ? '$period · 提前规划晚餐'
          : '$period · 规划${selectedSlot.label}';
      return (
        eyebrow: eyebrow,
        headline: '${selectedSlot.label}搭配',
        subtitle: '',
        suggestedSlot: selectedSlot,
        isTomorrow: false,
      );
    }

    // 4. 未指定餐次时，按本机真实时段给出主标题与默认餐次（切换日夜主题绝不改餐次）
    if (isMorning) {
      return (
        eyebrow: '上午 · 早餐时段',
        headline: '清晨选菜开火',
        subtitle: '',
        suggestedSlot: MealSlot.breakfast,
        isTomorrow: false,
      );
    }
    if (isNoon) {
      return (
        eyebrow: '午间 · 午餐时段',
        headline: '午间快火上桌',
        subtitle: '',
        suggestedSlot: MealSlot.lunch,
        isTomorrow: false,
      );
    }
    if (isAfternoon) {
      return (
        eyebrow: '午后 · 备餐时段',
        headline: '先排好这桌菜',
        subtitle: '',
        suggestedSlot: MealSlot.dinner,
        isTomorrow: false,
      );
    }
    if (isEvening) {
      return (
        eyebrow: '傍晚 · 晚餐时段',
        headline: '热菜齐桌开饭',
        subtitle: '',
        suggestedSlot: MealSlot.dinner,
        isTomorrow: false,
      );
    }
    return (
      eyebrow: '深夜 · 轻炊时段',
      headline: isNightTheme ? '深夜暖胃轻炊' : '深夜轻炊排程',
      subtitle: '',
      suggestedSlot: MealSlot.dinner,
      isTomorrow: false,
    );
  }

  /// 按本机时间推导首次打开默认餐次：5–10 早餐，10–14 午餐，其余晚餐。
  static MealSlot defaultSlotFor(DateTime now) => _defaultSlotForHour(now.hour);

  static MealSlot _defaultSlotForHour(int hour) {
    if (hour >= 5 && hour < 10) return MealSlot.breakfast;
    if (hour >= 10 && hour < 14) return MealSlot.lunch;
    return MealSlot.dinner;
  }
}

/// 丝瓷日间（Silk Porcelain）× 暖曜石夜间（Warm Obsidian）GPU 氛围背景
class WechefAtmosphereBackdrop extends StatefulWidget {
  const WechefAtmosphereBackdrop({
    super.key,
    required this.isNight,
    required this.child,
  });

  final bool isNight;
  final Widget child;

  @override
  State<WechefAtmosphereBackdrop> createState() =>
      _WechefAtmosphereBackdropState();
}

class _WechefAtmosphereBackdropState extends State<WechefAtmosphereBackdrop>
    with TickerProviderStateMixin {
  static ui.FragmentProgram? _cachedProgram;
  static bool _loadAttempted = false;

  ui.FragmentProgram? _program;
  late final AnimationController _timeCtrl;
  late final AnimationController _nightCtrl;

  @override
  void initState() {
    super.initState();
    _timeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _nightCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
      value: widget.isNight ? 1.0 : 0.0,
    );
    wechefMood.addListener(_syncAnimation);
    _loadShader();
    _syncAnimation();
  }

  Future<void> _loadShader() async {
    if (_cachedProgram != null) {
      _program = _cachedProgram;
      _syncAnimation();
      return;
    }
    if (_loadAttempted) return;
    _loadAttempted = true;
    try {
      final p = await ui.FragmentProgram.fromAsset(
        'shaders/wechef_atmosphere.frag',
      );
      _cachedProgram = p;
      if (mounted) {
        setState(() => _program = p);
        _syncAnimation();
      }
    } catch (_) {}
  }

  void _syncAnimation() {
    if (!mounted) return;
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (!wechefMood.reduceMotion && !isTestBinding) {
      if (!_timeCtrl.isAnimating) _timeCtrl.repeat();
    } else {
      _timeCtrl.stop();
      if (isTestBinding) _timeCtrl.value = 0.08;
    }
  }

  @override
  void didUpdateWidget(covariant WechefAtmosphereBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isNight != widget.isNight) {
      _nightCtrl.animateTo(
        widget.isNight ? 1.0 : 0.0,
        curve: const Cubic(0.22, 1, 0.36, 1),
      );
    }
    _syncAnimation();
  }

  @override
  void dispose() {
    wechefMood.removeListener(_syncAnimation);
    _timeCtrl.dispose();
    _nightCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_timeCtrl, _nightCtrl]),
            builder: (context, _) {
              final phase = _timeCtrl.value * math.pi * 2.0;
              return Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _program != null
                        ? _ShaderAtmospherePainter(
                            program: _program!,
                            time: phase,
                            night: _nightCtrl.value,
                          )
                        : _FallbackWarmPainter(
                            night: _nightCtrl.value,
                            phase: phase,
                          ),
                  ),
                  CustomPaint(
                    painter: _CelestialOrbPainter(
                      night: _nightCtrl.value,
                      phase: phase,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
      widget.child,
    ],
  );
}

class _ShaderAtmospherePainter extends CustomPainter {
  const _ShaderAtmospherePainter({
    required this.program,
    required this.time,
    required this.night,
  });

  final ui.FragmentProgram program;
  final double time;
  final double night;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, time)
      ..setFloat(3, night);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _ShaderAtmospherePainter old) =>
      old.time != time || old.night != night || old.program != program;
}

class _FallbackWarmPainter extends CustomPainter {
  const _FallbackWarmPainter({required this.night, required this.phase});

  final double night;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final top = Color.lerp(
      const Color(0xFFFDFBF9),
      const Color(0xFF07080B),
      night,
    )!;
    final mid = Color.lerp(
      const Color(0xFFF9DEC9),
      const Color(0xFF2B2F39),
      night,
    )!;
    final low = Color.lerp(
      const Color(0xFFF3E6DF),
      const Color(0xFF11141A),
      night,
    )!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(math.sin(phase) * 0.35, -1.0),
          end: Alignment(-math.sin(phase) * 0.35, 1.0),
          colors: [top, mid, low],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect),
    );
    final orb1 = Offset(
      size.width * (0.68 + 0.16 * math.sin(phase)),
      size.height * (0.26 + 0.10 * math.cos(phase)),
    );
    canvas.drawCircle(
      orb1,
      size.width * 0.78,
      Paint()
        ..shader = RadialGradient(
          colors: [
            night > 0.5 ? const Color(0x52454C5C) : const Color(0x5AF8C29B),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: orb1, radius: size.width * 0.78)),
    );
    final orb2 = Offset(
      size.width * (0.22 + 0.18 * math.cos(phase + 1.5)),
      size.height * (0.78 + 0.09 * math.sin(phase + 1.0)),
    );
    canvas.drawCircle(
      orb2,
      size.width * 0.72,
      Paint()
        ..shader = RadialGradient(
          colors: [
            night > 0.5 ? const Color(0x423E4554) : const Color(0x46F0C0B6),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: orb2, radius: size.width * 0.72)),
    );
  }

  @override
  bool shouldRepaint(covariant _FallbackWarmPainter old) =>
      old.night != night || old.phase != phase;
}

/// 日间晨光太阳 × 夜间清澄弯月与微星背景层（柔和融入右上天际，不遮挡文字与控件）
class _CelestialOrbPainter extends CustomPainter {
  const _CelestialOrbPainter({required this.night, required this.phase});

  final double night;
  final double phase;

  static const _stars = [
    (0.11, 0.07, 1.3, 0.0),
    (0.24, 0.12, 1.0, 1.1),
    (0.36, 0.06, 1.5, 2.3),
    (0.51, 0.10, 1.1, 0.7),
    (0.64, 0.07, 1.4, 3.1),
    (0.71, 0.16, 1.0, 1.8),
    (0.16, 0.21, 1.1, 4.0),
    (0.42, 0.18, 0.9, 2.7),
    (0.60, 0.23, 1.2, 5.1),
    (0.92, 0.21, 1.1, 0.4),
    (0.08, 0.30, 0.9, 3.6),
    (0.87, 0.29, 1.0, 1.5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final dayAlpha = (1.0 - night).clamp(0.0, 1.0);
    final nightAlpha = night.clamp(0.0, 1.0);
    final baseX = size.width * 0.83;
    final baseY = math.min(size.height * 0.145, 132.0);
    final floatY = math.sin(phase) * 4.5;
    final floatX = math.cos(phase * 0.5) * 3.0;

    // 1. 日间 · 温润晨光太阳（呼吸光晕 + 缓慢流转光束 + 珠光暖阳球体）
    if (dayAlpha > 0.01) {
      final sunCenter = Offset(
        baseX + floatX,
        baseY + floatY + (1.0 - dayAlpha) * 26.0,
      );
      final breathe = 1.0 + 0.06 * math.sin(phase * 2.0);

      // 广域晨光暖晕
      final outerR = 112.0 * breathe;
      canvas.drawCircle(
        sunCenter,
        outerR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFD8A6).withValues(alpha: 0.42 * dayAlpha),
              const Color(0xFFFBC18D).withValues(alpha: 0.18 * dayAlpha),
              const Color(0xFFFBC18D).withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.46, 1.0],
          ).createShader(Rect.fromCircle(center: sunCenter, radius: outerR)),
      );

      // 缓慢旋转的 12 道轻透柔光射线
      canvas.save();
      canvas.translate(sunCenter.dx, sunCenter.dy);
      canvas.rotate(phase * 0.25);
      for (var i = 0; i < 12; i++) {
        final angle = (i / 12.0) * math.pi * 2.0;
        final rayLen = (i.isEven ? 52.0 : 40.0) * breathe;
        final p1 = Offset(math.cos(angle) * 25.0, math.sin(angle) * 25.0);
        final p2 = Offset(math.cos(angle) * rayLen, math.sin(angle) * rayLen);
        canvas.drawLine(
          p1,
          p2,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = i.isEven ? 2.1 : 1.3
            ..shader = ui.Gradient.linear(
              p1,
              p2,
              [
                const Color(0xFFFFE5B8).withValues(alpha: 0.34 * dayAlpha),
                const Color(0xFFFFE5B8).withValues(alpha: 0.0),
              ],
            ),
        );
      }
      canvas.restore();

      // 柔润太阳主体（奶白金心 → 暖杏边缘）
      const sunR = 22.0;
      canvas.drawCircle(
        sunCenter,
        sunR,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.25, -0.25),
            radius: 0.95,
            colors: [
              const Color(0xFFFFFEF8).withValues(alpha: 0.92 * dayAlpha),
              const Color(0xFFFFE3AE).withValues(alpha: 0.80 * dayAlpha),
              const Color(0xFFF6B97D).withValues(alpha: 0.56 * dayAlpha),
            ],
            stops: const [0.0, 0.58, 1.0],
          ).createShader(Rect.fromCircle(center: sunCenter, radius: sunR)),
      );
    }

    // 2. 夜间 · 银辉弯月 + 静谧呼吸微星
    if (nightAlpha > 0.01) {
      // 柔和散落微星与两颗微光十字星芒
      for (final (sx, sy, sr, seed) in _stars) {
        final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * 2.0 + seed));
        final pos = Offset(size.width * sx, size.height * sy);
        canvas.drawCircle(
          pos,
          sr,
          Paint()
            ..color = const Color(0xFFE6EEFF)
                .withValues(alpha: 0.68 * twinkle * nightAlpha),
        );
      }
      for (final (sx, sy, sp, seed) in const [
        (0.68, 0.11, 5.2, 0.6),
        (0.28, 0.09, 4.0, 2.4),
      ]) {
        final twinkle = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(phase * 2.0 + seed));
        final c = Offset(size.width * sx, size.height * sy);
        final starPaint = Paint()
          ..color = const Color(0xFFF0F5FF)
              .withValues(alpha: 0.62 * twinkle * nightAlpha)
          ..strokeWidth = 1.0
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(c.dx - sp, c.dy), Offset(c.dx + sp, c.dy), starPaint);
        canvas.drawLine(Offset(c.dx, c.dy - sp), Offset(c.dx, c.dy + sp), starPaint);
      }

      final moonCenter = Offset(
        baseX - floatX,
        baseY + floatY + (1.0 - nightAlpha) * 26.0,
      );
      final breathe = 1.0 + 0.05 * math.sin(phase * 2.0 + 0.8);

      // 广域银白月晕（低饱和冷灰银，不发蓝）
      final haloR = 112.0 * breathe;
      canvas.drawCircle(
        moonCenter,
        haloR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFE6ECF5).withValues(alpha: 0.20 * nightAlpha),
              const Color(0xFF9AA5B8).withValues(alpha: 0.08 * nightAlpha),
              const Color(0xFF9AA5B8).withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.44, 1.0],
          ).createShader(Rect.fromCircle(center: moonCenter, radius: haloR)),
      );

      // 暗面薄雾微光轮廓（模拟真实月相地球照）
      const moonR = 23.0;
      canvas.drawCircle(
        moonCenter,
        moonR,
        Paint()
          ..color = const Color(0xFFB4BDCB).withValues(alpha: 0.10 * nightAlpha),
      );

      // 精致立体弯月（PathOperation.difference 精准月牙）
      final fullMoon = Path()
        ..addOval(Rect.fromCircle(center: moonCenter, radius: moonR));
      final shadowCut = Path()
        ..addOval(
          Rect.fromCircle(
            center: moonCenter.translate(9.2, -5.8),
            radius: moonR * 0.90,
          ),
        );
      final crescent = Path.combine(PathOperation.difference, fullMoon, shadowCut);

      canvas.drawPath(
        crescent,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFFFFFFFF).withValues(alpha: 0.95 * nightAlpha),
              const Color(0xFFEAEFF6).withValues(alpha: 0.86 * nightAlpha),
              const Color(0xFFC4CEDE).withValues(alpha: 0.72 * nightAlpha),
            ],
          ).createShader(Rect.fromCircle(center: moonCenter, radius: moonR)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CelestialOrbPainter old) =>
      old.night != night || old.phase != phase;
}
