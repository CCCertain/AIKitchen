import 'package:material_ui/material_ui.dart';

/// =============================================================
/// Wechef 微厨 · 统一视觉系统
/// 纸感暖白为底、墨色为骨、陶土点缀；衬线标题承载温度。
/// 动效原则：快进慢出、不弹跳、不炫技，服务于信息层级与操作反馈。
/// =============================================================
class Wc {
  Wc._();

  // ---- 色彩 ----
  static const paper = Color(0xFFFAF8F5); // 页面底色
  static const grouped = Color(0xFFF3F1EC); // iOS 分组列表底色（莫兰迪灰）
  static const fill = Color(0x0F1C1A18); // iOS 填充色：搜索框 / 分段控件底
  static const surface = Color(0xFFFFFFFF); // 卡片 / 纸张
  static const ink = Color(0xFF1C1A18); // 标题 / 主按钮
  static const inkSoft = Color(0xFF4A453F); // 次级正文
  static const muted = Color(0xFF8C857C); // 辅助说明
  static const faint = Color(0xFFB7B0A6); // 占位 / 禁用
  static const line = Color(0xFFEBE6DE); // 分隔线
  static const lineStrong = Color(0xFFDCD5CB); // 描边
  static const accent = Color(0xFF9C5A3C); // 陶土 · 强调
  static const accentSoft = Color(0xFFF4E9E2); // 陶土浅底
  static const green = Color(0xFF3E5846); // 通过 / 完成态
  static const greenSoft = Color(0xFFEAF0EA);
  static const gold = Color(0xFFB08D57); // 香槟金 · 荣誉点缀

  // ---- 圆角 / 间距 ----
  static const radiusSm = 10.0;
  static const radius = 16.0;
  static const radiusLg = 20.0;
  static const gap = 16.0;
  static const pagePadding = EdgeInsets.symmetric(horizontal: 22);

  // ---- 动效 ----
  static const curve = Cubic(0.22, 1, 0.36, 1);
  static const fast = Duration(milliseconds: 180);
  static const normal = Duration(milliseconds: 420);
  static const slow = Duration(milliseconds: 560);

  // ---- 阴影 ----
  static final cardShadow = [
    BoxShadow(
      color: ink.withValues(alpha: .05),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];
  static final floatShadow = [
    BoxShadow(
      color: ink.withValues(alpha: .10),
      blurRadius: 34,
      offset: const Offset(0, 16),
    ),
  ];

  // ---- 文字 ----
  static const serif = 'Songti SC';
  static TextStyle get display => const TextStyle(
        fontSize: 27,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.35,
        letterSpacing: .4,
      );
  static TextStyle get title => const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: ink,
        letterSpacing: .4,
      );
  static TextStyle get body =>
      const TextStyle(fontSize: 13.5, height: 1.75, color: inkSoft);
  static TextStyle get caption => const TextStyle(fontSize: 12, color: muted);
  static TextStyle get eyebrow => const TextStyle(
        fontSize: 10.5,
        letterSpacing: 2.4,
        fontWeight: FontWeight.w700,
        color: accent,
      );
}

/// 卡片：纸面白 + 细描边 + 柔和投影
class WcCard extends StatelessWidget {
  const WcCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final card = AnimatedContainer(
      duration: Wc.fast,
      curve: Wc.curve,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? Wc.surface,
        borderRadius: BorderRadius.circular(Wc.radius),
        border: Border.all(color: Wc.line),
        boxShadow: Wc.cardShadow,
      ),
      child: child,
    );
    if (onTap == null) return card;
    return WcPressable(onTap: onTap!, child: card);
  }
}

/// 按压反馈：轻微缩放 + 透明度，克制而明确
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
        child: AnimatedScale(
          scale: _down ? .975 : 1,
          duration: Wc.fast,
          curve: Wc.curve,
          child: AnimatedOpacity(
            opacity: _down ? .88 : 1,
            duration: Wc.fast,
            child: widget.child,
          ),
        ),
      );
}

/// 错峰入场：上浮 14px + 淡入，用于列表与页面区块
class WcReveal extends StatefulWidget {
  const WcReveal({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  State<WcReveal> createState() => _WcRevealState();
}

class _WcRevealState extends State<WcReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Wc.slow,
  );

  @override
  void initState() {
    super.initState();
    final delay = Duration(milliseconds: 55 * widget.index.clamp(0, 10) + 60);
    Future.delayed(delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = CurvedAnimation(parent: _c, curve: Wc.curve);
    return AnimatedBuilder(
      animation: anim,
      builder: (context, child) => Opacity(
        opacity: anim.value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - anim.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// 标签：陶土 = 能力 / 属性，绿 = 状态
class WcTag extends StatelessWidget {
  const WcTag(this.text, {super.key, this.positive = false});

  final String text;
  final bool positive;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: positive ? Wc.greenSoft : Wc.accentSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: positive ? Wc.green : Wc.accent,
          ),
        ),
      );
}

/// 区块标题：衬线感大标题 + 右侧入口
class WcSectionTitle extends StatelessWidget {
  const WcSectionTitle(this.title, {super.key, this.action, this.onTap});

  final String title;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(title, style: Wc.title)),
            if (action != null)
              GestureDetector(
                onTap: onTap,
                child: Row(
                  children: [
                    Text(action!, style: Wc.caption),
                    const Icon(Icons.chevron_right, size: 15, color: Wc.muted),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// 方向性页面转场：自右侧滑入 + 淡入，与原型一致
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
    final curved = CurvedAnimation(parent: animation, curve: Wc.curve);
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(.09, 0), end: Offset.zero)
          .animate(curved),
      child: FadeTransition(opacity: curved, child: child),
    );
  }
}

/// Apple 大标题：34pt 粗体无衬线 + 上方副标题，右側可放品牌标
class WcLargeTitle extends StatelessWidget {
  const WcLargeTitle(this.title, {super.key, this.caption, this.trailing});

  final String title;
  final String? caption;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14, top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (caption != null)
                    Text(
                      caption!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Wc.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                      height: 1.16,
                      color: Wc.ink,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// iOS 分组卡片：白底大圆角 + 发丝分隔 + 柔和投影
class WcGroup extends StatelessWidget {
  const WcGroup({super.key, required this.children, this.margin});

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Wc.surface,
          borderRadius: BorderRadius.circular(Wc.radius),
          boxShadow: [
            BoxShadow(
              color: Wc.ink.withValues(alpha: .035),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                const Divider(height: .5, thickness: .5, indent: 16),
              children[i],
            ],
          ],
        ),
      );
}

/// iOS 分段控件：灰底轨道 + 白色选中滑块
class WcSegmented extends StatelessWidget {
  const WcSegmented({
    super.key,
    required this.options,
    required this.index,
    required this.onChanged,
  });

  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Wc.fill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            for (var i = 0; i < options.length; i++)
              Expanded(
                child: GestureDetector(
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: Wc.fast,
                    curve: Wc.curve,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == index ? Wc.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: i == index
                          ? [
                              BoxShadow(
                                color: Wc.ink.withValues(alpha: .10),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      options[i],
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: i == index
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: i == index ? Wc.ink : Wc.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// 轻提示：状态变化必须有可见回应
void showWcToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: Wc.ink,
      duration: const Duration(seconds: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      margin: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
      content: Row(
        children: [
          const Icon(Icons.check_circle_outline, size: 17, color: Wc.gold),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 12.5, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );
}
