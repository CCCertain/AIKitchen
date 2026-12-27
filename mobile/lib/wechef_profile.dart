import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'wechef_theme.dart';

/// Wechef 个人主页预设头像（无外部网络依赖，和谐融入丝瓷日间与暮紫夜间）
enum WechefAvatarPreset {
  hearth('hearth', '炉火暖橙', [Color(0xFFF5A978), Color(0xFFD95B30)], Icons.local_fire_department_rounded),
  porcelain('porcelain', '青瓷雅韵', [Color(0xFF9AC5BC), Color(0xFF3E6F68)], Icons.ramen_dining_rounded),
  twilight('twilight', '暮色星厨', [Color(0xFF7B6AA6), Color(0xFF35284D)], Icons.nights_stay_rounded),
  amberTea('amberTea', '琥珀茶盏', [Color(0xFFE3BC7E), Color(0xFF9B6834)], Icons.emoji_food_beverage_rounded),
  blossom('blossom', '桃夭甜点', [Color(0xFFF0B3B8), Color(0xFFB85D6E)], Icons.bakery_dining_rounded),
  herb('herb', '鲜蔬罗勒', [Color(0xFF98BD8E), Color(0xFF456D43)], Icons.eco_rounded);

  const WechefAvatarPreset(this.id, this.label, this.colors, this.icon);

  final String id;
  final String label;
  final List<Color> colors;
  final IconData icon;

  static WechefAvatarPreset byId(String? id) => values.firstWhere(
    (e) => e.id == id,
    orElse: () => WechefAvatarPreset.hearth,
  );
}

/// Wechef 个人主页氛围封面预设（底部自动羽化融入全局流动渐变）
enum WechefCoverPreset {
  apricotSilk(
    'apricotSilk',
    '晨光暖杏',
    [Color(0xFFF6C29F), Color(0xFFE89B7B), Color(0xFFF9DFCE)],
    null,
  ),
  supperTable(
    'supperTable',
    '烟火餐桌',
    [Color(0xFF3A2822), Color(0xFF1F1614)],
    'assets/supper-table.jpg',
  ),
  velvetNight(
    'velvetNight',
    '星夜炊烟',
    [Color(0xFF2B2246), Color(0xFF4B3057), Color(0xFF8C5348)],
    null,
  ),
  celadonMist(
    'celadonMist',
    '青瓷雾蓝',
    [Color(0xFF7BA4A8), Color(0xFF9DBBB6), Color(0xFFDDE8E4)],
    null,
  ),
  sunsetGlow(
    'sunsetGlow',
    '暮色霞光',
    [Color(0xFFD6785E), Color(0xFFE8A47C), Color(0xFF5D466E)],
    null,
  ),
  warmEgg(
    'warmEgg',
    '家常滋味',
    [Color(0xFF4A3122), Color(0xFF271B15)],
    'assets/recipe-egg.jpg',
  );

  const WechefCoverPreset(this.id, this.label, this.colors, this.assetPath);

  final String id;
  final String label;
  final List<Color> colors;
  final String? assetPath;

  static WechefCoverPreset byId(String? id) => values.firstWhere(
    (e) => e.id == id,
    orElse: () => WechefCoverPreset.apricotSilk,
  );
}

const List<String> wechefSuggestedProfileTags = [
  '家常暖胃',
  '快手料理',
  '爱吃辣',
  '清淡控',
  '周末烘焙',
  '减脂轻食',
  '汤羹爱好者',
  '一人食',
];

/// 用于即时通知界面刷新个人资料（避免慢盘写入导致保存延迟）
final wechefProfileRevision = ValueNotifier<int>(0);

class WechefProfile {
  static WechefProfile? _cached;
  static bool _pendingWrite = false;

  const WechefProfile({
    required this.nickname,
    required this.handle,
    required this.signature,
    this.signatureCustomized = true,
    required this.avatarPresetId,
    required this.avatarPhotoPath,
    required this.coverPresetId,
    required this.coverPhotoPath,
    required this.tags,
    required this.signedIn,
    required this.accountLabel,
    this.accountId = '',
  });

  static const defaultNickname = '微厨主理人';

  /// 历史版本曾自动填充的默认文案，仅用于旧数据一次性迁移识别，禁止再写入存储。
  static const legacyDefaultSignature = '三餐四季，把寻常烟火做成期待。';

  /// 未设置签名时的纯界面展示占位文案，严禁持久化到用户数据。
  static const signaturePlaceholder = '添加个性签名';

  /// 个性签名最大长度（按用户可感知字符 / grapheme cluster 计数）。
  static const int maxSignatureChars = 60;

  final String nickname;
  final String handle;
  final String signature;
  final bool signatureCustomized;
  final String avatarPresetId;
  final String avatarPhotoPath;
  final String coverPresetId;
  final String coverPhotoPath;
  final List<String> tags;
  final bool signedIn;
  final String accountLabel;
  final String accountId;

  bool get hasSignature => signature.trim().isNotEmpty;

  /// 当前账号用于隔离本地个人资料（含独立个性签名）的稳定键。
  String get accountKey {
    if (!signedIn) return 'guest';
    final raw = (accountId.isNotEmpty ? accountId : accountLabel)
        .trim()
        .toLowerCase();
    return raw.isEmpty ? 'guest' : 'acct:$raw';
  }

  WechefAvatarPreset get avatarPreset => WechefAvatarPreset.byId(avatarPresetId);
  WechefCoverPreset get coverPreset => WechefCoverPreset.byId(coverPresetId);

  bool get hasLocalAvatar =>
      avatarPhotoPath.isNotEmpty && File(avatarPhotoPath).existsSync();

  bool get hasLocalCover =>
      coverPhotoPath.isNotEmpty && File(coverPhotoPath).existsSync();

  bool get hasPhotoCover => hasLocalCover || coverPreset.assetPath != null;

  /// 深色或照片封面在头像/昵称带使用高对比浅色文字，浅色渐变封面在日间使用墨色文字
  bool get usesDarkCoverTextBackdrop =>
      hasPhotoCover ||
      coverPreset == WechefCoverPreset.velvetNight ||
      coverPreset == WechefCoverPreset.sunsetGlow;

  static void resetCache() {
    _cached = null;
    _pendingWrite = false;
  }

  /// 清理并规范化个性签名：保留合理换行、去除首尾多余空白、限制在 60 个用户可感知字符内。
  static String normalizeSignature(String raw) {
    final normalized = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (normalized.isEmpty) return '';
    if (normalized == signaturePlaceholder) return '';
    final chars = normalized.characters;
    if (chars.length <= maxSignatureChars) return normalized;
    return chars.take(maxSignatureChars).toString().trim();
  }

  static WechefProfile fromJson(Map<String, dynamic> map) {
    final rawTags = (map['tags'] as List?)
        ?.whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final nick = (map['nickname'] as String?)?.trim();
    final handle = (map['handle'] as String?)?.trim();
    final rawSig = (map['signature'] as String?) ?? '';
    final trimmedSig = rawSig.trim();
    final customFlag = map['signature_custom'] == true;
    // 兼容旧数据：明确是系统旧自动默认文案且未标记用户自定义时，迁移为未设置状态；
    // 任何用户自己填写的内容完整保留。
    final migratedSig = (!customFlag && trimmedSig == legacyDefaultSignature) ||
            trimmedSig == signaturePlaceholder
        ? ''
        : normalizeSignature(rawSig);
    return WechefProfile(
      nickname: (nick == null || nick.isEmpty) ? defaultNickname : nick,
      handle: (handle == null || handle.isEmpty) ? 'WC2026' : handle,
      signature: migratedSig,
      signatureCustomized: true,
      avatarPresetId:
          (map['avatar_preset'] as String?) ?? WechefAvatarPreset.hearth.id,
      avatarPhotoPath: (map['avatar_photo'] as String?) ?? '',
      coverPresetId:
          (map['cover_preset'] as String?) ?? WechefCoverPreset.apricotSilk.id,
      coverPhotoPath: (map['cover_photo'] as String?) ?? '',
      tags: rawTags ?? const ['家常暖胃', '快手料理'],
      signedIn: map['signed_in'] == true,
      accountLabel: (map['account_label'] as String?) ?? '',
      accountId: (map['account_id'] as String?) ?? '',
    );
  }

  static WechefProfile saved() {
    if (_pendingWrite && _cached != null) return _cached!;
    final map = kitchen.object('user_profile');
    if (map.isEmpty) {
      return const WechefProfile(
        nickname: defaultNickname,
        handle: 'WC2026',
        signature: '',
        signatureCustomized: true,
        avatarPresetId: 'hearth',
        avatarPhotoPath: '',
        coverPresetId: 'apricotSilk',
        coverPhotoPath: '',
        tags: ['家常暖胃', '快手料理'],
        signedIn: false,
        accountLabel: '',
        accountId: '',
      );
    }
    return fromJson(map);
  }

  /// 读取指定账号独立保存的个人资料（若无记录则返回干净默认资料，签名默认为空）。
  static WechefProfile savedForAccount(
    String accountId, {
    required String accountLabel,
    bool signedIn = true,
  }) {
    final key = !signedIn
        ? 'guest'
        : 'acct:${accountId.trim().toLowerCase()}';
    final byAccount = kitchen.object('user_profiles_by_account');
    final stored = byAccount[key];
    if (stored is Map) {
      return fromJson(Map<String, dynamic>.from(stored)).copyWith(
        signedIn: signedIn,
        accountId: signedIn ? accountId.trim() : '',
        accountLabel: signedIn ? accountLabel : '',
      );
    }
    return WechefProfile(
      nickname: defaultNickname,
      handle: 'WC2026',
      signature: '',
      signatureCustomized: true,
      avatarPresetId: WechefAvatarPreset.hearth.id,
      avatarPhotoPath: '',
      coverPresetId: WechefCoverPreset.apricotSilk.id,
      coverPhotoPath: '',
      tags: const ['家常暖胃', '快手料理'],
      signedIn: signedIn,
      accountLabel: signedIn ? accountLabel : '',
      accountId: signedIn ? accountId.trim() : '',
    );
  }

  Map<String, dynamic> toJson() => {
    'nickname': nickname,
    'handle': handle,
    'signature': normalizeSignature(signature),
    'signature_custom': true,
    'avatar_preset': avatarPresetId,
    'avatar_photo': avatarPhotoPath,
    'cover_preset': coverPresetId,
    'cover_photo': coverPhotoPath,
    'tags': tags,
    'signed_in': signedIn,
    'account_label': accountLabel,
    'account_id': accountId,
  };

  WechefProfile copyWith({
    String? nickname,
    String? handle,
    String? signature,
    bool? signatureCustomized,
    String? avatarPresetId,
    String? avatarPhotoPath,
    String? coverPresetId,
    String? coverPhotoPath,
    List<String>? tags,
    bool? signedIn,
    String? accountLabel,
    String? accountId,
  }) => WechefProfile(
    nickname: nickname ?? this.nickname,
    handle: handle ?? this.handle,
    signature: signature != null ? normalizeSignature(signature) : this.signature,
    signatureCustomized: signatureCustomized ?? this.signatureCustomized,
    avatarPresetId: avatarPresetId ?? this.avatarPresetId,
    avatarPhotoPath: avatarPhotoPath ?? this.avatarPhotoPath,
    coverPresetId: coverPresetId ?? this.coverPresetId,
    coverPhotoPath: coverPhotoPath ?? this.coverPhotoPath,
    tags: tags ?? this.tags,
    signedIn: signedIn ?? this.signedIn,
    accountLabel: accountLabel ?? this.accountLabel,
    accountId: accountId ?? this.accountId,
  );

  Future<void> save() async {
    final normalized = copyWith(
      signature: normalizeSignature(signature),
      signatureCustomized: true,
    );
    _cached = normalized;
    _pendingWrite = true;
    wechefProfileRevision.value++;
    try {
      final json = normalized.toJson();
      final byAccount = kitchen.object('user_profiles_by_account');
      byAccount[normalized.accountKey] = json;
      await kitchen.put('user_profiles_by_account', byAccount);
      await kitchen.put('user_profile', json);
    } finally {
      _pendingWrite = false;
      wechefProfileRevision.value++;
    }
  }

  /// 退出登录并切回访客资料，保留原账号已存的独立签名和资料。
  static Future<WechefProfile> signOut() async {
    final current = saved();
    final byAccount = kitchen.object('user_profiles_by_account');
    byAccount[current.accountKey] = current.toJson();
    await kitchen.put('user_profiles_by_account', byAccount);
    final guest = savedForAccount('', accountLabel: '', signedIn: false);
    await guest.save();
    return guest;
  }
}

/// 按用户可感知字符（grapheme cluster，兼容中文、英文、Emoji）限制输入长度。
class _GraphemeLengthFormatter extends TextInputFormatter {
  const _GraphemeLengthFormatter(this.maxChars);

  final int maxChars;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final chars = newValue.text.characters;
    if (chars.length <= maxChars) return newValue;
    final truncated = chars.take(maxChars).toString();
    return TextEditingValue(
      text: truncated,
      selection: TextSelection.collapsed(offset: truncated.length),
    );
  }
}

/// 调用 Android 原生相册 / 相机挑选本地图片，测试环境优雅返回 null。
Future<String?> pickProfileImage(BuildContext context, {bool camera = false}) async {
  try {
    final path = await kitchenDevice.invokeMethod<String>('photo', {
      'camera': camera,
    });
    if (path != null && path.trim().isNotEmpty) return path.trim();
  } on MissingPluginException {
    if (context.mounted) {
      showWcToast(context, '当前环境不支持相册选图，已提供多套内置质感预设');
    }
  } on PlatformException catch (e) {
    if (context.mounted) {
      showWcToast(context, e.message ?? '无法打开相册，请检查权限后重试');
    }
  }
  return null;
}

/// 统一圆形质感头像组件（支持本地相册图 + 原创渐变压纹预设 + 轻透光环）
class WechefAvatar extends StatelessWidget {
  const WechefAvatar({
    super.key,
    required this.profile,
    this.size = 72,
    this.showEditBadge = false,
    this.onTap,
  });

  final WechefProfile profile;
  final double size;
  final bool showEditBadge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final preset = profile.avatarPreset;
    final hasPhoto = profile.hasLocalAvatar;

    Widget core = Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: p.isDark ? 0.52 : 0.92),
            p.accent.withValues(alpha: 0.45),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.34 : 0.14),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipOval(
        child: hasPhoto
            ? Image.file(
                File(profile.avatarPhotoPath),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _PresetAvatarBody(
                  preset: preset,
                  nickname: profile.nickname,
                  size: size,
                ),
              )
            : _PresetAvatarBody(
                preset: preset,
                nickname: profile.nickname,
                size: size,
              ),
      ),
    );

    if (showEditBadge) {
      core = Stack(
        clipBehavior: Clip.none,
        children: [
          core,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.30,
              height: size * 0.30,
              decoration: BoxDecoration(
                color: p.accent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: p.isDark ? const Color(0xFF1A141E) : Colors.white,
                  width: 2,
                ),
              ),
              child: Icon(
                Icons.camera_alt_rounded,
                size: size * 0.15,
                color: p.onAccent,
              ),
            ),
          ),
        ],
      );
    }

    if (onTap == null) return core;
    return Semantics(
      button: true,
      label: '更换头像',
      child: GestureDetector(onTap: onTap, child: core),
    );
  }
}

class _PresetAvatarBody extends StatelessWidget {
  const _PresetAvatarBody({
    required this.preset,
    required this.nickname,
    required this.size,
  });

  final WechefAvatarPreset preset;
  final String nickname;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = nickname.trim();
    final initial = trimmed.isNotEmpty && trimmed != WechefProfile.defaultNickname
        ? trimmed.characters.first.toUpperCase()
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: preset.colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -size * 0.22,
            left: -size * 0.14,
            child: Container(
              width: size * 0.72,
              height: size * 0.72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withValues(alpha: 0.34),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: initial != null
                ? Text(
                    initial,
                    style: Wc.serifDisplay(
                      Colors.white,
                      size: size * 0.42,
                    ).copyWith(fontWeight: FontWeight.w600),
                  )
                : Icon(
                    preset.icon,
                    size: size * 0.44,
                    color: Colors.white.withValues(alpha: 0.94),
                  ),
          ),
        ],
      ),
    );
  }
}

/// 个人主页顶部全幅氛围背景（底部丝滑羽化融入全局流动背景，绝无生硬边界）
class WechefCoverCanvas extends StatelessWidget {
  const WechefCoverCanvas({
    super.key,
    required this.profile,
    required this.isNight,
    this.height = 256,
  });

  final WechefProfile profile;
  final bool isNight;
  final double height;

  @override
  Widget build(BuildContext context) {
    final preset = profile.coverPreset;
    final fadeBase = isNight
        ? const Color(0xFF0A1124)
        : const Color(0xFFFCEEE4);
    final photoOrDark = profile.usesDarkCoverTextBackdrop;

    Widget visual;
    if (profile.hasLocalCover) {
      visual = Image.file(
        File(profile.coverPhotoPath),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _CoverPresetSurface(preset: preset),
      );
    } else {
      visual = _CoverPresetSurface(preset: preset);
    }

    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          visual,
          // 柔和顶部护眼压暗 + 中段文字护眼幕布 + 底部渐变羽化融入全局背景
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: photoOrDark
                    ? [
                        Colors.black.withValues(alpha: 0.36),
                        Colors.black.withValues(alpha: isNight ? 0.54 : 0.48),
                        fadeBase.withValues(alpha: isNight ? 0.78 : 0.78),
                        fadeBase.withValues(alpha: isNight ? 0.98 : 0.96),
                      ]
                    : [
                        Colors.black.withValues(alpha: isNight ? 0.34 : 0.10),
                        Colors.transparent,
                        fadeBase.withValues(alpha: isNight ? 0.70 : 0.64),
                        fadeBase.withValues(alpha: isNight ? 0.96 : 0.94),
                      ],
                stops: photoOrDark
                    ? const [0.0, 0.44, 0.80, 1.0]
                    : const [0.0, 0.36, 0.76, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverPresetSurface extends StatelessWidget {
  const _CoverPresetSurface({required this.preset});

  final WechefCoverPreset preset;

  @override
  Widget build(BuildContext context) {
    if (preset.assetPath != null) {
      return Image.asset(
        preset.assetPath!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _gradientFill(),
      );
    }
    return _gradientFill();
  }

  Widget _gradientFill() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: preset.colors,
      ),
    ),
    child: Stack(
      children: [
        Positioned(
          top: -36,
          right: -28,
          child: Container(
            width: 190,
            height: 190,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.28),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 24,
          left: -24,
          child: Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.18),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// 独立个性签名编辑弹窗（参考主流轻社交体验，延续 Wechef 液态玻璃质感）
Future<WechefProfile?> showSignatureEditorSheet(
  BuildContext context, {
  WechefProfile? initial,
}) {
  final start = initial ?? WechefProfile.saved();
  return showModalBottomSheet<WechefProfile>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SignatureEditorSheet(initial: start),
  );
}

class _SignatureEditorSheet extends StatefulWidget {
  const _SignatureEditorSheet({required this.initial});

  final WechefProfile initial;

  @override
  State<_SignatureEditorSheet> createState() => _SignatureEditorSheetState();
}

class _SignatureEditorSheetState extends State<_SignatureEditorSheet> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial.signature,
  );
  bool _saving = false;

  int get _charCount => _ctrl.text.characters.length;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final next = widget.initial.copyWith(
      signature: WechefProfile.normalizeSignature(_ctrl.text),
      signatureCustomized: true,
    );
    try {
      await next.save().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 24, 10, 0),
      decoration: BoxDecoration(
        color: p.isDark ? const Color(0xFF0F1830) : const Color(0xFFFDF8F4),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: p.glassEdge, width: 0.9),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          18 + bottomInset + bottomSafe,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text('编辑个性签名', style: Wc.serifTitle(p.ink, size: 20)),
                const Spacer(),
                TextButton(
                  key: const ValueKey('signature-editor-cancel'),
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: Text('取消', style: TextStyle(color: p.inkSoft)),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  key: const ValueKey('signature-editor-save'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(74, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: _saving ? null : _save,
                  child: const Text('保存'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('signature-editor-field'),
              controller: _ctrl,
              autofocus: true,
              minLines: 3,
              maxLines: 4,
              inputFormatters: const [
                _GraphemeLengthFormatter(WechefProfile.maxSignatureChars),
              ],
              onChanged: (_) => setState(() {}),
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 15,
                height: 1.5,
                color: p.ink,
              ),
              decoration: InputDecoration(
                hintText: '写一句属于你的厨房签名（支持换行与 Emoji）',
                hintStyle: TextStyle(color: p.faint, fontSize: 14),
                filled: true,
                fillColor: p.subtle,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: p.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: p.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: p.accent, width: 1.3),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '$_charCount / ${WechefProfile.maxSignatureChars}',
                  key: const ValueKey('signature-editor-counter'),
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _charCount >= WechefProfile.maxSignatureChars
                        ? p.warm
                        : p.faint,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  key: const ValueKey('signature-editor-clear'),
                  onPressed: _ctrl.text.isEmpty
                      ? null
                      : () {
                          _ctrl.clear();
                          setState(() {});
                        },
                  icon: const Icon(Icons.backspace_outlined, size: 15),
                  label: const Text('清空'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 液态玻璃个人资料编辑器（头像、用户名、个性签名、主页背景、厨房标签一站式设置）
Future<WechefProfile?> showProfileEditorSheet(
  BuildContext context, {
  WechefProfile? initial,
}) {
  final start = initial ?? WechefProfile.saved();
  return showModalBottomSheet<WechefProfile>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProfileEditorSheet(initial: start),
  );
}

class _ProfileEditorSheet extends StatefulWidget {
  const _ProfileEditorSheet({required this.initial});

  final WechefProfile initial;

  @override
  State<_ProfileEditorSheet> createState() => _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends State<_ProfileEditorSheet> {
  late final TextEditingController _nickCtrl = TextEditingController(
    text: widget.initial.nickname,
  );
  late final TextEditingController _sigCtrl = TextEditingController(
    text: widget.initial.signature,
  );
  late String _avatarPresetId = widget.initial.avatarPresetId;
  late String _avatarPhotoPath = widget.initial.avatarPhotoPath;
  late String _coverPresetId = widget.initial.coverPresetId;
  late String _coverPhotoPath = widget.initial.coverPhotoPath;
  late final List<String> _tags = List.of(widget.initial.tags);

  WechefProfile get _draft => widget.initial.copyWith(
    nickname: _nickCtrl.text.trim().isEmpty
        ? WechefProfile.defaultNickname
        : _nickCtrl.text.trim(),
    signature: WechefProfile.normalizeSignature(_sigCtrl.text),
    signatureCustomized: true,
    avatarPresetId: _avatarPresetId,
    avatarPhotoPath: _avatarPhotoPath,
    coverPresetId: _coverPresetId,
    coverPhotoPath: _coverPhotoPath,
    tags: List.of(_tags),
  );

  @override
  void dispose() {
    _nickCtrl.dispose();
    _sigCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatarPhoto() async {
    final picked = await pickProfileImage(context);
    if (picked != null && mounted) {
      setState(() => _avatarPhotoPath = picked);
    }
  }

  Future<void> _pickCoverPhoto() async {
    final picked = await pickProfileImage(context);
    if (picked != null && mounted) {
      setState(() => _coverPhotoPath = picked);
    }
  }

  Future<void> _save() async {
    final next = _draft;
    try {
      await next.save().timeout(const Duration(milliseconds: 400));
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final maxSheetH = MediaQuery.sizeOf(context).height * 0.88;
    return Container(
      constraints: BoxConstraints(maxHeight: maxSheetH),
      margin: const EdgeInsets.fromLTRB(10, 20, 10, 0),
      decoration: BoxDecoration(
        color: p.isDark ? const Color(0xFF0F1830) : const Color(0xFFFDF8F4),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: p.glassEdge, width: 0.9),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      '编辑个人主页',
                      style: Wc.serifTitle(p.ink, size: 20),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text('取消', style: TextStyle(color: p.inkSoft)),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      key: const ValueKey('profile-editor-save'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(74, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      onPressed: _save,
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 0.6, thickness: 0.6, color: p.line),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                20 + bottomInset + bottomSafe,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [

            // 实时预览条：封面 + 头像
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 132,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    WechefCoverCanvas(
                      profile: _draft,
                      isNight: p.isDark,
                      height: 132,
                    ),
                    Positioned(
                      left: 14,
                      bottom: 14,
                      child: Row(
                        children: [
                          WechefAvatar(
                            profile: _draft,
                            size: 62,
                            showEditBadge: true,
                            onTap: _pickAvatarPhoto,
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _draft.nickname,
                                style: Wc.serifTitle(p.ink, size: 18),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _draft.hasSignature
                                    ? _draft.signature
                                    : WechefProfile.signaturePlaceholder,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: Wc.fontSans,
                                  fontSize: 11.5,
                                  color: _draft.hasSignature
                                      ? p.inkSoft
                                      : p.faint,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 头像设置
            Row(
              children: [
                Text(
                  '头像',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _pickAvatarPhoto,
                  icon: const Icon(Icons.photo_library_outlined, size: 15),
                  label: const Text('从相册选图', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            SizedBox(
              height: 54,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: WechefAvatarPreset.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final preset = WechefAvatarPreset.values[i];
                  final selected =
                      _avatarPhotoPath.isEmpty && _avatarPresetId == preset.id;
                  return GestureDetector(
                    key: ValueKey('avatar-preset-${preset.id}'),
                    onTap: () => setState(() {
                      _avatarPresetId = preset.id;
                      _avatarPhotoPath = '';
                    }),
                    child: Container(
                      width: 48,
                      height: 48,
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? p.accent : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: ClipOval(
                        child: _PresetAvatarBody(
                          preset: preset,
                          nickname: WechefProfile.defaultNickname,
                          size: 44,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            // 主页背景设置
            Row(
              children: [
                Text(
                  '主页背景',
                  style: TextStyle(
                    fontFamily: Wc.fontSans,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _pickCoverPhoto,
                  icon: const Icon(Icons.wallpaper_outlined, size: 15),
                  label: const Text('相册自定义', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            SizedBox(
              height: 62,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: WechefCoverPreset.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final cover = WechefCoverPreset.values[i];
                  final selected =
                      _coverPhotoPath.isEmpty && _coverPresetId == cover.id;
                  return GestureDetector(
                    key: ValueKey('cover-preset-${cover.id}'),
                    onTap: () => setState(() {
                      _coverPresetId = cover.id;
                      _coverPhotoPath = '';
                    }),
                    child: Container(
                      width: 84,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? p.accent : p.line,
                          width: selected ? 2 : 0.8,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _CoverPresetSurface(preset: cover),
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                color: Colors.black.withValues(alpha: 0.36),
                                child: Text(
                                  cover.label,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontFamily: Wc.fontSans,
                                    fontSize: 10.5,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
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
              ),
            ),
            const SizedBox(height: 16),

            // 用户名与个性签名
            TextField(
              key: const ValueKey('profile-editor-nickname'),
              controller: _nickCtrl,
              maxLength: 18,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '用户名',
                hintText: '输入你的昵称',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('profile-editor-signature'),
              controller: _sigCtrl,
              minLines: 2,
              maxLines: 3,
              inputFormatters: const [
                _GraphemeLengthFormatter(WechefProfile.maxSignatureChars),
              ],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '个性签名',
                hintText: WechefProfile.signaturePlaceholder,
                helperText:
                    '${_sigCtrl.text.characters.length} / ${WechefProfile.maxSignatureChars}',
                suffixIcon: _sigCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: '清空签名',
                        onPressed: () {
                          _sigCtrl.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 14),

            Text(
              '厨房标签（最多选 3 个）',
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.inkSoft,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in wechefSuggestedProfileTags)
                  GestureDetector(
                    onTap: () => setState(() {
                      if (_tags.contains(tag)) {
                        _tags.remove(tag);
                      } else if (_tags.length < 3) {
                        _tags.add(tag);
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _tags.contains(tag)
                            ? p.accent.withValues(alpha: p.isDark ? 0.24 : 0.14)
                            : p.glass,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _tags.contains(tag) ? p.accent : p.line,
                          width: _tags.contains(tag) ? 1.1 : 0.8,
                        ),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontFamily: Wc.fontSans,
                          fontSize: 12,
                          fontWeight: _tags.contains(tag)
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _tags.contains(tag) ? p.accent : p.inkSoft,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            ],
          ),
        ),
      ),
        ],
      ),
    );
  }
}
