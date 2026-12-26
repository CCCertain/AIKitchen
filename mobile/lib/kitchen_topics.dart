import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';
import 'kitchen_store.dart';
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

const topicExamples = [
  (
    title: '一口锅怎么安排一桌菜？',
    content: '先安排无需占锅的备菜。易回软的炒菜留到上桌前，电饭锅工作时可并行切配。',
    photo: 'assets/supper-table.jpg',
  ),
  (
    title: '记录一道做得最顺手的家常菜',
    content: '可以记下做过几次、哪一步最容易出错，以及调整之后的效果。',
    photo: 'assets/recipe-egg.jpg',
  ),
];

Future<void> _deletePhoto(String? path) async {
  if (path != null) {
    await kitchenDevice.invokeMethod<bool>('deletePhoto', {'path': path});
  }
}

class KitchenTopicsPage extends StatelessWidget {
  const KitchenTopicsPage({super.key});

  Future<void> _share(BuildContext context, Map<String, dynamic> post) async {
    try {
      await kitchenDevice.invokeMethod<void>('sharePost', {
        'text': '${post['title']}\n\n${post['content']}',
        'path': post['path'],
      });
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法打开手机的分享菜单。')));
      }
    }
  }

  Future<void> _remove(BuildContext context, Map<String, dynamic> post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('删除这条做饭动态？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await kitchen.remove('kitchen_posts', post['id'] as String);
      try {
        await _deletePhoto(post['path'] as String?);
      } catch (_) {
        // The post has already been removed; photo cleanup is best effort.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return AnimatedBuilder(
      animation: kitchen,
      builder: (context, _) {
        final posts = kitchen.rows('kitchen_posts');
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            WcHeroSurface(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '记下火候与灵感',
                    style: Wc.serifTitle(
                      p.heroInk,
                      size: 22,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const _ComposePost()),
                    ),
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: const Text('记录我的一餐'),
                  ),
                ],
              ),
            ),
            if (posts.isNotEmpty) ...[
              const SizedBox(height: 22),
              WcSectionTitle('我的动态', subtitle: '共 ${posts.length} 篇'),
              for (final post in posts) ...[
                _TopicCard(
                  title: post['title'] as String,
                  content: post['content'] as String,
                  source: '我的动态 · ${dayLabel(post['date'] as String)}',
                  photo: post['path'] is String
                      ? Image.file(
                          File(post['path'] as String),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Center(
                            child: Text(
                              '照片暂不可读',
                              style: TextStyle(color: p.inkSoft),
                            ),
                          ),
                        )
                      : null,
                  actions: [
                    IconButton(
                      tooltip: '分享动态',
                      onPressed: () => _share(context, post),
                      icon: Icon(Icons.share_outlined, color: p.inkSoft),
                    ),
                    IconButton(
                      tooltip: '删除动态',
                      onPressed: () => _remove(context, post),
                      icon: Icon(Icons.delete_outline, color: p.inkSoft),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
            ],
            const SizedBox(height: 24),
            const WcSectionTitle('热门话题'),
            for (final topic in topicExamples) ...[
              _TopicCard(
                title: topic.title,
                content: topic.content,
                source: '话题示例',
                photo: Image.asset(topic.photo, fit: BoxFit.cover),
              ),
              const SizedBox(height: 14),
            ],
          ],
        );
      },
    );
  }
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({
    required this.title,
    required this.content,
    required this.source,
    this.photo,
    this.actions = const [],
  });
  final String title;
  final String content;
  final String source;
  final Widget? photo;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WcCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Wc.radius - 0.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (photo != null)
              SizedBox(
                height: 184,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    photo!,
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Color(0x18141210),
                            Color(0x99141210),
                          ],
                          stops: [0.45, 0.72, 1.0],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Wc.obsidian.withValues(alpha: 0.76),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0x2CE6EEF8),
                            width: 0.7,
                          ),
                        ),
                        child: Text(
                          source,
                          style: const TextStyle(
                            fontFamily: Wc.fontSans,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFF9F5F0),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (photo == null) ...[
                    Text(source, style: Wc.microEyebrow(p.accent)),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    title,
                    style: Wc.serifTitle(
                      p.ink,
                      size: 18,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    content,
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 13.5,
                      height: 1.55,
                      color: p.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            if (actions.isNotEmpty) ...[
              Divider(height: 0.8, thickness: 0.6, color: p.line),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ComposePost extends StatefulWidget {
  const _ComposePost();

  @override
  State<_ComposePost> createState() => _ComposePostState();
}

class _ComposePostState extends State<_ComposePost> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _content = TextEditingController();
  String? _photo;
  var _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _discard(_photo);
    super.dispose();
  }

  Future<void> _discard(String? path) async {
    try {
      await _deletePhoto(path);
    } catch (_) {
      // A failed draft cleanup should not interrupt navigation.
    }
  }

  Future<void> _pickPhoto() async {
    setState(() => _busy = true);
    try {
      final selected = await kitchenDevice.invokeMethod<String>('photo', {
        'camera': false,
      });
      if (selected == null) return;
      if (!mounted) {
        await _discard(selected);
        return;
      }
      final old = _photo;
      setState(() => _photo = selected);
      await _discard(old);
    } catch (_) {
      _toast('照片无法打开，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final photo = _photo;
    setState(() {
      _busy = true;
      _photo = null;
    });
    try {
      await kitchen.upsert('kitchen_posts', {
        'id': newKitchenId(),
        'date': DateTime.now().toIso8601String(),
        'title': _title.text.trim(),
        'content': _content.text.trim(),
        'path': photo,
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _photo = photo;
          _busy = false;
        });
        _toast('保存失败，请重试。');
      } else {
        await _discard(photo);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('记录我的一餐')),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                children: [
                  WcCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          cursorHeight: kitchenCaretHeight(context),
                          controller: _title,
                          maxLength: 50,
                          decoration: const InputDecoration(labelText: '标题'),
                          validator: (value) => (value?.trim().isEmpty ?? true)
                              ? '请填写标题'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          cursorHeight: kitchenCaretHeight(context),
                          controller: _content,
                          minLines: 4,
                          maxLines: 8,
                          maxLength: 1000,
                          decoration: const InputDecoration(
                            labelText: '这次做饭有什么收获？',
                          ),
                          validator: (value) => (value?.trim().isEmpty ?? true)
                              ? '写下一点做饭经历'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        if (_photo case final path?) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              height: 176,
                              child: Image.file(File(path), fit: BoxFit.cover),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _busy ? null : _pickPhoto,
                                icon: const Icon(Icons.photo_library_outlined),
                                label: Text(_photo == null ? '添加照片' : '更换照片'),
                              ),
                            ),
                            if (_photo != null) ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () {
                                        final path = _photo;
                                        setState(() => _photo = null);
                                        _discard(path);
                                      },
                                child: Text(
                                  '移除照片',
                                  style: TextStyle(color: p.danger),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('保存动态'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
