import 'dart:convert';
import 'dart:io';

import 'kitchen_store.dart';
import 'meal_planner.dart';

const _defaultOrigin = String.fromEnvironment(
  'KITCHEN_API_URL',
  defaultValue: 'https://zhiwei-kitchen-api.onrender.com',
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

  static Future<ModelConnection> current() async {
    await kitchen.load();
    final origin = Uri.parse(_defaultOrigin);
    if (origin.scheme == 'http' && origin.host == '127.0.0.1') {
      return ModelConnection(origin, '');
    }
    final token = await kitchenDevice.invokeMethod<String>('kitchenAccess');
    final provisioned = online(_defaultOrigin, token ?? '');
    final previous = saved;
    if (provisioned != null) return provisioned;
    if (previous != null && previous.origin == origin) return previous;
    throw const MealProblem('这台手机尚未开通推荐。你仍可以先用本机菜谱。');
  }

  Future<Map> request(
    String path, {
    Map<String, Object>? body,
    Duration? responseTimeout,
  }) async {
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
