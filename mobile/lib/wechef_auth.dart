import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart' show MealProblem;
import 'model_connection.dart';
import 'wechef_brand.dart';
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
  const WechefAuthPage({super.key, required this.onEntered});

  final VoidCallback onEntered;

  @override
  State<WechefAuthPage> createState() => _WechefAuthPageState();
}

class _WechefAuthPageState extends State<WechefAuthPage> {
  final _name = TextEditingController();
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _register = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _agree = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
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

    // 团队账号 API 接入点：这里仅演示提交状态，不发送或保存任何凭据。
    await Future<void>.delayed(const Duration(milliseconds: 720));
    if (!mounted) return;
    widget.onEntered();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Wc.grouped,
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              children: [
                _buildHero(),
                Transform.translate(
                  offset: const Offset(0, -22),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        WcReveal(
                          child: WcSegmented(
                            options: const ['登录', '注册'],
                            index: _register ? 1 : 0,
                            onChanged: (i) => _setRegister(i == 1),
                          ),
                        ),
                        const SizedBox(height: 22),
                        WcReveal(
                          index: 1,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _register ? '创建你的账号' : '欢迎回来',
                                style: const TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -.7,
                                  color: Wc.ink,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                _register ? '注册后，开始规划你的第一桌菜。' : '登录后，继续你的今晚菜单。',
                                style: Wc.caption,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        WcReveal(index: 2, child: _buildFields()),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                            child: Text(
                              _error!,
                              style: const TextStyle(fontSize: 12, color: Color(0xFFA34D42)),
                            ),
                          ),
                        const SizedBox(height: 18),
                        WcReveal(index: 3, child: _buildSubmit()),
                        const SizedBox(height: 14),
                        WcReveal(
                          index: 4,
                          child: Column(
                            children: [
                              TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => showWcToast(
                                          context,
                                          '演示版未开放找回密码，正式版在此接入账号 API',
                                        ),
                                child: const Text('忘记密码？', style: TextStyle(fontSize: 12, color: Wc.accent)),
                              ),
                              const SizedBox(height: 6),
                              OutlinedButton(
                                onPressed: _loading ? null : widget.onEntered,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(46),
                                  side: BorderSide.none,
                                  backgroundColor: Wc.fill,
                                ),
                                child: const Text('先逛逛，稍后再登录', style: TextStyle(fontSize: 13)),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                '前端交互演示 · 不会上传或保存你的密码\n正式版本可在此接入团队账号 API',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 10.5, height: 1.6, color: Wc.faint),
                              ),
                              const SizedBox(height: 8),
                              const WechefServiceCheck(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildHero() => SizedBox(
        height: 248,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(wechefHomeCoverAsset, fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x3314110E), Color(0xC714110E)],
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 38),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(wechefLogoAsset, width: 40, height: 40),
                        ),
                        const SizedBox(width: 10),
                        const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(
                          'wechef',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                            color: Colors.white,
                            height: 1,
                          ),
                        ))),
                        const Padding(
                          padding: EdgeInsets.only(top: 13, left: 4),
                          child: Icon(Icons.circle, size: 6, color: Color(0xFFD6A37F)),
                        ),
                      ],
                    ),
                    const Spacer(),
                    const Text(
                      '把每一餐，\n都安排得恰到好处。',
                      style: TextStyle(
                        fontSize: 27,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.5,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  Widget _buildFields() => WcGroup(
        children: [
          if (_register)
            _AuthField(
              controller: _name,
              label: '昵称',
              hint: '怎么称呼你',
              icon: Icons.badge_outlined,
              textInputAction: TextInputAction.next,
            ),
          _AuthField(
            controller: _account,
            label: '手机号 / 邮箱',
            hint: '请输入手机号或邮箱',
            icon: Icons.person_outline,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
          ),
          _AuthField(
            controller: _password,
            label: '密码',
            hint: '至少 6 位字符',
            icon: Icons.lock_outline,
            obscureText: _obscurePassword,
            textInputAction: _register ? TextInputAction.next : TextInputAction.done,
            onSubmitted: (_) {
              if (!_register) _submit();
            },
            suffix: TextButton(
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              child: Text(_obscurePassword ? '显示' : '隐藏', style: const TextStyle(fontSize: 11)),
            ),
          ),
          if (_register)
            _AuthField(
              controller: _confirm,
              label: '确认密码',
              hint: '请再次输入密码',
              icon: Icons.lock_outline,
              obscureText: _obscureConfirm,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              suffix: TextButton(
                onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                child: Text(_obscureConfirm ? '显示' : '隐藏', style: const TextStyle(fontSize: 11)),
              ),
            ),
          if (_register)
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
                        activeColor: Wc.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '我已阅读并同意《用户协议》与《隐私政策》，并了解当前为前端交互演示。',
                        style: TextStyle(fontSize: 10.5, height: 1.55, color: Wc.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );

  Widget _buildSubmit() => FilledButton(
        onPressed: _loading ? null : _submit,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          backgroundColor: Wc.ink,
          disabledBackgroundColor: Wc.ink.withValues(alpha: .72),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: _loading
            ? const SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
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
  Widget build(BuildContext context) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_loading)
                const SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                )
              else
                Icon(
                  Icons.circle,
                  size: 6,
                  color: _online == null
                      ? Wc.faint
                      : _online!
                          ? Wc.green
                          : Wc.accent,
                ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10, color: Wc.muted),
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: _loading ? null : _check,
            child: const Text('检查推荐服务', style: TextStyle(fontSize: 11, color: Wc.accent)),
          ),
        ],
      );
}

class _AuthField extends StatelessWidget {
  const _AuthField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.keyboardType,
    this.obscureText = false,
    this.textInputAction,
    this.onSubmitted,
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
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: Wc.muted),
            const SizedBox(width: 11),
            Expanded(
              child: TextField(
                controller: controller,
                keyboardType: keyboardType,
                obscureText: obscureText,
                textInputAction: textInputAction,
                onSubmitted: onSubmitted,
                style: const TextStyle(fontSize: 14, color: Wc.ink),
                decoration: InputDecoration(
                  labelText: label,
                  labelStyle: const TextStyle(fontSize: 11, color: Wc.muted),
                  hintText: hint,
                  hintStyle: const TextStyle(fontSize: 13, color: Wc.faint),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (suffix != null) suffix!,
          ],
        ),
      );
}
