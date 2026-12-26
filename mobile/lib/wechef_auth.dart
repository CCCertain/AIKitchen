import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart' show MealProblem;
import 'model_connection.dart';
import 'wechef_atmosphere.dart';
import 'wechef_brand.dart';
import 'wechef_icons.dart';
import 'wechef_profile.dart';
import 'wechef_theme.dart';

/// App 启动鉴权门控。
///
/// 只负责前端流程：登录 / 注册 / 访客进入。
/// 不读取、不保存账号密码，也不改动团队后端；正式接入时替换
/// [_WechefAuthPageState._submit] 中的演示延迟为团队 API 即可。
class WechefAuthGate extends StatefulWidget {
  const WechefAuthGate({super.key, required this.child});

  final Widget child;

  @override
  State<WechefAuthGate> createState() => _WechefAuthGateState();
}

class _WechefAuthGateState extends State<WechefAuthGate> {
  bool _entered = false;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Wc.normal,
    switchInCurve: Wc.curve,
    switchOutCurve: Wc.curve,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween<double>(begin: .985, end: 1).animate(animation),
        child: child,
      ),
    ),
    child: _entered
        ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
        : WechefAuthPage(
            key: const ValueKey('auth'),
            onEntered: () => setState(() => _entered = true),
          ),
  );
}

class WechefAuthPage extends StatefulWidget {
  const WechefAuthPage({
    super.key,
    required this.onEntered,
    this.clock,
    this.initialShowAuthForm = false,
    this.initialRegister = false,
  });

  final VoidCallback onEntered;
  final DateTime Function()? clock;
  final bool initialShowAuthForm;
  final bool initialRegister;

  /// 根据真实时间返回欢迎页时段眉标：
  /// 05:00-10:00 清晨 早餐时段；10:00-14:00 午间 午餐时段；
  /// 14:00-16:00 下午茶时段；16:00-21:00 傍晚 晚餐时段；21:00-05:00 深夜 夜宵时段。
  static String periodLabelFor(DateTime time) {
    final h = time.hour;
    if (h >= 5 && h < 10) return '清晨 早餐时段';
    if (h >= 10 && h < 14) return '午间 午餐时段';
    if (h >= 14 && h < 16) return '下午茶时段';
    if (h >= 16 && h < 21) return '傍晚 晚餐时段';
    return '深夜 夜宵时段';
  }

  @override
  State<WechefAuthPage> createState() => _WechefAuthPageState();
}

class _WechefAuthPageState extends State<WechefAuthPage> {
  final _name = TextEditingController();
  final _signature = TextEditingController();
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  Timer? _clockTimer;
  late DateTime _now = (widget.clock ?? DateTime.now)();

  late bool _showAuthForm = widget.initialShowAuthForm;
  late bool _register = widget.initialRegister;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _agree = false;
  bool _loading = false;
  String? _error;
  String _avatarPresetId = WechefAvatarPreset.hearth.id;
  String _avatarPhotoPath = '';

  @override
  void initState() {
    super.initState();
    final saved = WechefProfile.saved();
    if (saved.nickname != WechefProfile.defaultNickname) {
      _name.text = saved.nickname;
    }
    if (saved.signature != WechefProfile.defaultSignature) {
      _signature.text = saved.signature;
    }
    _avatarPresetId = saved.avatarPresetId;
    _avatarPhotoPath = saved.avatarPhotoPath;
    kitchen.load().then((_) {
      if (!mounted) return;
      final loaded = WechefProfile.saved();
      setState(() {
        if (_name.text.isEmpty &&
            loaded.nickname != WechefProfile.defaultNickname) {
          _name.text = loaded.nickname;
        }
        if (_signature.text.isEmpty &&
            loaded.signature != WechefProfile.defaultSignature) {
          _signature.text = loaded.signature;
        }
        _avatarPresetId = loaded.avatarPresetId;
        _avatarPhotoPath = loaded.avatarPhotoPath;
      });
    });
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    if (!isTestBinding) {
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final next = (widget.clock ?? DateTime.now)();
        if (mounted &&
            (next.minute != _now.minute || next.hour != _now.hour)) {
          setState(() => _now = next);
        }
      });
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _name.dispose();
    _signature.dispose();
    _account.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _setRegister(bool value) => setState(() {
    _register = value;
    _error = null;
  });

  String? _validate() {
    final account = _account.text.trim();
    final validPhone = RegExp(r'^1\d{10}$').hasMatch(account);
    final validEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(account);
    if (_register && _name.text.trim().isEmpty) return '请先填写昵称';
    if (!validPhone && !validEmail) return '请输入正确的 11 位手机号或邮箱地址';
    if (_password.text.length < 6) return '密码至少需要 6 位字符';
    if (_register && _password.text != _confirm.text) return '两次输入的密码不一致';
    if (_register && !_agree) return '请先阅读并同意用户协议与隐私政策';
    return null;
  }

  Future<void> _submit() async {
    if (_loading) return;
    final error = _validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    // 团队账号 API 接入点：这里仅演示提交状态，不发送或保存任何密码；
    // 同步保存用户设置的头像、用户名与个性签名到本机资料库。
    await Future<void>.delayed(const Duration(milliseconds: 520));
    final current = WechefProfile.saved();
    final account = _account.text.trim();
    final maskedAccount = account.length >= 7
        ? '${account.substring(0, 3)}****${account.substring(account.length - 3)}'
        : account;
    final chosenName = _name.text.trim();
    final chosenSig = _signature.text.trim();
    final nextProfile = current.copyWith(
      nickname: chosenName.isNotEmpty ? chosenName : current.nickname,
      signature: chosenSig.isNotEmpty ? chosenSig : current.signature,
      avatarPresetId: _avatarPresetId,
      avatarPhotoPath: _avatarPhotoPath,
      signedIn: true,
      accountLabel: maskedAccount,
    );
    await nextProfile.save();
    if (!mounted) return;
    widget.onEntered();
  }

  Future<void> _pickAuthAvatar() async {
    final picked = await pickProfileImage(context);
    if (picked != null && mounted) {
      setState(() => _avatarPhotoPath = picked);
    }
  }

  WechefProfile get _authPreviewProfile => WechefProfile.saved().copyWith(
    nickname: _name.text.trim().isEmpty
        ? WechefProfile.defaultNickname
        : _name.text.trim(),
    avatarPresetId: _avatarPresetId,
    avatarPhotoPath: _avatarPhotoPath,
  );

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final isNight = p.isDark;
    final now = widget.clock?.call() ?? _now;
    final copy = WechefContextCopy.resolve(now: now, isNightTheme: isNight);
    return WechefAtmosphereBackdrop(
      isNight: isNight,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: AnimatedSwitcher(
                duration: Wc.normal,
                switchInCurve: Wc.curve,
                switchOutCurve: Wc.curve,
                child: _showAuthForm
                    ? KeyedSubtree(
                        key: const ValueKey('auth-form'),
                        child: _buildAuthFormView(p, isNight, copy),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('welcome'),
                        child: _buildWelcomeView(p, isNight, copy),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoodToggle(WcPalette p, bool isNight) => Semantics(
    button: true,
    label: isNight ? '切换为日间丝瓷模式' : '切换为夜间暮色模式',
    child: InkWell(
      onTap: () => wechefMood.toggleDayNight(),
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: p.glass,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: p.glassEdge, width: 0.9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            WechefIcon(
              isNight ? WechefIconKind.night : WechefIconKind.day,
              size: 14,
              color: isNight ? p.accent : p.inkSoft,
            ),
            const SizedBox(width: 5),
            Text(
              isNight ? '夜间' : '日间',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: p.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildWelcomeView(WcPalette p, bool isNight, WechefCopy copy) {
    final screenW = MediaQuery.sizeOf(context).width;
    final compact = screenW < 360;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tightH = constraints.maxHeight < 660;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final dense = tightH || compact || textScale > 1.2;
        final auraSize = tightH
            ? 172.0
            : compact
            ? 196.0
            : 236.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            26,
            tightH ? 10 : 16,
            26,
            tightH ? 14 : 26,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - (tightH ? 24 : 42)).clamp(
                0,
                double.infinity,
              ),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 极简顶部栏：纯宋体 Wechef 标识 + 轻透日夜切换胶囊
                  Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            appDisplayName,
                            maxLines: 1,
                            style: Wc.serifDisplay(p.ink, size: tightH ? 21 : 23)
                                .copyWith(
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 0.9,
                                ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildMoodToggle(p, isNight),
                    ],
                  ),
                  const Spacer(flex: 2),
                  SizedBox(height: tightH ? 12 : 18),

                  // 舒展留白中心区：真实时段眉题 + 宋体主标题
                  Text(
                    WechefAuthPage.periodLabelFor(widget.clock?.call() ?? _now),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Wc.microEyebrow(
                      isNight ? p.accent : p.inkSoft,
                    ).copyWith(letterSpacing: 1.5),
                  ),
                  SizedBox(height: dense ? 10 : 14),
                  Text(
                    'We Are\nChef',
                    textAlign: TextAlign.center,
                    style: Wc.serifDisplay(
                      p.ink,
                      size: tightH
                          ? 28
                          : compact
                          ? 34
                          : 40,
                    ).copyWith(
                      height: 1.18,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.2,
                    ),
                  ),
                  SizedBox(height: dense ? 20 : 32),

                  // 直接悬浮于晨光/暮色大气中的雕塑感瓷盘余温光环（仅显示真实当前具体时间）
                  Center(
                    child: Builder(
                      builder: (_) {
                        final t = widget.clock?.call() ?? _now;
                        final hh = t.hour.toString().padLeft(2, '0');
                        final mm = t.minute.toString().padLeft(2, '0');
                        return WechefHearthAura(
                          timeLabel: '$hh:$mm',
                          size: auraSize,
                        );
                      },
                    ),
                  ),

                  const Spacer(flex: 3),
                  SizedBox(height: tightH ? 14 : 24),

                  // 底部极简行动区：一枚柔润主钮 + 一行无框轻文字入口
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: p.accent.withValues(
                            alpha: isNight ? 0.22 : 0.24,
                          ),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: FilledButton(
                      onPressed: widget.onEntered,
                      style: FilledButton.styleFrom(
                        minimumSize: Size.fromHeight(tightH ? 48 : 54),
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                      ),
                      child: const Text('开始备餐'),
                    ),
                  ),
                  SizedBox(height: tightH ? 6 : 10),
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() => _showAuthForm = true),
                      style: TextButton.styleFrom(
                        foregroundColor: p.inkSoft,
                        minimumSize: Size(140, tightH ? 40 : 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                      ),
                      child: const Text(
                        '账号登录 / 注册',
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAuthFormView(WcPalette p, bool isNight, WechefCopy copy) =>
      SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                WcCard(
                  radius: 20,
                  padding: const EdgeInsets.all(9),
                  elevated: false,
                  borderColor: p.isDark ? p.line : Wc.lineStrong,
                  onTap: () {
                    if (widget.initialShowAuthForm) {
                      Navigator.of(context).maybePop();
                    } else {
                      setState(() => _showAuthForm = false);
                    }
                  },
                  child: Icon(Icons.arrow_back_rounded, size: 19, color: p.ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    appDisplayName,
                    textAlign: TextAlign.center,
                    style: Wc.serifTitle(
                      p.ink,
                      size: 21,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 12),
                WcCard(
                  radius: 20,
                  padding: const EdgeInsets.all(9),
                  elevated: false,
                  borderColor: p.isDark ? p.line : Wc.lineStrong,
                  onTap: () => wechefMood.toggleDayNight(),
                  child: WechefIcon(
                    isNight ? WechefIconKind.night : WechefIconKind.day,
                    size: 18,
                    color: isNight ? p.accent : p.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            WcCard(
              radius: Wc.radiusLg,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WcSegmented(
                    options: const ['登录', '注册'],
                    index: _register ? 1 : 0,
                    onChanged: (i) => _setRegister(i == 1),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _register ? '创建你的账号' : '欢迎回来',
                    style: Wc.serifTitle(
                      p.ink,
                      size: 24,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _register
                        ? '设置头像与昵称，开始规划你的第一桌菜。'
                        : '${copy.eyebrow} · 可顺手设置头像与昵称',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13,
                      color: p.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildAuthAvatarPicker(p),
                  const SizedBox(height: 14),
                  _buildFields(p),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.danger,
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  _buildSubmit(p),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () => showWcToast(
                            context,
                            '演示版未开放找回密码，正式版在此接入账号 API',
                          ),
                    child: Text(
                      '忘记密码？',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.accent,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _loading ? null : widget.onEntered,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                    child: const Text(
                      '先逛逛，稍后再登录',
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '前端交互演示 · 不会上传或保存你的密码\n正式版本可在此接入团队账号 API',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 11.5,
                height: 1.55,
                color: p.faint,
              ),
            ),
            const SizedBox(height: 8),
            const WechefServiceCheck(),
          ],
        ),
      );

  Widget _buildAuthAvatarPicker(WcPalette p) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: p.subtle,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: p.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            WechefAvatar(
              key: const ValueKey('auth-avatar-preview'),
              profile: _authPreviewProfile,
              size: 54,
              showEditBadge: true,
              onTap: _pickAuthAvatar,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '个人头像',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '点击相册选图，或轻选内置质感头像',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 11.5,
                      color: p.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _pickAuthAvatar,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '相册',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final preset in WechefAvatarPreset.values)
              GestureDetector(
                key: ValueKey('auth-avatar-preset-${preset.id}'),
                onTap: () => setState(() {
                  _avatarPresetId = preset.id;
                  _avatarPhotoPath = '';
                }),
                child: Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _avatarPhotoPath.isEmpty &&
                              _avatarPresetId == preset.id
                          ? p.accent
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: preset.colors,
                      ),
                    ),
                    child: Icon(preset.icon, size: 15, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _buildFields(WcPalette p) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: p.subtle,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: p.line),
    ),
    child: Column(
      children: [
        _AuthField(
          key: const ValueKey('auth-nickname-field'),
          controller: _name,
          label: _register ? '用户名' : '用户名（可选）',
          hint: '怎么称呼你',
          icon: Icons.badge_outlined,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        Divider(height: 0.6, thickness: 0.6, indent: 14, color: p.line),
        if (_register) ...[
          _AuthField(
            key: const ValueKey('auth-signature-field'),
            controller: _signature,
            label: '个性签名（可选）',
            hint: '写一句关于厨房与生活的话',
            icon: Icons.edit_note_rounded,
            textInputAction: TextInputAction.next,
          ),
          Divider(height: 0.6, thickness: 0.6, indent: 14, color: p.line),
        ],
        _AuthField(
          controller: _account,
          label: '手机号 / 邮箱',
          hint: '请输入手机号或邮箱',
          icon: Icons.person_outline,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
        ),
        Divider(height: 0.6, thickness: 0.6, indent: 14, color: p.line),
        _AuthField(
          controller: _password,
          label: '密码',
          hint: '至少 6 位字符',
          icon: Icons.lock_outline,
          obscureText: _obscurePassword,
          textInputAction: _register
              ? TextInputAction.next
              : TextInputAction.done,
          onSubmitted: (_) {
            if (!_register) _submit();
          },
          suffix: TextButton(
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            child: Text(
              _obscurePassword ? '显示' : '隐藏',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: p.accent,
              ),
            ),
          ),
        ),
        if (_register) ...[
          Divider(height: 0.6, thickness: 0.6, indent: 14, color: p.line),
          _AuthField(
            controller: _confirm,
            label: '确认密码',
            hint: '请再次输入密码',
            icon: Icons.lock_outline,
            obscureText: _obscureConfirm,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            suffix: TextButton(
              onPressed: () =>
                  setState(() => _obscureConfirm = !_obscureConfirm),
              child: Text(
                _obscureConfirm ? '显示' : '隐藏',
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.accent,
                ),
              ),
            ),
          ),
          Divider(height: 0.6, thickness: 0.6, indent: 14, color: p.line),
          InkWell(
            onTap: () => setState(() => _agree = !_agree),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: Checkbox(
                      value: _agree,
                      onChanged: (v) => setState(() => _agree = v ?? false),
                      activeColor: p.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '我已阅读并同意《用户协议》与《隐私政策》，并了解当前为前端交互演示。',
                      style: TextStyle(
                        fontFamily: Wc.fontSans,
                        fontSize: 11,
                        height: 1.55,
                        color: p.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _buildSubmit(WcPalette p) => FilledButton(
    onPressed: _loading ? null : _submit,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      backgroundColor: p.accent,
      foregroundColor: p.onAccent,
      disabledBackgroundColor: p.accent.withValues(alpha: 0.55),
    ),
    child: _loading
        ? SizedBox(
            width: 19,
            height: 19,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: p.onAccent,
            ),
          )
        : Text(_register ? '注册并进入 Wechef' : '登录并继续'),
  );
}

/// 使用仓库既有 ModelConnection 做真实服务探测。
/// 只检查 `/demo/connection`，不把登录密码发送到该接口。
class WechefServiceCheck extends StatefulWidget {
  const WechefServiceCheck({super.key});

  @override
  State<WechefServiceCheck> createState() => _WechefServiceCheckState();
}

class _WechefServiceCheckState extends State<WechefServiceCheck> {
  bool _loading = false;
  bool? _online;
  String _message = '推荐服务尚未检查';

  Future<void> _check() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _message = '正在连接仓库后端…';
    });
    try {
      final connection = await ModelConnection.current();
      await connection.request(
        '/demo/connection',
        responseTimeout: const Duration(seconds: 15),
      );
      if (!mounted) return;
      setState(() {
        _online = true;
        _message = '推荐服务与模型连接正常';
      });
    } on MealProblem catch (error) {
      if (!mounted) return;
      setState(() {
        _online = false;
        _message = error.message;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _online = false;
        _message = '连接失败，可在「我的 → API 配置」检查服务';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_loading)
              SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: p.accent,
                ),
              )
            else
              Icon(
                Icons.circle,
                size: 6,
                color: _online == null
                    ? p.faint
                    : _online!
                    ? p.success
                    : p.accent,
              ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                _message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11,
                  color: p.inkSoft,
                ),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: _loading ? null : _check,
          child: Text(
            '检查推荐服务',
            style: TextStyle(
              fontFamily: Wc.fontSans,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: p.accent,
            ),
          ),
        ),
      ],
    );
  }
}

class _AuthField extends StatelessWidget {
  const _AuthField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.keyboardType,
    this.obscureText = false,
    this.textInputAction,
    this.onSubmitted,
    this.onChanged,
    this.suffix,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final TextInputType? keyboardType;
  final bool obscureText;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 19, color: p.inkSoft),
          const SizedBox(width: 11),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              obscureText: obscureText,
              textInputAction: textInputAction,
              onSubmitted: onSubmitted,
              onChanged: onChanged,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 14,
                color: p.ink,
              ),
              decoration: InputDecoration(
                filled: false,
                labelText: label,
                labelStyle: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 11.5,
                  color: p.inkSoft,
                ),
                hintText: hint,
                hintStyle: TextStyle(
                  fontFamily: Wc.fontSans,
                  fontSize: 13,
                  color: p.faint,
                ),
                floatingLabelBehavior: FloatingLabelBehavior.always,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }
}
