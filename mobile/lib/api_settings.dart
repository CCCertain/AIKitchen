import 'package:material_ui/material_ui.dart';

import 'meal_planner.dart';
import 'model_connection.dart';
import 'wechef_atmosphere.dart';
import 'wechef_theme.dart';

/// 手机端「API 配置」页：保存推荐服务地址与访问口令，并管理服务端模型 API 配置。
class ApiSettingsPage extends StatefulWidget {
  const ApiSettingsPage({super.key});

  @override
  State<ApiSettingsPage> createState() => _ApiSettingsPageState();
}

class _ApiSettingsPageState extends State<ApiSettingsPage> {
  final _address = TextEditingController();
  final _token = TextEditingController();
  final _model = TextEditingController();
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  final _hourlyLimit = TextEditingController();

  bool _hideToken = true;
  bool _loading = false;
  Map<String, dynamic>? _config;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _address.text = ModelConnection.defaultAddress;
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreConnection());
  }

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    _model.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    _hourlyLimit.dispose();
    super.dispose();
  }

  ModelConnection? _connectionFromForm() =>
      ModelConnection.online(_address.text, _token.text);

  void _show(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  Future<void> _restoreConnection() async {
    try {
      final saved = ModelConnection.saved;
      if (saved != null) {
        if (!mounted) return;
        setState(() {
          _address.text = saved.origin.toString();
          _token.text = saved.token;
        });
        await _refreshConfig(saved, quiet: true);
        return;
      }
      final current = await ModelConnection.current();
      if (!mounted) return;
      setState(() {
        _address.text = current.origin.toString();
        _token.text = current.token;
      });
      await _refreshConfig(current, quiet: true);
    } on Object {
      // 尚未配置时保持空表单，由用户填写。
    }
  }

  Future<void> _refreshConfig(
    ModelConnection connection, {
    bool quiet = false,
  }) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final data = await connection.request(
        '/demo/config',
        responseTimeout: const Duration(seconds: 15),
      );
      if (!mounted) return;
      setState(() {
        _config = Map<String, dynamic>.from(data);
        _model.text = data['model']?.toString() ?? '';
        _baseUrl.text = data['base_url']?.toString() ?? '';
        _hourlyLimit.text = data['hourly_limit']?.toString() ?? '';
        _apiKey.clear();
        _loading = false;
      });
      if (!quiet) _show('已读取当前 API 配置。');
    } on MealProblem catch (error) {
      if (!mounted) return;
      setState(() {
        _config = null;
        _loading = false;
      });
      if (!quiet) _show(error.message, error: true);
    } on Object {
      if (!mounted) return;
      setState(() {
        _config = null;
        _loading = false;
      });
      if (!quiet) _show('读取配置失败，请检查服务地址和网络。', error: true);
    }
  }

  Future<void> _saveConnection() async {
    final connection = _connectionFromForm();
    if (connection == null) {
      _show(
        '服务地址或访问口令格式不对：公开地址需使用 https:// 并填写 32–128 位访问口令；本机调试可用 http://127.0.0.1:端口。',
        error: true,
      );
      return;
    }
    await ModelConnection.save(connection);
    await _refreshConfig(connection, quiet: true);
    if (!mounted) return;
    if (_config == null) {
      _show('服务配置已保存，但读取服务端配置失败，请点「测试连接」。', error: true);
      return;
    }
    _show(
      _config!['configured'] == true
          ? '服务配置已保存，连接正常。'
          : '服务配置已保存；模型 API 尚未配置，请在下方填写 API Key。',
    );
  }

  Future<void> _testAndRefresh(ModelConnection connection) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      await connection.request(
        '/demo/connection',
        responseTimeout: const Duration(seconds: 15),
      );
      await _refreshConfig(connection, quiet: true);
      _show('连接正常，模型已配置。');
    } on MealProblem catch (error) {
      await _refreshConfig(connection, quiet: true);
      _show(error.message, error: true);
    } on Object {
      if (!mounted) return;
      setState(() => _loading = false);
      _show('连接失败，请检查服务地址和网络。', error: true);
    }
  }

  Future<void> _testConnection() async {
    final connection = _connectionFromForm();
    if (connection == null) {
      _show('请先填写并保存正确的服务地址和访问口令。', error: true);
      return;
    }
    await ModelConnection.save(connection);
    await _testAndRefresh(connection);
  }

  Map<String, Object> _modelPayload() {
    final payload = <String, Object>{};
    final model = _model.text.trim();
    final baseUrl = _baseUrl.text.trim();
    final apiKey = _apiKey.text.trim();
    final limit = _hourlyLimit.text.trim();
    if (model.isNotEmpty) payload['model'] = model;
    if (baseUrl.isNotEmpty) payload['base_url'] = baseUrl;
    if (apiKey.isNotEmpty) payload['api_key'] = apiKey;
    if (limit.isNotEmpty) {
      final parsed = int.tryParse(limit);
      if (parsed == null) {
        throw const FormatException('每小时请求上限需填写整数。');
      }
      payload['hourly_limit'] = parsed;
    }
    return payload;
  }

  Future<void> _saveModelConfig() async {
    final connection = _connectionFromForm();
    if (connection == null) {
      _show('请先填写并保存正确的服务地址和访问口令。', error: true);
      return;
    }
    final Map<String, Object> payload;
    try {
      payload = _modelPayload();
    } on FormatException catch (error) {
      _show(error.message, error: true);
      return;
    }
    if (payload.isEmpty) {
      _show('没有需要保存的修改。', error: true);
      return;
    }
    await ModelConnection.save(connection);
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final data = await connection.request(
        '/demo/config',
        body: payload,
        responseTimeout: const Duration(seconds: 15),
      );
      if (!mounted) return;
      setState(() {
        _config = Map<String, dynamic>.from(data);
        _model.text = data['model']?.toString() ?? _model.text;
        _baseUrl.text = data['base_url']?.toString() ?? _baseUrl.text;
        _hourlyLimit.text =
            data['hourly_limit']?.toString() ?? _hourlyLimit.text;
        _apiKey.clear();
        _loading = false;
      });
      final warning = data['storage_warning']?.toString();
      _show(
        warning == null || warning.isEmpty
            ? 'API 配置已保存并生效。'
            : 'API 配置已生效。$warning',
      );
    } on MealProblem catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _show(error.message, error: true);
    } on Object {
      if (!mounted) return;
      setState(() => _loading = false);
      _show('保存 API 配置失败，请检查网络或服务端。', error: true);
    }
  }

  Future<void> _clearApiKey() async {
    final connection = _connectionFromForm();
    if (connection == null) {
      _show('请先填写并保存正确的服务地址和访问口令。', error: true);
      return;
    }
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final data = await connection.request(
        '/demo/config/key',
        method: 'DELETE',
        responseTimeout: const Duration(seconds: 15),
      );
      if (!mounted) return;
      setState(() {
        _config = Map<String, dynamic>.from(data);
        _apiKey.clear();
        _loading = false;
      });
      _show(
        data['sources'] is Map && data['sources']['api_key'] == 'env'
            ? '运行时 Key 已清除，当前仍使用服务端环境变量中的 Key。'
            : '运行时 API Key 已清除。',
      );
    } on MealProblem catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _show(error.message, error: true);
    } on Object {
      if (!mounted) return;
      setState(() => _loading = false);
      _show('清除失败，请检查网络或服务端。', error: true);
    }
  }

  Future<void> _resetConfig() async {
    final connection = _connectionFromForm();
    if (connection == null) {
      _show('请先填写并保存正确的服务地址和访问口令。', error: true);
      return;
    }
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final data = await connection.request(
        '/demo/config',
        method: 'DELETE',
        responseTimeout: const Duration(seconds: 15),
      );
      if (!mounted) return;
      setState(() {
        _config = Map<String, dynamic>.from(data);
        _model.text = data['model']?.toString() ?? '';
        _baseUrl.text = data['base_url']?.toString() ?? '';
        _hourlyLimit.text = data['hourly_limit']?.toString() ?? '';
        _apiKey.clear();
        _loading = false;
      });
      _show('已恢复服务端环境变量或默认配置。');
    } on MealProblem catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _show(error.message, error: true);
    } on Object {
      if (!mounted) return;
      setState(() => _loading = false);
      _show('恢复默认配置失败，请检查网络或服务端。', error: true);
    }
  }

  String _sourceLabel(Map<String, dynamic> sources, String field) {
    final source = sources[field]?.toString() ?? '';
    return switch (source) {
      'runtime' => 'App 保存的运行时配置',
      'env' => '服务端环境变量',
      'file' => '服务端 .env 文件',
      _ => '默认值',
    };
  }

  List<Widget> _statusRows(BuildContext context, WcPalette p) {
    final config = _config;
    if (config == null) return const [];
    final sources = config['sources'] is Map
        ? Map<String, dynamic>.from(config['sources'] as Map)
        : const <String, dynamic>{};
    final configured = config['configured'] == true;
    final preview = config['key_preview']?.toString() ?? '';
    final persisted = config['persisted'] == true;
    final warning = config['storage_warning']?.toString();
    final storageLabel = warning != null && warning.isNotEmpty
        ? '当前仅本次服务进程生效'
        : persisted
        ? '已保存到服务端运行时配置文件'
        : '未写运行时文件（使用环境变量 / .env 或默认值）';
    return [
      _InfoRow(
        label: '模型 API',
        value: configured ? '已配置（${preview.isEmpty ? '已隐藏' : preview}）' : '未配置',
      ),
      _InfoRow(
        label: '模型',
        value: '${config['model'] ?? ''}（${_sourceLabel(sources, 'model')}）',
      ),
      _InfoRow(label: 'API 地址', value: '${config['base_url'] ?? ''}'),
      _InfoRow(
        label: '每小时上限',
        value:
            '${config['hourly_limit'] ?? ''}（${_sourceLabel(sources, 'hourly_limit')}）',
      ),
      _InfoRow(label: '保存状态', value: storageLabel),
      if (warning != null && warning.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            warning,
            style: TextStyle(
              fontFamily: Wc.fontSans,
              fontSize: 12.5,
              color: p.danger,
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return WechefAtmosphereBackdrop(
      isNight: p.isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('API 配置')),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
              children: [
                WcCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '服务连接',
                        style: Wc.serifTitle(
                          p.ink,
                          size: 20,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('api-address'),
                        controller: _address,
                        decoration: const InputDecoration(
                          labelText: '后端服务地址',
                          hintText: 'https://你的服务地址，或 http://127.0.0.1:8765',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('api-token'),
                        controller: _token,
                        obscureText: _hideToken,
                        decoration: InputDecoration(
                          labelText: '访问口令',
                          hintText: '服务端的 KITCHEN_ACCESS_TOKEN',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _hideToken ? '显示口令' : '隐藏口令',
                            icon: Icon(
                              _hideToken
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setState(() => _hideToken = !_hideToken),
                          ),
                        ),
                        autocorrect: false,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            key: const Key('api-save-connection'),
                            onPressed: _loading ? null : _saveConnection,
                            child: const Text('保存并连接'),
                          ),
                          OutlinedButton(
                            onPressed: _loading ? null : _testConnection,
                            child: const Text('测试连接'),
                          ),
                        ],
                      ),
                      if (_loading) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: const LinearProgressIndicator(),
                        ),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: _messageIsError
                                ? p.dangerSoft
                                : p.successSoft,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: (_messageIsError ? p.danger : p.success)
                                  .withValues(alpha: 0.25),
                            ),
                          ),
                          child: Text(
                            _message!,
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 12.5,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                              color: _messageIsError ? p.danger : p.success,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                WcCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '模型 API 管理',
                        style: Wc.serifTitle(
                          p.ink,
                          size: 20,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      if (_config != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: p.subtle,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: _statusRows(context, p),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Text(
                            '保存服务连接后可读取和管理服务端模型 API 配置。',
                            style: TextStyle(
                              fontFamily: Wc.fontSans,
                              fontSize: 13,
                              color: p.inkSoft,
                            ),
                          ),
                        ),
                      TextField(
                        key: const Key('api-model'),
                        controller: _model,
                        decoration: const InputDecoration(
                          labelText: '模型名称',
                          hintText: 'deepseek-flash',
                          border: OutlineInputBorder(),
                        ),
                        autocorrect: false,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('api-base-url'),
                        controller: _baseUrl,
                        decoration: const InputDecoration(
                          labelText: '模型 API 地址',
                          hintText: 'https://api.deepseek.com/chat/completions',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('api-key'),
                        controller: _apiKey,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: '新的 API Key（留空表示不修改）',
                          border: OutlineInputBorder(),
                        ),
                        autocorrect: false,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('api-hourly-limit'),
                        controller: _hourlyLimit,
                        decoration: const InputDecoration(
                          labelText: '每小时请求上限',
                          hintText: '60',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            key: const Key('api-save-model'),
                            onPressed: _loading ? null : _saveModelConfig,
                            child: const Text('保存 API 配置'),
                          ),
                          OutlinedButton(
                            onPressed: _loading
                                ? null
                                : () {
                                    final connection = _connectionFromForm();
                                    if (connection == null) {
                                      _show(
                                        '请先填写并保存正确的服务地址和访问口令。',
                                        error: true,
                                      );
                                      return;
                                    }
                                    _refreshConfig(connection);
                                  },
                            child: const Text('读取当前配置'),
                          ),
                          OutlinedButton(
                            onPressed: _loading ? null : _clearApiKey,
                            child: const Text('清除已保存的 Key'),
                          ),
                          OutlinedButton(
                            onPressed: _loading ? null : _resetConfig,
                            child: const Text('恢复默认配置'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'API Key 仅保存在服务端，本机不显示明文。',
                    style: TextStyle(
                      fontFamily: Wc.fontSans,
                      fontSize: 12,
                      color: p.faint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12.5,
                color: p.inkSoft,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontFamily: Wc.fontSans,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
