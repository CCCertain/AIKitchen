import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'wechef_atmosphere.dart';
import 'wechef_liquid_glass.dart';

export 'wechef_liquid_glass.dart';

/// =============================================================
/// Wechef 静谧轻盈厨艺视觉令牌：
/// - 日间：晨光桃瓷（Luminous Ivory-Peach Porcelain）× 透光丝玻璃 × 暖espresso墨 × 温润柿红
/// - 夜间：暮色绒靛紫（Velvet Dusk-Indigo & Smoked Plum）× 透光暮玻璃 × 烛光暖琥珀桃
/// =============================================================
class Wc {
  Wc._();

  static const fontSans = 'Roboto';

  // ---- 日间基础令牌（晨光桃瓷 × 轻盈丝玻璃 × 暖espresso墨）----
  static const paper = Color(0xFFFBF5F0);
  static const grouped = Color(0xFFFBF5F0);
  static const canvasTop = Color(0xFFFDFBF9);
  static const subtle = Color(0xFFF5ECE6);
  static const fill = Color(0xFFF5ECE6);
  static const surface = Color(0xB8FFFFFF);
  static const ink = Color(0xFF211A17);
  static const inkSoft = Color(0xFF6B5E57);
  static const muted = Color(0xFF6B5E57);
  static const faint = Color(0xFF968981);
  static const line = Color(0x14211A17); // whisper-soft hairline
  static const lineStrong = Color(0x22211A17);

  // ---- 品牌与功能语义色（日间：曜石黑金 Obsidian Black-Gold × 香槟金 × 鼠尾草青，零违和红）----
  static const accent = Color(0xFF241F1C); // 曜石深咖黑 Obsidian Espresso Black（纯白文字高对比）
  static const accentHover = Color(0xFF3A332E);
  static const accentSoft = Color(0x17241F1C);
  static const brass = Color(0xFFB87A35); // 香槟暖金 Champagne Gold（火候与计时）
  static const brassSoft = Color(0x24B87A35);
  static const slate = Color(0xFF2F725B); // 温润鼠尾草青 Warm Sage（并行准备）
  static const slateSoft = Color(0x212F725B);
  static const green = Color(0xFF2F725B); // 清雅草木青
  static const greenSoft = Color(0x212F725B);
  static const oak = Color(0xFFCFA582);
  static const terracotta = Color(0xFFC07F45); // 仅用于 3D 砂锅陶土色
  static const gold = Color(0xFFB87A35);

  // ---- 次级深色舞台兼容令牌（墨岩星灰，供深卡与提示条复用）----
  static const obsidian = Color(0xFF14171E);
  static const obsidianGlow = Color(0xFF1D222C);
  static const copper = Color(0xFFEBBF7D); // 夜间香槟暖金高亮
  static const mistBlue = Color(0xFF8BC2B4);
  static const walnut = Color(0xFF523C34);
  static const glassLight = Color(0x99FFFFFF);
  static const glassBorder = Color(0xD9FFFFFF);

  // ---- 延误与状态色（日间采用温润栗棕 Warm Chestnut-Umber，醒目克制不刺眼）----
  static const due = Color(0xFF9E5A36);
  static const dueSoft = Color(0x1F9E5A36);
  static const paused = Color(0xFFB87A35);
  static const pausedSoft = Color(0x24B87A35);

  // ---- 圆角 / 间距（4/8dp 呼吸节律）----
  static const radiusSm = 14.0;
  static const radius = 22.0;
  static const radiusLg = 28.0;
  static const gap = 16.0;
  static const pagePadding = EdgeInsets.symmetric(horizontal: 18);

  // ---- 动效 ----
  static const curve = Cubic(0.22, 1, 0.36, 1);
  static const fast = Duration(milliseconds: 140);
  static const normal = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 480);

  // ---- 轻盈空气感投影 ----
  static final cardShadow = [
    BoxShadow(
      color: const Color(0xFF4A2E1F).withValues(alpha: 0.045),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
    BoxShadow(
      color: const Color(0xFF4A2E1F).withValues(alpha: 0.018),
      blurRadius: 4,
      offset: const Offset(0, 1),
    ),
  ];
  static final heroShadow = [
    BoxShadow(
      color: const Color(0xFF24161D).withValues(alpha: 0.14),
      blurRadius: 30,
      offset: const Offset(0, 10),
    ),
  ];
  static final floatShadow = [
    BoxShadow(
      color: const Color(0xFF4A2E1F).withValues(alpha: 0.075),
      blurRadius: 26,
      offset: const Offset(0, 8),
    ),
  ];

  // ---- 排印（舒展宋体衬线 + 清晰正文 + 轻盈等宽焦点数）----
  static const serif = 'serif';
  static const serifFallback = [
    'Noto Serif CJK SC',
    'Source Han Serif CN',
    'Songti SC',
    'STSong',
    'SimSun',
  ];

  static TextStyle serifDisplay(Color color, {double size = 28}) => TextStyle(
    fontFamily: serif,
    fontFamilyFallback: serifFallback,
    fontSize: size,
    fontWeight: FontWeight.w500,
    color: color,
    height: 1.26,
    letterSpacing: 0.5,
  );

  static TextStyle serifTitle(Color color, {double size = 20}) => TextStyle(
    fontFamily: serif,
    fontFamilyFallback: serifFallback,
    fontSize: size,
    fontWeight: FontWeight.w500,
    color: color,
    height: 1.28,
    letterSpacing: 0.3,
  );

  static TextStyle heroClock(Color color, {double size = 44}) => TextStyle(
    fontFamily: fontSans,
    fontSize: size,
    fontWeight: FontWeight.w300,
    color: color,
    height: 1.06,
    letterSpacing: -0.8,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static TextStyle microEyebrow(Color color) => TextStyle(
    fontFamily: fontSans,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    color: color,
    letterSpacing: 1.15,
    height: 1.3,
  );

  static TextStyle get display => const TextStyle(
    fontFamily: fontSans,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    color: ink,
    height: 1.22,
    letterSpacing: -0.5,
  );
  static TextStyle get title => const TextStyle(
    fontFamily: fontSans,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: ink,
    height: 1.32,
    letterSpacing: -0.25,
  );
  static TextStyle get action => const TextStyle(
    fontFamily: fontSans,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    color: ink,
    height: 1.28,
    letterSpacing: -0.25,
  );
  static TextStyle get timer => const TextStyle(
    fontFamily: fontSans,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    color: ink,
    height: 1.1,
    letterSpacing: -0.9,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static TextStyle get body => const TextStyle(
    fontFamily: fontSans,
    fontSize: 15,
    height: 1.5,
    color: ink,
  );
  static TextStyle get caption => const TextStyle(
    fontFamily: fontSans,
    fontSize: 13,
    height: 1.4,
    color: muted,
  );
  static TextStyle get eyebrow => const TextStyle(
    fontFamily: fontSans,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: accent,
    letterSpacing: 0.65,
  );
}

/// 日夜自适应色板（含专属 Deep Smoked-Iron Hero Surface 令牌）
class WcPalette {
  const WcPalette._({
    required this.isDark,
    required this.canvas,
    required this.surface,
    required this.dialogSurface,
    required this.glass,
    required this.glassStrong,
    required this.subtle,
    required this.ink,
    required this.inkSoft,
    required this.faint,
    required this.line,
    required this.glassEdge,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.warm,
    required this.warmSoft,
    required this.brass,
    required this.slate,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.successSoft,
    required this.heroBg,
    required this.heroBgAlt,
    required this.heroInk,
    required this.heroMuted,
    required this.heroEdge,
    required this.heroAccent,
  });

  final bool isDark;
  final Color canvas;
  final Color surface;
  /// 弹窗与底部浮层专用不透明底色，避免背景文字透出影响阅读。
  final Color dialogSurface;
  final Color glass;
  final Color glassStrong;
  final Color subtle;
  final Color ink;
  final Color inkSoft;
  final Color faint;
  final Color line;
  final Color glassEdge;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color warm;
  final Color warmSoft;
  final Color brass;
  final Color slate;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color successSoft;

  // Deep Smoked-Iron Dark Hero Surface tokens (contrasting dark hero in both modes)
  final Color heroBg;
  final Color heroBgAlt;
  final Color heroInk;
  final Color heroMuted;
  final Color heroEdge;
  final Color heroAccent;

  static const light = WcPalette._(
    isDark: false,
    canvas: Wc.paper,
    surface: Color(0xB8FFFFFF), // 72% translucent frosted porcelain silk glass
    dialogSurface: Color(0xFFFFFDFB), // opaque warm porcelain for dialogs
    glass: Color(0x99FFFFFF), // 60% weightless frosted silk glass
    glassStrong: Color(0xD6FFFFFF), // 84% floating rail frosted glass
    subtle: Color(0x73FFFFFF),
    ink: Wc.ink,
    inkSoft: Wc.inkSoft,
    faint: Wc.faint,
    line: Wc.line,
    glassEdge: Color(0xD6FFFFFF), // luminous white specular rim
    accent: Wc.accent,
    onAccent: Colors.white,
    accentSoft: Wc.accentSoft,
    warm: Wc.brass,
    warmSoft: Wc.brassSoft,
    brass: Wc.brass,
    slate: Wc.slate,
    danger: Wc.due,
    dangerSoft: Wc.dueSoft,
    success: Wc.green,
    successSoft: Wc.greenSoft,
    heroBg: Color(0xE0261F25),
    heroBgAlt: Color(0xD431252C),
    heroInk: Color(0xFFFBF5F0),
    heroMuted: Color(0xFFCBBFB8),
    heroEdge: Color(0x33FFEAD9),
    heroAccent: Wc.copper,
  );

  static const dark = WcPalette._(
    isDark: true,
    canvas: Color(0xFF0A0C0F), // 墨岩星灰深炭夜底（极低饱和，告别发蓝）
    surface: Color(0xBD181C24), // 清透石墨磨砂玻璃
    dialogSurface: Color(0xFF181C24), // 不透明深石墨弹窗底色
    glass: Color(0xA8161A22), // 柔和炭灰透光玻璃
    glassStrong: Color(0xD911141B),
    subtle: Color(0x66202530),
    ink: Color(0xFFF3F5F8),
    inkSoft: Color(0xFFB3BAC6),
    faint: Color(0xFF7A8291),
    line: Color(0x1EE6EEF8),
    glassEdge: Color(0x2AE6EEF8), // 极细银灰星光微边
    accent: Color(0xFFE6ECF5), // 柔和月银白主按钮（搭深石墨字 #11141A 极高对比）
    onAccent: Color(0xFF11141A),
    accentSoft: Color(0x24E6ECF5),
    warm: Color(0xFFEBBF7D), // 香槟暖金（火候、计时与即将检查）
    warmSoft: Color(0x29EBBF7D),
    brass: Color(0xFFEBBF7D),
    slate: Color(0xFF8BC2B4), // 浅玉松青（并行可开始提示）
    danger: Color(0xFFEB8274), // 柔和珊瑚暖红
    dangerSoft: Color(0x29EB8274),
    success: Color(0xFF7ED4B2), // 清玉薄荷
    successSoft: Color(0x247ED4B2),
    heroBg: Color(0xCC161A22),
    heroBgAlt: Color(0xB811141B),
    heroInk: Color(0xFFF3F5F8),
    heroMuted: Color(0xFFAEB6C4),
    heroEdge: Color(0x29E6EEF8),
    heroAccent: Color(0xFFEBBF7D),
  );

  static WcPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// Wechef 招牌深色焦点容器（Deep Smoked-Iron Dark Hero Surface）
/// 在丝瓷日间提供极具张力的暗灶社论对比，在暖曜石夜间保持精致香槟高光微边。
class WcHeroSurface extends StatelessWidget {
  const WcHeroSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.radius = Wc.radiusLg,
    this.onTap,
    this.glowAlignment = const Alignment(0.86, -0.88),
    this.glowColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final VoidCallback? onTap;
  final Alignment glowAlignment;
  final Color? glowColor;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final aura =
        glowColor ?? (p.isDark ? const Color(0xFFB6C3D8) : p.heroAccent);
    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.heroBg, p.heroBgAlt],
        ),
        border: Border.all(color: p.heroEdge, width: 1.0),
        boxShadow: p.isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.36),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ]
            : Wc.heroShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 0.5),
        child: Stack(
          children: [
            // 极克制炉火漫反射光晕
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: glowAlignment,
                      radius: 1.15,
                      colors: [
                        aura.withValues(alpha: 0.14),
                        aura.withValues(alpha: 0.03),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),
            ),
            // 顶部细高光边线（日间香槟暖白，夜间清透银白）
            Positioned(
              top: 0,
              left: 20,
              right: 20,
              height: 1,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        p.isDark
                            ? const Color(0x3DEAF0F8)
                            : const Color(0x4DFFEAD6),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return card;
    return WcPressable(onTap: onTap!, child: card);
  }
}

/// 滚动驱动空间景深容器（Scroll-Driven Kinetic Depth）
/// 自动监听外层 Scrollable（或显式传入 controller），在滚动时赋予柔和纵深位移动效，
/// 并严格遵循 wechefMood.reduceMotion 与系统减弱动画设置，零布局抖动。
class WcScrollParallax extends StatelessWidget {
  const WcScrollParallax({
    super.key,
    required this.child,
    this.maxOffset = 14.0,
    this.scaleDelta = 0.018,
    this.controller,
  });

  final Widget child;
  final double maxOffset;
  final double scaleDelta;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    if (wechefMood.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final scrollable = Scrollable.maybeOf(context);
    final Listenable? listenable = controller ?? scrollable?.position;
    if (listenable == null) return child;

    return AnimatedBuilder(
      animation: listenable,
      child: child,
      builder: (context, content) {
        double pixels = 0;
        if (controller != null && controller!.hasClients) {
          pixels = controller!.offset;
        } else if (scrollable != null && scrollable.position.hasPixels) {
          pixels = scrollable.position.pixels;
        }
        final progress = (pixels / 280.0).clamp(-0.35, 1.0);
        final dy = progress * maxOffset;
        final scale = 1.0 - (progress.clamp(0.0, 1.0) * scaleDelta);
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.topCenter,
            child: content,
          ),
        );
      },
    );
  }
}

/// 克制型磨砂玻璃容器：仅用于空间悬浮条与关键层次，不依赖全屏重度模糊
class WcGlass extends StatelessWidget {
  const WcGlass({
    super.key,
    required this.child,
    this.radius = Wc.radiusLg,
    this.padding = const EdgeInsets.all(16),
    this.strong = false,
    this.sigma = 14,
    this.borderColor,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool strong;
  final double sigma;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final blur =
        (wechefMood.reduceMotion || MediaQuery.disableAnimationsOf(context))
        ? 0.0
        : sigma;
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: strong ? p.glassStrong : p.glass,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? (p.isDark ? p.glassEdge : p.line),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: (p.isDark ? Colors.black : const Color(0xFF141210))
                .withValues(alpha: p.isDark ? 0.42 : 0.06),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (blur <= 0.1) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: box,
      ),
    );
  }
}

class WcCard extends StatelessWidget {
  const WcCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.color,
    this.radius = Wc.radius,
    this.borderColor,
    this.elevated = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;
  final Color? borderColor;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final card = AnimatedContainer(
      duration: Wc.fast,
      curve: Wc.curve,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? p.glass,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? (p.isDark ? p.glassEdge : p.glassEdge),
          width: 0.9,
        ),
        boxShadow: !elevated
            ? null
            : p.isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : Wc.cardShadow,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (onTap == null) return card;
    return WcPressable(onTap: onTap!, child: card);
  }
}

class WcPressable extends StatefulWidget {
  const WcPressable({super.key, required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<WcPressable> createState() => _WcPressableState();
}

class _WcPressableState extends State<WcPressable> {
  var _down = false;

  void _set(bool v) {
    if (v == _down) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onTapDown: (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    child: AnimatedOpacity(
      opacity: _down ? 0.84 : 1.0,
      duration: Wc.fast,
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

class WcReveal extends StatelessWidget {
  const WcReveal({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) => child;
}

class WcTag extends StatelessWidget {
  const WcTag(
    this.text, {
    super.key,
    this.positive = false,
    this.onDark = false,
    this.tone,
  });

  final String text;
  final bool positive;
  final bool onDark;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final Color bg;
    final Color fg;
    final Color border;
    if (onDark) {
      final accent = tone ?? (positive ? p.heroAccent : p.heroMuted);
      bg = positive || tone != null
          ? accent.withValues(alpha: 0.18)
          : const Color(0x18E6EEF8);
      fg = positive || tone != null ? accent : p.heroInk;
      border = accent.withValues(alpha: 0.28);
    } else if (tone != null) {
      bg = tone!.withValues(alpha: p.isDark ? 0.22 : 0.11);
      fg = tone!;
      border = tone!.withValues(alpha: 0.2);
    } else {
      bg = positive ? p.accentSoft : p.subtle;
      fg = positive ? p.accent : p.inkSoft;
      border = positive ? p.accent.withValues(alpha: 0.16) : p.line;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: Wc.fontSans,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1.2,
        ),
      ),
    );
  }
}

class WcSectionTitle extends StatelessWidget {
  const WcSectionTitle(
    this.title, {
    super.key,
    this.action,
    this.onTap,
    this.subtitle,
    this.onDark = false,
  });

  final String title;
  final String? action;
  final VoidCallback? onTap;
  final String? subtitle;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final titleColor = onDark ? p.heroInk : p.ink;
    final subColor = onDark ? p.heroMuted : p.inkSoft;
    final actionColor = onDark ? p.heroAccent : p.accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                    height: 1.28,
                    letterSpacing: -0.25,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        color: subColor,
                        height: 1.35,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (action != null)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        action!,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: actionColor,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right, size: 16, color: actionColor),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class WcPageTransitionsBuilder extends PageTransitionsBuilder {
  const WcPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context) || wechefMood.reduceMotion) {
      return child;
    }
    final curved = CurvedAnimation(parent: animation, curve: Wc.curve);
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0.04, 0),
        end: Offset.zero,
      ).animate(curved),
      child: FadeTransition(opacity: curved, child: child),
    );
  }
}

class WcLargeTitle extends StatelessWidget {
  const WcLargeTitle(this.title, {super.key, this.caption, this.trailing});

  final String title;
  final String? caption;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (caption != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      caption!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Wc.microEyebrow(p.inkSoft),
                    ),
                  ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Wc.serifDisplay(p.ink, size: 26),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class WcGroup extends StatelessWidget {
  const WcGroup({super.key, required this.children, this.margin});

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.glass,
        borderRadius: BorderRadius.circular(Wc.radius),
        border: Border.all(color: p.glassEdge, width: 0.9),
        boxShadow: p.isDark ? null : Wc.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(height: 0.5, thickness: 0.5, indent: 16, color: p.line),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class WcSegmented extends StatelessWidget {
  const WcSegmented({
    super.key,
    required this.options,
    required this.index,
    required this.onChanged,
    this.onDark = false,
  });

  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;
  final bool onDark;

  @override
  Widget build(BuildContext context) => WcLiquidSegmented(
    options: options,
    index: index,
    onChanged: onChanged,
    onDark: onDark,
  );
}

void showWcToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: Wc.obsidian,
      duration: const Duration(milliseconds: 1600),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0x2AE6EEF8), width: 0.8),
      ),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 86),
      content: Row(
        children: [
          const Icon(Icons.check_circle_outline, size: 18, color: Wc.copper),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 13.5,
                color: Color(0xFFF9F5F0),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

ThemeData buildWechefTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final p = isDark ? WcPalette.dark : WcPalette.light;
  final base = isDark ? ThemeData.dark() : ThemeData.light();
  final themedText = base.textTheme.apply(
    fontFamily: Wc.fontSans,
    bodyColor: p.ink,
    displayColor: p.ink,
  );
  return ThemeData(
    brightness: brightness,
    fontFamily: Wc.fontSans,
    colorScheme: ColorScheme.fromSeed(
      seedColor: p.accent,
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.brass,
      surface: p.canvas,
      onSurface: p.ink,
    ),
    scaffoldBackgroundColor: p.canvas,
    dividerColor: p.line,
    dividerTheme: DividerThemeData(color: p.line, thickness: 0.8),
    iconTheme: IconThemeData(size: 22, color: p.ink),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(
        iconSize: WidgetStatePropertyAll(22),
        minimumSize: WidgetStatePropertyAll(Size(48, 48)),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      toolbarHeight: 56,
      iconTheme: IconThemeData(size: 22, color: p.ink),
      titleTextStyle: TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 18.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: p.ink,
      ),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Wc.radius),
        side: BorderSide(color: p.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.dialogSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: const Color(0x40000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: p.line),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.dialogSurface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surface,
      selectedColor: p.ink,
      side: BorderSide(color: p.line),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontFamily: Wc.fontSans,
        fontWeight: FontWeight.w600,
        color: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return p.faint;
          if (states.contains(WidgetState.selected)) {
            return isDark ? const Color(0xFF0E0D0C) : Colors.white;
          }
          // Preserve deep espresso ink compatibility with widget_test chip contrast contract
          return isDark ? p.ink : const Color(0xFF1E1916);
        }),
      ),
      checkmarkColor: isDark ? const Color(0xFF0E0D0C) : Colors.white,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.accent,
      selectionHandleColor: p.accent,
      selectionColor: p.accent.withValues(alpha: 0.24),
    ),
    textTheme: themedText,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      hintStyle: TextStyle(fontFamily: Wc.fontSans, color: p.faint),
      labelStyle: TextStyle(fontFamily: Wc.fontSans, color: p.inkSoft),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: p.accent, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: Wc.fontSans,
          fontWeight: FontWeight.w600,
          fontSize: 15,
          letterSpacing: 0.2,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        backgroundColor: p.isDark
            ? const Color(0x381C212B)
            : const Color(0x80FFFFFF),
        side: BorderSide(color: p.isDark ? p.glassEdge : Wc.lineStrong, width: 0.9),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        textStyle: const TextStyle(
          fontFamily: Wc.fontSans,
          fontWeight: FontWeight.w500,
          fontSize: 14.5,
        ),
        shape: const StadiumBorder(),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Wc.obsidian,
      contentTextStyle: const TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 13.5,
        color: Color(0xFFF9F5F0),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0x2AE6EEF8), width: 0.8),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (isDark ? p.warm : p.accent)
            : p.line,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      titleTextStyle: TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        color: p.ink,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 12.5,
        color: p.inkSoft,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accent,
      linearTrackColor: p.line,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: WcPageTransitionsBuilder(),
        TargetPlatform.iOS: WcPageTransitionsBuilder(),
      },
    ),
  );
}
