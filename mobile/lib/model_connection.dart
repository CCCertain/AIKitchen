import 'dart:convert';
import 'dart:io';

import 'kitchen_store.dart';
import 'meal_planner.dart';

const _defaultOrigin = String.fromEnvironment(
  'KITCHEN_API_URL',
  defaultValue: 'https://zhiwei-kitchen-api.onrender.com',
);
const _storageKey = 'model_connection';
final _tokenPattern = RegExp(r'^[A-Za-z0-9_-]{32,128}$');
const _loopbackHosts = {'127.0.0.1', 'localhost', '::1'};

class ModelConnection {
  const ModelConnection(this.origin, this.token);

  final Uri origin;
  final String token;

  /// 编译时默认地址，用于设置页预填。
  static String get defaultAddress => _defaultOrigin;

  static ModelConnection? online(String address, String token) {
    final uri = Uri.tryParse(address.trim());
    final normalizedToken = token.trim();
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    final loopback = uri.scheme == 'http' && _loopbackHosts.contains(uri.host);
    if (uri.scheme != 'https' && !loopback) return null;
    if (normalizedToken.isNotEmpty &&
        !_tokenPattern.hasMatch(normalizedToken)) {
      return null;
    }
    if (!loopback && normalizedToken.isEmpty) return null;
    return ModelConnection(Uri.parse(uri.origin), normalizedToken);
  }

  static ModelConnection? get saved {
    final config = kitchen.object(_storageKey);
    return online(
      config['origin']?.toString() ?? '',
      config['token']?.toString() ?? '',
    );
  }

  static Future<void> save(ModelConnection connection) => kitchen.put(
    _storageKey,
    {'origin': connection.origin.toString(), 'token': connection.token},
  );

  static Future<void> clearSaved() => kitchen.put(_storageKey, null);

  static Future<ModelConnection> current() async {
    await kitchen.load();
    // 用户在 App 里保存的服务配置优先于编译时默认配置。
    final previous = saved;
    if (previous != null) return previous;
    final origin = Uri.parse(_defaultOrigin);
    if (origin.scheme == 'http' && _loopbackHosts.contains(origin.host)) {
      return ModelConnection(origin, '');
    }
    final token = await kitchenDevice.invokeMethod<String>('kitchenAccess');
    final provisioned = online(_defaultOrigin, token ?? '');
    if (provisioned != null) return provisioned;
    throw const MealProblem('这台手机尚未配置推荐服务。请在「我的 → API 配置」中填写服务地址和访问口令。');
  }

  Future<Map> request(
    String path, {
    Map<String, Object>? body,
    Duration? responseTimeout,
    String? method,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final target = origin.resolve(path);
      final verb = (method ?? (body == null ? 'GET' : 'POST')).toUpperCase();
      final request = switch (verb) {
        'GET' => await client.getUrl(target),
        'DELETE' => await client.deleteUrl(target),
        _ => await client.postUrl(target),
      };
      request.followRedirects = false;
      if (token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null && verb != 'GET' && verb != 'DELETE') {
        final payload = utf8.encode(jsonEncode(body));
        request.headers.contentType = ContentType.json;
        request.contentLength = payload.length;
        request.add(payload);
      }
      final response = await request.close().timeout(
        responseTimeout ??
            Duration(seconds: origin.scheme == 'https' ? 100 : 32),
      );
      if (response.statusCode == HttpStatus.unauthorized) {
        throw const MealProblem('这台手机的推荐权限已失效，本机菜谱仍可使用。');
      }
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
      throw MealProblem('暂时连不上推荐服务，请确认手机能上网后重试。');
    } finally {
      client.close(force: true);
    }
  }
}
