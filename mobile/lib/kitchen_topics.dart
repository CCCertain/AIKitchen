import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';

import 'kitchen_store.dart';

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
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开手机的分享菜单。')));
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
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: kitchen,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        FilledButton.icon(
          onPressed: () => Navigator.of(
            context,
          ).push<void>(MaterialPageRoute(builder: (_) => const _ComposePost())),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('记录我的一餐'),
        ),
        const SizedBox(height: 12),
        const Text('动态保存在本机，可通过手机分享给朋友。'),
        for (final post in kitchen.rows('kitchen_posts')) ...[
          const SizedBox(height: 20),
          _TopicCard(
            title: post['title'] as String,
            content: post['content'] as String,
            source: '我的动态 · ${dayLabel(post['date'] as String)}',
            photo: post['path'] is String
                ? Image.file(
                    File(post['path'] as String),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const Center(child: Text('照片暂不可读')),
                  )
                : null,
            actions: [
              IconButton(
                tooltip: '分享动态',
                onPressed: () => _share(context, post),
                icon: const Icon(Icons.share_outlined),
              ),
              IconButton(
                tooltip: '删除动态',
                onPressed: () => _remove(context, post),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Text('热门话题', style: Theme.of(context).textTheme.titleLarge),
        for (final topic in topicExamples) ...[
          const SizedBox(height: 12),
          _TopicCard(
            title: topic.title,
            content: topic.content,
            source: '话题示例',
            photo: Image.asset(topic.photo, fit: BoxFit.cover),
          ),
        ],
      ],
    ),
  );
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
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: const Color(0xFFFFFCF6),
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (photo != null) SizedBox(height: 175, child: photo),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 6),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 5),
              Text(content),
            ],
          ),
        ),
        if (actions.isNotEmpty)
          Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
      ],
    ),
  );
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('记录我的一餐')),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            cursorHeight: kitchenCaretHeight(context),
            controller: _title,
            maxLength: 50,
            decoration: const InputDecoration(labelText: '标题'),
            validator: (value) =>
                (value?.trim().isEmpty ?? true) ? '请填写标题' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            cursorHeight: kitchenCaretHeight(context),
            controller: _content,
            minLines: 4,
            maxLines: 8,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: '这次做饭有什么收获？'),
            validator: (value) =>
                (value?.trim().isEmpty ?? true) ? '写下一点做饭经历' : null,
          ),
          const SizedBox(height: 12),
          if (_photo case final path?)
            SizedBox(
              height: 160,
              child: Image.file(File(path), fit: BoxFit.cover),
            ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickPhoto,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(_photo == null ? '添加照片' : '更换照片'),
          ),
          if (_photo != null)
            TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      final path = _photo;
                      setState(() => _photo = null);
                      _discard(path);
                    },
              child: const Text('移除照片'),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('保存动态'),
          ),
        ],
      ),
    ),
  );
}
