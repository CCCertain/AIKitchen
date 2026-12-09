import 'package:flutter_test/flutter_test.dart';
import 'package:zhiwei_kitchen/cooking_attention.dart';

CookingAttentionTask step(
  String id, {
  int start = 100,
  bool heat = false,
  bool ready = false,
  List<String> parents = const [],
}) => (id: id, start: start, parents: parents, ready: ready, watchedHeat: heat);

void main() {
  test('highlights one timer and advances only after manual confirmation', () {
    final tasks = [
      step('rice'),
      step('wok', heat: true),
      step('plate', start: 300, parents: ['wok']),
    ];
    final facts = <String, dynamic>{
      'rice': {'status': 'running', 'deadline': 150},
      'wok': {'status': 'running', 'deadline': 180},
    };
    expect(nextCookingCue(tasks, facts, 200), (
      id: 'wok',
      action: CookingAction.check,
      otherChecks: 1,
    ));
    expect(facts['wok']['status'], 'running');
    facts['wok'] = {'status': 'done', 'end': 220};
    expect(nextCookingCue(tasks, facts, 220), (
      id: 'rice',
      action: CookingAction.check,
      otherChecks: 0,
    ));
    facts['rice'] = {'status': 'done', 'end': 230};
    expect(nextCookingCue(tasks, facts, 230), isNull);
    tasks[2] = step('plate', start: 300, ready: true, parents: ['wok']);
    expect(nextCookingCue(tasks, facts, 230), (
      id: 'plate',
      action: CookingAction.start,
      otherChecks: 0,
    ));
  });

  test('uses deadline then planned order inside the same check priority', () {
    final tasks = [step('a', start: 2), step('b', start: 1), step('c')];
    final facts = <String, dynamic>{
      'a': {'status': 'running', 'deadline': 150},
      'b': {'status': 'running', 'deadline': 150},
      'c': {'status': 'running', 'deadline': 160},
    };
    expect(nextCookingCue(tasks, facts, 200)?.id, 'b');
  });

  test(
    'prefers a timely newly unlocked step and respects far-future starts',
    () {
      final facts = <String, dynamic>{
        'prep': {'status': 'done', 'end': 90},
        'rice': {'status': 'running', 'deadline': 3000},
      };
      final tasks = [
        step('rice'),
        step('earliest', ready: true),
        step('unlocked', start: 140, ready: true, parents: ['prep']),
      ];
      expect(nextCookingCue(tasks, facts, 100)?.id, 'unlocked');
      expect(
        nextCookingCue(
          [tasks.first, step('later', start: 120000, ready: true)],
          facts,
          100,
        ),
        (id: 'rice', action: CookingAction.watch, otherChecks: 0),
      );
    },
  );
}
