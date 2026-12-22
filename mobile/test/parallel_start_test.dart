import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';

DishTask _task(String id, {List<String> needs = const ['cook']}) => (
  id: id,
  dish: id,
  previous: null,
  recipe: (title: '做$id', minutes: 10, needs: needs),
  servingWindow: null,
  advancePrep: false,
);

void main() {
  test('shared single wok limits parallel starts even with two cooks', () {
    final resources = {
      'cook': ['备餐人 1', '备餐人 2'],
      'burner': ['灶口 1', '灶口 2'],
      'wok': ['炒锅'],
    };
    final tasks = [
      for (final id in ['a', 'b', 'c'])
        _task(id, needs: ['cook', 'burner', 'wok']),
    ];
    final starts = parallelStartLanes(tasks, resources, {});
    expect(starts.keys, ['a']);
    expect(starts['a'], containsAll(['灶口 1', '炒锅']));
  });

  test('prep and one wok task start together on different cooks', () {
    final resources = {
      'cook': ['备餐人 1', '备餐人 2'],
      'burner': ['灶口 1', '灶口 2'],
      'wok': ['炒锅'],
    };
    final tasks = [
      _task('prep'),
      _task('stir', needs: ['cook', 'burner', 'wok']),
      _task('stir2', needs: ['cook', 'burner', 'wok']),
    ];
    final starts = parallelStartLanes(
      tasks,
      resources,
      {},
      preferred: {
        for (final task in tasks) task.id: ['备餐人 1'],
      },
    );
    expect(starts.keys.toSet(), {'prep', 'stir'});
    final lanes = starts.values.expand((value) => value).toList();
    expect(lanes.toSet().length, lanes.length);
  });

  test('three cooks receive three independent ready tasks', () {
    final resources = {
      'cook': ['备餐人 1', '备餐人 2', '备餐人 3'],
    };
    final tasks = [for (final id in ['a', 'b', 'c']) _task(id)];
    final starts = parallelStartLanes(tasks, resources, {});
    expect(starts.keys.toSet(), {'a', 'b', 'c'});
    expect(starts.values.map((lanes) => lanes.single).toSet(), {
      '备餐人 1',
      '备餐人 2',
      '备餐人 3',
    });
  });
}