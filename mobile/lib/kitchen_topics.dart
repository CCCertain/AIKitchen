import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';
import 'kitchen_store.dart';
import 'wechef_atmosphere.dart';
import 'wechef_profile.dart';
import 'wechef_theme.dart';

const topicExamples = [
  (
    id: 'example:one-wok',
    title: '一口锅怎么安排一桌菜？',
    content: '先安排无需占锅的备菜。易回软的炒菜留到上桌前，电饭锅工作时可并行切配。',
    photo: 'assets/supper-table.jpg',
  ),
  (
    id: 'example:family',
    title: '记录一道做得最顺手的家常菜',
    content: '可以记下做过几次、哪一步最容易出错，以及调整之后的效果。',
    photo: 'assets/recipe-egg.jpg',
  ),
];

const _maxImages = 6;
const _localNotice = '仅在本机保存，同一设备上的账号都能看到动态和评论。';

List<String> postPhotos(Map<String, dynamic> post) {
  final paths = post['paths'];
  if (paths is List) {
    final valid = paths.whereType<String>().where((p) => p.isNotEmpty).toSet();
    if (valid.isNotEmpty) return valid.take(_maxImages).toList();
  }
  final path = post['path'];
  return [if (path is String && path.isNotEmpty) path];
}

Map<String, String> _author() {
  final profile = WechefProfile.saved();
  return {'author_key': profile.accountKey, 'author': profile.nickname};
}

Future<void> _discardPhoto(String path) async {
  try {
    await kitchenDevice.invokeMethod<bool>('deletePhoto', {'path': path});
  } on PlatformException {
    // 帖子已经删除，清理失败时不撤销数据库中的删除。
  } on MissingPluginException {
    // 仅在安卓端存在的本地图片通道。
  }
}

void _notice(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> _confirmDelete(BuildContext context, String description) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('确认删除？'),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('保留'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除'),
          ),
        ],
      ),
    ) ??
    false;

class KitchenTopicsPage extends StatelessWidget {
  const KitchenTopicsPage({super.key});

  Future<void> _share(BuildContext context, Map<String, dynamic> post) async {
    final paths = postPhotos(post);
    try {
      await kitchenDevice.invokeMethod<void>('sharePost', {
        'text': '${post['title']}\n\n${post['content']}',
        'path': paths.firstOrNull,
        'paths': paths,
      });
    } catch (_) {
      if (context.mounted) _notice(context, '无法打开手机的分享菜单。');
    }
  }

  Future<void> _remove(BuildContext context, Map<String, dynamic> post) async {
    if (!await _confirmDelete(context, '动态、配图和这条动态下的所有评论将从本机删除。')) return;
    try {
      final deleted = await kitchen.removeKitchenPost(
        post['id'] as String,
        WechefProfile.saved().accountKey,
      );
      if (!deleted) return;
      final remaining = kitchen
          .rows('kitchen_posts')
          .expand(postPhotos)
          .toSet();
      for (final path in postPhotos(post)) {
        if (!remaining.contains(path)) await _discardPhoto(path);
      }
    } on PlatformException {
      if (context.mounted) _notice(context, '删除未保存，请稍后重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([kitchen, wechefProfileRevision]),
      builder: (context, _) {
        final posts = kitchen.rows('kitchen_posts');
        final all = [
          ...posts,
          for (final sample in topicExamples)
            <String, dynamic>{
              'id': sample.id,
              'title': sample.title,
              'content': sample.content,
              'author': '话题示例',
              'asset': sample.photo,
            },
        ];
        final comments = <String, List<Map<String, dynamic>>>{};
        for (final row in kitchen.rows('kitchen_comments')) {
          if (row['post_id'] case final String id) {
            (comments[id] ??= []).add(row);
          }
        }
        final account = WechefProfile.saved().accountKey;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
              itemCount: all.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return WcHeroSurface(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '今天做了什么？',
                          style: Wc.serifTitle(p.heroInk, size: 23),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _localNotice,
                          style: TextStyle(
                            color: p.heroMuted,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          key: const ValueKey('topics-compose'),
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => const _ComposePost(),
                            ),
                          ),
                          icon: const Icon(
                            Icons.add_a_photo_outlined,
                            size: 18,
                          ),
                          label: const Text('记录我的一餐'),
                        ),
                      ],
                    ),
                  );
                }
                final post = all[index - 1];
                final example = index > posts.length;
                final id = post['id'] as String;
                final replies = comments[id] ?? const <Map<String, dynamic>>[];
                final own =
                    post['author_key'] == null || post['author_key'] == account;
                void openComments() => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _Comments(post: post, example: example),
                  ),
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (index == 1 || index == posts.length + 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 21, bottom: 10),
                        child: WcSectionTitle(
                          example ? '示例话题' : '本机动态',
                          subtitle: example ? null : '共 ${posts.length} 篇',
                        ),
                      ),
                    WcCard(
                      key: ValueKey('post-$id'),
                      margin: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _PostContent(post: post),
                          if (replies.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: InkWell(
                                onTap: openComments,
                                child: Text(
                                  '${replies.last['author']}  ·  ${replies.last['content']}',
                                  style: TextStyle(
                                    color: p.inkSoft,
                                    height: 1.4,
                                    fontSize: 13,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Divider(color: p.line, height: 1),
                          Row(
                            children: [
                              Flexible(
                                child: TextButton.icon(
                                  key: ValueKey('comments-$id'),
                                  onPressed: openComments,
                                  icon: const Icon(
                                    Icons.chat_bubble_outline,
                                    size: 18,
                                  ),
                                  label: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      replies.isEmpty
                                          ? '评论'
                                          : '评论 ${replies.length}',
                                    ),
                                  ),
                                ),
                              ),
                              const Spacer(),
                              if (!example)
                                IconButton(
                                  tooltip: '分享动态',
                                  onPressed: () => _share(context, post),
                                  icon: Icon(
                                    Icons.share_outlined,
                                    color: p.inkSoft,
                                  ),
                                ),
                              if (!example && own)
                                IconButton(
                                  tooltip: '删除动态',
                                  onPressed: () => _remove(context, post),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    color: p.inkSoft,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _PostContent extends StatelessWidget {
  const _PostContent({required this.post});
  final Map<String, dynamic> post;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final asset = post['asset'] as String?;
    final paths = asset == null ? postPhotos(post) : [asset];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            post['author'] ?? '本机动态',
            if (post['date'] case final String date) dayLabel(date),
          ].join('  ·  '),
          style: TextStyle(color: p.inkSoft, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Text(post['title'] as String, style: Wc.serifTitle(p.ink, size: 19)),
        const SizedBox(height: 6),
        Text(
          post['content'] as String,
          style: TextStyle(color: p.inkSoft, height: 1.55),
        ),
        if (paths.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Pictures(
            id: post['id'] as String,
            paths: paths,
            asset: asset != null,
          ),
        ],
      ],
    );
  }
}

Widget _photo(String path, {required bool asset, bool full = false}) {
  final fit = full ? BoxFit.contain : BoxFit.cover;
  if (asset) return Image.asset(path, fit: fit);
  return Image.file(
    File(path),
    fit: fit,
    cacheWidth: full ? 1920 : 720,
    errorBuilder: (context, _, _) => ColoredBox(
      color: WcPalette.of(context).subtle,
      child: const Center(
        child: Icon(Icons.broken_image_outlined, semanticLabel: '照片暂不可读'),
      ),
    ),
  );
}

class _Pictures extends StatelessWidget {
  const _Pictures({
    required this.id,
    required this.paths,
    this.asset = false,
    this.onRemove,
  });
  final String id;
  final List<String> paths;
  final bool asset;
  final ValueChanged<int>? onRemove;

  @override
  Widget build(BuildContext context) {
    Widget picture(int i) => ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            label: '查看第 ${i + 1} 张照片',
            button: true,
            child: GestureDetector(
              key: ValueKey('photo-$id-$i'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      _Gallery(paths: List.of(paths), initial: i, asset: asset),
                ),
              ),
              child: _photo(paths[i], asset: asset),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 2,
              right: 2,
              child: IconButton(
                tooltip: '移除第 ${i + 1} 张照片',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => onRemove!(i),
                icon: const Icon(Icons.close, size: 18),
              ),
            ),
        ],
      ),
    );
    if (paths.length == 1) {
      return AspectRatio(aspectRatio: 1.86, child: picture(0));
    }
    return GridView.count(
      padding: EdgeInsets.zero,
      crossAxisCount: paths.length == 2 || paths.length == 4 ? 2 : 3,
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 6,
      mainAxisSpacing: 6,
      children: [for (var i = 0; i < paths.length; i++) picture(i)],
    );
  }
}

class _Gallery extends StatefulWidget {
  const _Gallery({
    required this.paths,
    required this.initial,
    required this.asset,
  });
  final List<String> paths;
  final int initial;
  final bool asset;
  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  late final _pages = PageController(initialPage: widget.initial);
  late int index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(
        '${index + 1} / ${widget.paths.length}',
        style: const TextStyle(color: Colors.white),
      ),
    ),
    body: SafeArea(
      child: PageView.builder(
        key: const ValueKey('topic-gallery'),
        controller: _pages,
        itemCount: widget.paths.length,
        onPageChanged: (value) => setState(() => index = value),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 5,
          child: _photo(widget.paths[i], asset: widget.asset, full: true),
        ),
      ),
    ),
  );
}

class _Comments extends StatefulWidget {
  const _Comments({required this.post, required this.example});
  final Map<String, dynamic> post;
  final bool example;
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  var _saving = false;
  String? _sendError;
  String get id => widget.post['id'] as String;

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final content = _text.text.trim();
    if (content.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _sendError = null;
    });
    try {
      final saved = await kitchen.addKitchenComment({
        'id': newKitchenId(),
        'post_id': id,
        ..._author(),
        'date': DateTime.now().toIso8601String(),
        'content': content,
      }, example: widget.example);
      if (!mounted) return;
      if (!saved) {
        setState(() => _sendError = '这条动态已删除。');
        return;
      }
      _text.clear();
      FocusScope.of(context).unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Wc.curve,
          );
        }
      });
    } on PlatformException {
      if (mounted) setState(() => _sendError = '评论没能保存，内容已保留，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove(String commentId) async {
    if (!await _confirmDelete(context, '从本机删除这条评论？')) return;
    try {
      await kitchen.removeKitchenComment(
        commentId,
        WechefProfile.saved().accountKey,
      );
    } on PlatformException {
      if (mounted) _notice(context, '删除未保存，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('本机评论'),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  Expanded(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        kitchen,
                        wechefProfileRevision,
                      ]),
                      builder: (context, _) {
                        final comments = kitchen
                            .rows('kitchen_comments')
                            .where((c) => c['post_id'] == id)
                            .toList();
                        final account = WechefProfile.saved().accountKey;
                        return ListView.builder(
                          controller: _scroll,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                          itemCount: comments.length + 1,
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  WcCard(
                                    child: _PostContent(post: widget.post),
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    comments.isEmpty
                                        ? '还没有评论，来聊聊吧'
                                        : '${comments.length} 条评论',
                                    style: Wc.serifTitle(p.ink, size: 17),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              );
                            }
                            final c = comments[i - 1];
                            return WcCard(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.fromLTRB(14, 8, 10, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${c['author']}  ·  ${dayLabel(c['date'] as String)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: p.inkSoft,
                                          ),
                                        ),
                                      ),
                                      if (c['author_key'] == account)
                                        IconButton(
                                          tooltip: '删除评论',
                                          onPressed: () =>
                                              _remove(c['id'] as String),
                                          icon: Icon(
                                            Icons.delete_outline,
                                            size: 19,
                                            color: p.inkSoft,
                                          ),
                                        ),
                                    ],
                                  ),
                                  Text(
                                    c['content'] as String,
                                    style: TextStyle(color: p.ink, height: 1.5),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  if (_sendError case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(color: p.danger, fontSize: 13),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('comment-text'),
                            controller: _text,
                            readOnly: _saving,
                            cursorHeight: kitchenCaretHeight(context),
                            minLines: 1,
                            maxLines: 2,
                            maxLength: 300,
                            decoration: const InputDecoration(
                              hintText: '写下你的评论',
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _text,
                          builder: (_, value, _) => FilledButton(
                            key: const ValueKey('comment-send'),
                            onPressed: _saving || value.text.trim().isEmpty
                                ? null
                                : _send,
                            child: const Text('发表'),
                          ),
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
  final _paths = <String>[];
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    for (final path in _paths) {
      unawaited(_discardPhoto(path));
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_busy || _paths.length >= _maxImages) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final selected = await kitchenDevice.invokeMethod<String>('photo', {
        'camera': false,
      });
      if (selected == null || selected.isEmpty) return;
      if (!mounted) {
        await _discardPhoto(selected);
        return;
      }
      if (!_paths.contains(selected)) setState(() => _paths.add(selected));
    } catch (_) {
      if (mounted) _notice(context, '无法读取这张照片，请重新选择。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final photos = List.of(_paths);
    // 写入进行中由本次操作持有这些文件，页面被关闭时不能误删已发布的图。
    setState(() {
      _busy = true;
      _paths.clear();
    });
    try {
      await kitchen.upsert('kitchen_posts', {
        'id': newKitchenId(),
        'date': DateTime.now().toIso8601String(),
        ..._author(),
        'title': _title.text.trim(),
        'content': _content.text.trim(),
        'paths': photos,
        'path': photos.firstOrNull,
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) {
        for (final path in photos) {
          await _discardPhoto(path);
        }
        return;
      }
      setState(() {
        _paths.addAll(photos);
        _busy = false;
      });
      _notice(context, '动态保存失败，已保留草稿，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('记录我的一餐'),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Form(
                key: _form,
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    WcCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: const ValueKey('post-title'),
                            controller: _title,
                            cursorHeight: kitchenCaretHeight(context),
                            maxLength: 50,
                            readOnly: _busy,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: '标题'),
                            validator: (value) =>
                                (value?.trim().isEmpty ?? true)
                                ? '请填写标题'
                                : null,
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            key: const ValueKey('post-content'),
                            controller: _content,
                            cursorHeight: kitchenCaretHeight(context),
                            minLines: 3,
                            maxLines: 7,
                            maxLength: 1000,
                            readOnly: _busy,
                            decoration: const InputDecoration(
                              labelText: '这次做饭有什么收获？',
                            ),
                            validator: (value) =>
                                (value?.trim().isEmpty ?? true)
                                ? '写下一点做饭经历'
                                : null,
                          ),
                          if (_paths.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            _Pictures(
                              id: 'draft',
                              paths: _paths,
                              onRemove: _busy
                                  ? null
                                  : (i) {
                                      final old = _paths[i];
                                      setState(() => _paths.removeAt(i));
                                      unawaited(_discardPhoto(old));
                                    },
                            ),
                          ],
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            key: const ValueKey('post-add-photo'),
                            onPressed: _busy || _paths.length >= _maxImages
                                ? null
                                : _pickPhoto,
                            icon: const Icon(Icons.photo_library_outlined),
                            label: Text('添加照片  ${_paths.length}/$_maxImages'),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _localNotice,
                            style: TextStyle(
                              color: p.inkSoft,
                              height: 1.45,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton(
                            key: const ValueKey('post-publish'),
                            onPressed: _busy ? null : _save,
                            child: const Text('发布到本机'),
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
    );
  }
}
