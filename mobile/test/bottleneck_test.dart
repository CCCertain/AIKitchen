import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

Dish _dish(String id, List<RecipeStep> steps) =>
    Dish(id, '测试$id', '热菜', 8, const ['家常'], const [], steps);

MealBrief _brief({int cooks = 2, int burners = 2}) => MealBrief(
  scene: '家常',
  people: 3,
  count: 3,
  budgetCents: 30000,
  serveAt: DateTime(2026, 12, 21, 19),
  request: '',
  avoid: '',
  cooks: cooks,
  burners: burners,
  hasWok: true,
  hasSteamer: true,
  hasRiceCooker: true,
);

void main() {
  test(
    'Resource bottleneck names the limiting device and quantifies one more',
    () {
      final menu = [
        for (final id in ['a', 'b', 'c'])
          _dish(id, const [
            (title: '用锅烹调', minutes: 10, needs: ['cook', 'burner', 'wok']),
          ]),
      ];
      final brief = _brief();
      final plan = planForServing(
        brief,
        menu,
        availableFrom: brief.serveAt.subtract(const Duration(hours: 1)),
      );
      expect(plan.bottleneck, contains('炒锅'));
      expect(plan.bottleneck, contains('共需 30 分钟'));
      expect(plan.bottleneck, contains('只有 1 口可用'));
      expect(plan.bottleneck, contains('再加 1 口'));
      expect(plan.bottleneck, contains('降到 20 分钟'));
      expect(plan.bottleneck, isNot(contains('降到 15 分钟')));
      expect(plan.bottleneck, contains('理论下界最多降低 10 分钟'));
      expect(plan.bottleneck, contains('按当前菜单重排'));
      expect(plan.bottleneck, contains('从 30 分钟缩短到 20 分钟'));
      expect(plan.bottleneck, contains('可晚 10 分钟再开工'));
    },
  );

  test('Adding one wok cannot lower the bound below the critical path', () {
    final menu = [
      for (final id in ['a', 'b', 'c'])
        _dish(id, const [
          (title: '备菜', minutes: 18, needs: ['cook']),
          (title: '炒制', minutes: 10, needs: ['cook', 'burner', 'wok']),
        ]),
    ];
    final brief = _brief(cooks: 3, burners: 2);
    final plan = planForServing(
      brief,
      menu,
      availableFrom: brief.serveAt.subtract(const Duration(hours: 1)),
    );
    expect(plan.bottleneck, contains('当前最紧的是炒锅'));
    expect(plan.bottleneck, contains('理论下界 48 分钟'));
    expect(plan.bottleneck, contains('降到 38 分钟'));
    expect(plan.bottleneck, contains('理论下界最多降低 10 分钟'));
    expect(plan.bottleneck, isNot(contains('降到 15 分钟')));
    expect(plan.bottleneck, contains('从 48 分钟缩短到 38 分钟'));
  });

  test(
    'Resource advice quantifies actual late minutes saved by one more wok',
    () {
      final menu = [
        for (final id in ['a', 'b', 'c'])
          _dish(id, const [
            (title: '用锅烹调', minutes: 20, needs: ['cook', 'burner', 'wok']),
          ]),
      ];
      final brief = _brief();
      final plan = planForServing(
        brief,
        menu,
        availableFrom: brief.serveAt.subtract(const Duration(minutes: 30)),
      );
      expect(plan.lateMinutes, 30);
      expect(plan.bottleneck, contains('炒锅'));
      expect(plan.bottleneck, contains('按当前菜单重排'));
      expect(plan.bottleneck, contains('提前 20 分钟'));
      expect(plan.bottleneck, contains('从晚 30 分钟变为晚 10 分钟'));
    },
  );

  test(
    'Long dependency chain is reported as a critical path, not a cook shortage',
    () {
      final menu = [
        _dish('chain', const [
          (title: '备菜', minutes: 10, needs: ['cook']),
          (title: '烹制', minutes: 10, needs: ['cook']),
          (title: '装盘', minutes: 10, needs: ['cook']),
        ]),
      ];
      final brief = _brief(cooks: 3, burners: 1);
      final plan = planForServing(
        brief,
        menu,
        availableFrom: brief.serveAt.subtract(const Duration(hours: 1)),
      );
      expect(plan.bottleneck, contains('测试chain'));
      expect(plan.bottleneck, contains('前置链'));
      expect(plan.bottleneck, isNot(contains('当前最紧的是')));
    },
  );
}
