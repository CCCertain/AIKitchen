/// 统一菜谱与排程步骤标题格式化工具。
///
/// 仅清理步骤标题开头与视觉编号重复的序号前缀，完整保留真实烹饪数量、
/// 时间、温度和调味信息（如 2分钟、3克盐、1.5勺生抽、180℃预热、2个鸡蛋）。
final _leadingStepNumberPatterns = <RegExp>[
  // 第1步： / 第 01 步、 / 第1步
  RegExp(r'^\s*第\s*\d{1,2}\s*步\s*(?:[:：、.\-－]\s*|\s+)'),
  // 步骤1： / 步骤 01: / 步骤1
  RegExp(r'^\s*步骤\s*\d{1,2}\s*(?:[:：、.\-－]\s*|\s+)'),
  // Step 1: / Step 01. / step 2
  RegExp(r'^\s*step\s*\d{1,2}\s*(?:[:：、.\-－]\s*|\s+)', caseSensitive: false),
  // （1） / (01) / (1).
  RegExp(r'^\s*[（(]\s*\d{1,2}\s*[）)]\s*(?:[:：、.\-－]\s*)?'),
  // 1. / 01. / 1． （排除 1.5勺 等小数）
  RegExp(r'^\s*\d{1,2}\s*[.．](?!\d)\s*'),
  // 1、 / 01、 / 1: / 1： / 1) / 1）
  RegExp(r'^\s*\d{1,2}\s*[、:：)）]\s*'),
];

/// 清理与独立视觉编号（01、02、03）重复的前导步骤序号。
///
/// 不会改动步骤 ID、时长、依赖关系、图片索引或具体操作内容。
/// 如果移除前缀后为空字符串，回退返回去除首尾空白的原文。
String formatStepTitle(String raw) {
  final original = raw.trim();
  if (original.isEmpty) return '';

  var current = original;
  // 最多剥离两层（兼容如 "1. 步骤1：清洗食材"）
  for (var pass = 0; pass < 2; pass++) {
    var changed = false;
    for (final pattern in _leadingStepNumberPatterns) {
      final match = pattern.firstMatch(current);
      if (match != null && match.end < current.length) {
        final stripped = current.substring(match.end).trimLeft();
        if (stripped.isNotEmpty) {
          current = stripped;
          changed = true;
          break;
        }
      }
    }
    if (!changed) break;
  }
  return current.isEmpty ? original : current;
}
