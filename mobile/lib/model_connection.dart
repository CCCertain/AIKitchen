import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart';

const _defaultOrigin = String.fromEnvironment(
  'KITCHEN_API_URL',
  defaultValue: 'http://127.0.0.1:8765',
);
const _storageKey = 'model_connection';

class ModelConnection {
  const ModelConnection(this.origin, this.token);

  final Uri origin;
  final String token;

  static ModelConnection? online(String address, String token) {
    final uri = Uri.tryParse(address.trim());
    final normalizedToken = token.trim();
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        !RegExp(r'^[A-Za-z0-9_-]{32,128}$').hasMatch(normalizedToken)) {
      return null;
    }
    return ModelConnection(Uri.parse(uri.origin), normalizedToken);
  }

  static ModelConnection? get saved {
    final config = kitchen.object(_storageKey);
    return online(
      config['origin']?.toString() ?? '',
      config['token']?.toString() ?? '',
    );
  }

  static ModelConnection get current =>
      saved ?? ModelConnection(Uri.parse(_defaultOrigin), '');

  Future<Map> request(String path, {Map<String, Object>? body}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final target = origin.resolve(path);
      final request = body == null
          ? await client.getUrl(target)
          : await client.postUrl(target);
      request.followRedirects = false;
      if (token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        final payload = utf8.encode(jsonEncode(body));
        request.headers.contentType = ContentType.json;
        request.contentLength = payload.length;
        request.add(payload);
      }
      final response = await request.close().timeout(
        Duration(seconds: origin.scheme == 'https' ? 100 : 32),
      );
      final decoded = jsonDecode(
        await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 6)),
      );
      if (decoded is! Map) throw const MealProblem('服务没有返回可用的数据。');
      if (response.statusCode != HttpStatus.ok) {
        throw MealProblem(decoded['error']?.toString() ?? '智能推荐服务暂时不可用。');
      }
      return decoded;
    } on MealProblem {
      rethrow;
    } on Exception {
      throw MealProblem(
        origin.scheme == 'https'
            ? '暂时连不上联网服务，请检查网络和服务地址后重试。'
            : '暂时连不上电脑端智能服务。你可以检查 USB 连接，或先离线试用。',
      );
    } finally {
      client.close(force: true);
    }
  }
}

class ModelConnectionPage extends StatefulWidget {
  const ModelConnectionPage({super.key});

  @override
  State<ModelConnectionPage> createState() => _ModelConnectionPageState();
}

class _ModelConnectionPageState extends State<ModelConnectionPage> {
  late final _address = TextEditingController(
    text: ModelConnection.saved?.origin.toString() ?? '',
  );
  late final _token = TextEditingController(
    text: ModelConnection.saved?.token ?? '',
  );
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final selected = ModelConnection.online(_address.text, _token.text);
    if (selected == null) {
      setState(() => _message = '请输入 HTTPS 服务地址和有效的推荐访问口令。');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final response = await selected.request('/demo/connection');
      if (response['status'] != 'ok') throw const MealProblem('未能验证推荐服务。');
      await kitchen.put(_storageKey, {
        'origin': selected.origin.toString(),
        'token': selected.token,
      });
      if (mounted) setState(() => _message = '联网服务已连接。回到首页即可推荐菜单。');
    } on MealProblem catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on Exception {
      if (mounted) setState(() => _message = '保存连接失败，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    setState(() => _busy = true);
    try {
      await kitchen.put(_storageKey, null);
      if (!mounted) return;
      _address.clear();
      _token.clear();
      setState(() => _message = '已切回电脑联调。');
    } on Exception {
      if (mounted) setState(() => _message = '更新设置失败，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('联网推荐设置')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('连接一次后，手机可以用 Wi‑Fi 或流量推荐菜单。'),
        const SizedBox(height: 16),
        TextField(
          controller: _address,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enabled: !_busy,
          decoration: const InputDecoration(labelText: 'HTTPS 服务地址'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _token,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enabled: !_busy,
          decoration: const InputDecoration(labelText: '推荐访问口令'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _connect,
          child: Text(_busy ? '正在处理…' : '测试并保存'),
        ),
        if (ModelConnection.saved != null)
          TextButton(
            onPressed: _busy ? null : _clear,
            child: const Text('切回电脑联调'),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_message!),
          ),
      ],
    ),
  );
}
