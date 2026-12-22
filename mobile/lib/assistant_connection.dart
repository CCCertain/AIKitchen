import 'meal_assistant.dart';
import 'meal_planner.dart';
import 'model_connection.dart';

/// 通过现有 ModelConnection 调用后端 `/demo/assistant/turn` 的单回合适配器。
class ConnectionAssistantClient {
  const ConnectionAssistantClient(this.connection);

  final ModelConnection connection;

  Future<AssistantModelTurn> call({
    required List<Map<String, Object?>> messages,
    required Map<String, Object?> context,
  }) async {
    final data = await connection.request(
      '/demo/assistant/turn',
      body: {'messages': messages, 'context': context},
      responseTimeout: const Duration(seconds: 30),
    );
    final reply = data['reply'];
    final calls = data['tool_calls'];
    if (reply is! String || calls is! List) {
      throw const MealProblem('助手没有返回有效结果。');
    }
    final parsed = <AssistantToolCall>[];
    for (final item in calls) {
      if (item is! Map ||
          item['name'] is! String ||
          item['arguments'] is! Map) {
        throw const MealProblem('助手没有返回有效的工具调用。');
      }
      final arguments = <String, Object?>{};
      for (final entry in (item['arguments'] as Map).entries) {
        if (entry.key is! String) {
          throw const MealProblem('助手没有返回有效的工具调用。');
        }
        arguments[entry.key as String] = entry.value;
      }
      parsed.add(
        AssistantToolCall(name: item['name'] as String, arguments: arguments),
      );
    }
    return AssistantModelTurn(reply: reply, toolCalls: parsed);
  }
}
