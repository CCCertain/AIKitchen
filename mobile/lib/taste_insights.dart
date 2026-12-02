import 'package:material_ui/material_ui.dart';

import 'kitchen_store.dart';
import 'meal_planner.dart';

const _cluesKey = 'taste_clues';

Future<void> rememberTasteClues(String request) async {
  final clues = <String, String>{};
  if (RegExp(r'(?:我喜欢|我偏好|我平时|我一般|我习惯)[^，。；]{0,8}(?:清淡|少盐)')
      .hasMatch(request)) {
    clues['咸淡'] = '偏淡';
  }
  if (RegExp(r'我(?:不吃辣|不能吃辣|不爱吃辣|喜欢不辣|平时吃得不辣)').hasMatch(request)) {
    clues['辣度'] = '不辣';
  } else if (RegExp(r'我(?:喜欢|偏好|平时爱吃)(?:吃)?微辣').hasMatch(request)) {
    clues['辣度'] = '微辣';
  }
  if (clues.isEmpty) return;
  final previous = kitchen.object(_cluesKey);
  await kitchen.put(_cluesKey, {...previous, ...clues});
}

class TasteInsights extends StatelessWidget {
  const TasteInsights({super.key});

  @override
  Widget build(BuildContext context) {
    final saved = kitchen.object('preferences');
    final inferred = kitchen
        .object(_cluesKey)
        .entries
        .where((entry) => entry.value is String && saved[entry.key] == null)
        .toList();
    final completed = kitchen.rows('cooked');
    final tastes = cookingTasteClues(completed).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final oftenCooked = cookingHistoryFor(
      '不知道吃什么',
      completed,
    ).where((entry) => entry.meals >= 2).take(3);
    if (inferred.isEmpty &&
        tastes.isEmpty &&
        oftenCooked.isEmpty &&
        kitchen.object(_cluesKey).isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text('口味线索', style: Theme.of(context).textTheme.titleMedium),
        for (final insight in inferred)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${insight.key} · ${insight.value}'),
            subtitle: const Text('来自你主动描述的长期口味'),
            trailing: TextButton(
              onPressed: () => kitchen.put('preferences', {
                ...kitchen.object('preferences'),
                insight.key: insight.value,
              }),
              child: const Text('确认记住'),
            ),
          ),
        for (final entry in tastes.take(4))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('可能偏好${entry.key}'),
            subtitle: Text('最近做过的 ${entry.value} 餐里有这个味型'),
          ),
        for (final entry in oftenCooked)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(entry.dish.name),
            subtitle: Text('已做过 ${entry.meals} 次'),
          ),
        if (kitchen.object(_cluesKey).isNotEmpty)
          TextButton(
            onPressed: () => kitchen.put(_cluesKey, null),
            child: const Text('清除需求线索'),
          ),
      ],
    );
  }
}
