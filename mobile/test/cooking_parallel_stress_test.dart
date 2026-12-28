// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zhiwei_kitchen/cooking_session.dart';
import 'package:zhiwei_kitchen/kitchen_store.dart';
import 'package:zhiwei_kitchen/meal_planner.dart';
import 'package:zhiwei_kitchen/recipe_data.dart';
import 'package:zhiwei_kitchen/serving_plan.dart';
import 'package:zhiwei_kitchen/table_cooking.dart';

const mMs = 60000;

final Map<int, List<Map<String, Object>>> stressResults = {1: [], 2: []};


class _SheetTracker extends NavigatorObserver {
  final List<Route<dynamic>> sheetRoutes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is ModalBottomSheetRoute) sheetRoutes.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    sheetRoutes.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    sheetRoutes.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) sheetRoutes.remove(oldRoute);
    if (newRoute is ModalBottomSheetRoute) sheetRoutes.add(newRoute);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final catalog = readRecipeData(
    File('assets/desktop/recipe_library.json').readAsStringSync(),
    localization: File('assets/desktop/recipe_localizations.json').readAsStringSync(),
  );
  installRecipeData([], published: catalog);

  setUp(() async {
    resetCancelledMealsForTest();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(kitchenDevice, (call) async {
      switch (call.method) {
        case 'write':
          return true;
        case 'setAlarm':
        case 'cancelAlarm':
          return true;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kitchenDevice, null);
    await kitchen.reloadForTest();
  });

  final rice = catalog.firstWhere((d) => d.id == 'htc_cf3dabc066de2aa054');
  final baseStart = DateTime(2026, 12, 28, 12, 0);

  List<List<Dish>> buildTenMenus() {
    final probeBrief = MealBrief(
      scene: '家常', people: 2, count: 4,
      serveAt: baseStart.add(const Duration(hours: 3)),
      request: '', avoid: '', cooks: 2, burners: 1,
      hasWok: true, hasSteamer: true, hasRiceCooker: true,
    );
    final usable = probeBrief.candidates().where((d) =>
        d.id != rice.id &&
        d.kind != '主食' && d.kind != '甜点' &&
        d.steps.fold<int>(0, (s, st) => s + st.minutes) <= 40).toList();
    final rng = math.Random(20261228);
    return [
      for (var i = 0; i < 10; i++)
        () {
          final picked = <Dish>{rice};
          var guard = 0;
          while (picked.length < 4 && guard++ < 300) {
            picked.add(usable[rng.nextInt(usable.length)]);
          }
          return picked.toList();
        }(),
    ];
  }

  final tenMenus = buildTenMenus();

  for (final cooks in [1, 2]) {
    for (var mealIndex = 0; mealIndex < 10; mealIndex++) {
      final menu = tenMenus[mealIndex];
      testWidgets(
        'Parallel stress: cooks=$cooks meal ${mealIndex + 1} (${menu.map((d) => d.name).take(2).join("、")}…)',
        (tester) async {
          tester.view.physicalSize = const Size(412, 915);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final id = 'stress-c$cooks-m$mealIndex';
          final nowMs = baseStart.millisecondsSinceEpoch;
          var simNow = nowMs;
          final brief = MealBrief(
            scene: '家常', people: 2, count: menu.length,
            serveAt: DateTime.fromMillisecondsSinceEpoch(nowMs + 180 * mMs),
            request: '', avoid: '', cooks: cooks, burners: 1,
            hasWok: true, hasSteamer: true, hasRiceCooker: true,
          );

          final graph = buildTableCooking(brief, menu, const {});
          final plan = planTableStartingNow(
            brief, menu, availableFrom: DateTime.fromMillisecondsSinceEpoch(nowMs),
          );
          final resources = tableResources(brief);
          final deps = graph.dependencies;
          final tasks = graph.tasks;
          final byId = {for (final t in tasks) t.id: t};
          final serialMin = tasks.fold<int>(0, (s, t) => s + t.recipe.minutes);

          final data = <String, dynamic>{
            'id': id,
            'scene': brief.scene,
            'people': brief.people,
            'target': brief.serveAt.millisecondsSinceEpoch,
            'request': brief.request,
            'avoid': brief.avoid,
            'cooks': brief.cooks,
            'burners': brief.burners,
            'wok': brief.hasWok,
            'steamer': brief.hasSteamer,
            'rice_cooker': brief.hasRiceCooker,
            'dish_ids': menu.map((d) => d.id).toList(),
            'task_graph': graph.toJson(),
            'preview_windows': encodePreviewWindows(plan.begin, plan.steps),
            'facts': <String, dynamic>{},
            'events': <Object>[],
          };

          // Seed KitchenStore memory with this exact active meal
          await kitchen.put('active_meal', data);

          DateTime clock() => DateTime.fromMillisecondsSinceEpoch(simNow);
          final sheetTracker = _SheetTracker();
          await tester.pumpWidget(
            MaterialApp(
              navigatorObservers: [sheetTracker],
              home: CookingPage(data: data, clock: clock),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();

          var lastKnownFacts = <String, dynamic>{};
          Map<String, dynamic> facts() {
            final am = kitchen.object('active_meal');
            if (am.isNotEmpty && am['id'] == id && am['facts'] is Map) {
              lastKnownFacts = Map<String, dynamic>.from(am['facts'] as Map);
            }
            return lastKnownFacts;
          }

          bool mealCompleted() {
            facts();
            return find.text('开饭啦').evaluate().isNotEmpty ||
                tasks.every((t) => lastKnownFacts[t.id]?['status'] == 'done');
          }

          Set<String> occupiedLanes(Map<String, dynamic> f) => {
            for (final v in f.values)
              if (v is Map && const {'running', 'paused'}.contains(v['status']))
                ...((v['lanes'] as List?) ?? const []).cast<String>(),
          };

          bool canStartReal(DishTask t, Map<String, dynamic> f) =>
              !f.containsKey(t.id) &&
              taskParents(t, deps).every((p) => f[p]?['status'] == 'done') &&
              freeTaskLanes(t, resources, occupiedLanes(f), const []) != null;

          final cpMemo = <String, int>{};
          int cpLen(DishTask t) {
            if (cpMemo.containsKey(t.id)) return cpMemo[t.id]!;
            final kids = [for (final c in tasks) if (taskParents(c, deps).contains(t.id)) c];
            var best = 0;
            for (final k in kids) {
              final v = cpLen(k);
              if (v > best) best = v;
            }
            final dur = canAutoHandoffOnStart(t, graph) ? 0 : t.recipe.minutes;
            return cpMemo[t.id] = dur + best;
          }

          String findText(dynamic el) {
            if (el.widget is Text) return (el.widget as Text).data ?? '';
            String out = '';
            el.visitChildElements((c) {
              final s = findText(c);
              if (s.isNotEmpty) out = s;
            });
            return out;
          }

          String displayedTaskOnSide(int side) {
            final panel = find.byKey(ValueKey('team-side-$side'));
            if (panel.evaluate().isEmpty) return '';
            for (final el in find.descendant(of: panel, matching: find.byType(InkWell)).evaluate()) {
              final k = el.widget.key;
              if (k is ValueKey<String> && k.value.startsWith('live-step-')) {
                return k.value.substring('live-step-'.length);
              }
            }
            return '';
          }

          Future<void> flushUi() async {
            await tester.pump(const Duration(milliseconds: 80));
            await tester.pump(const Duration(seconds: 1));
            await tester.pump(const Duration(milliseconds: 50));
          }

          Future<void> closeAnySheets() async {
            for (var i = 0; i < 10 && sheetTracker.sheetRoutes.isNotEmpty; i++) {
              final r = sheetTracker.sheetRoutes.last;
              if (r.isCurrent || r.isActive) {
                r.navigator?.pop();
              } else {
                sheetTracker.sheetRoutes.remove(r);
              }
              await tester.pump(const Duration(milliseconds: 500));
              await tester.pump();
            }
          }

          Future<bool> selectOnPanel(int side, String taskId) async {
            await closeAnySheets();
            if (displayedTaskOnSide(side) == taskId) return true;
            final chooseBtn = find.byKey(ValueKey('team-choose-$side'));
            if (chooseBtn.evaluate().isEmpty) return false;
            tester.widget<InkWell>(chooseBtn).onTap!();
            await tester.pump(const Duration(milliseconds: 500));
            if (sheetTracker.sheetRoutes.isEmpty) return false;
            final sheetRoute = sheetTracker.sheetRoutes.last;

            final sheetFinder = find.byWidgetPredicate(
              (w) {
                return w is BottomSheet;
              },
            );
            // Find the BottomSheet element belonging to this exact modal route
            Element? sheetEl;
            for (final e in sheetFinder.evaluate()) {
              if (ModalRoute.of(e) == sheetRoute) { sheetEl = e; break; }
            }
            if (sheetEl == null) {
              await closeAnySheets();
              return false;
            }
            final sheetWidgetFinder = find.byWidget(sheetEl.widget);
            final itemKey = ValueKey('choose-step-$taskId');
            final itemInSheet = find.descendant(of: sheetWidgetFinder, matching: find.byKey(itemKey));

            if (itemInSheet.evaluate().isEmpty) {
              final scrollables = find.descendant(of: sheetWidgetFinder, matching: find.byType(Scrollable));
              if (scrollables.evaluate().isNotEmpty) {
                final state = tester.state<ScrollableState>(scrollables.first);
                final pos = state.position;
                pos.jumpTo(0);
                await tester.pump();
                var offset = 0.0;
                while (itemInSheet.evaluate().isEmpty && offset <= pos.maxScrollExtent + 1) {
                  offset += 180.0;
                  pos.jumpTo(math.min(offset, pos.maxScrollExtent));
                  await tester.pump();
                }
              }
            }

            if (itemInSheet.evaluate().isEmpty) {
              await closeAnySheets();
              return false;
            }
            final tileEl = itemInSheet.evaluate().first;
            final tile = tileEl.widget is ListTile
                ? tileEl.widget as ListTile
                : tester.widget<ListTile>(find.ancestor(of: itemInSheet.first, matching: find.byType(ListTile)).first);
            tile.onTap!();
            await tester.pump(const Duration(milliseconds: 600));
            await tester.pump(const Duration(milliseconds: 50));
            return displayedTaskOnSide(side) == taskId;
          }

          Future<bool> actOnPanelTask(int side, DishTask target) async {
            if (displayedTaskOnSide(side) != target.id) {
              final ok = await selectOnPanel(side, target.id);
              if (!ok) return false;
            }
            final btnFinder = find.byKey(ValueKey('team-act-$side'));
            if (btnFinder.evaluate().isEmpty) return false;
            final btn = tester.widget<FilledButton>(btnFinder);
            if (btn.onPressed == null) {
              throw TestFailure('Button disabled for target ${target.id} on side $side');
            }
            final label = findText(tester.element(btnFinder));
            expect(label.contains('提前开始'), isFalse, reason: '不应再出现误导性的提前开始文案');
            btn.onPressed!();
            await flushUi();
            return true;
          }

          var overlapMs = 0;
          var dualHandsMs = 0;
          var riceParallelMs = 0;
          var stuckTurns = 0;
          var guard = 0;
          var finished = false;

          void accumulateOverlap(int fromMs, int toMs) {
            var cur = fromMs;
            while (cur < toMs) {
              final bounds = <int>[toMs];
              for (final v in facts().values) {
                if (v is Map && v['status'] == 'running') {
                  final dl = v['deadline'] as int;
                  if (dl > cur && dl < toMs) bounds.add(dl);
                }
              }
              bounds.sort();
              final nb = bounds.first;
              final f = facts();
              var timers = 0, hands = 0, nonRice = 0, riceTimer = 0;
              f.forEach((k, v) {
                if (v['status'] != 'running') return;
                final t = byId[k];
                if (t == null) return;
                if (needsCook(t.recipe)) {
                  hands++;
                } else {
                  timers++;
                  if (taskDishId(k) == rice.id) riceTimer++;
                }
                if (taskDishId(k) != rice.id) nonRice++;
              });
              if (hands > 0 && timers > 0) overlapMs += (nb - cur);
              if (hands >= 2) dualHandsMs += (nb - cur);
              if (riceTimer > 0 && nonRice > 0) riceParallelMs += (nb - cur);
              cur = nb;
            }
          }

          var lastSig = '';
          var sameSigCount = 0;
          while (guard++ < 2000) {
            facts();
            if (mealCompleted()) {
              finished = true;
              break;
            }
            final f = facts();
            final sig = '$simNow|${jsonEncode(f).hashCode}|${displayedTaskOnSide(1)}|${displayedTaskOnSide(2)}';
            if (sig == lastSig) {
              sameSigCount++;
              if (sameSigCount > 10) {
                final desc = tasks.where((t) => f[t.id]?['status'] != 'done').map((t) =>
                    '${t.id}(${t.dish}·${t.recipe.title}, st=${f[t.id]?['status']}, needs=${t.recipe.needs}, canStart=${canStartReal(t, f)}, parents=${taskParents(t, deps).map((p) => '$p=${f[p]?['status']}').join(',')})').join('\n  ');
                throw TestFailure('NO PROGRESS loop cooks=$cooks meal=${mealIndex + 1} min=${(simNow - nowMs) ~/ mMs}\nUnfinished:/n  $desc');
              }
            } else {
              sameSigCount = 0;
              lastSig = sig;
            }

            // 1. Confirm one due task
            final dueTasks = <DishTask>[
              for (final t in tasks)
                if (f[t.id]?['status'] == 'running' &&
                    (f[t.id]?['deadline'] as int?) != null &&
                    (f[t.id]!['deadline'] as int) <= simNow)
                  t,
            ];
            if (dueTasks.isNotEmpty) {
              final dueTask = dueTasks.first;
              var acted = false;
              for (var s = 1; s <= cooks; s++) {
                if (await selectOnPanel(s, dueTask.id)) {
                  await actOnPanelTask(s, dueTask);
                  acted = true;
                  break;
                }
              }
              if (!acted) {
                final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data ?? '').take(30).join('|');
                throw TestFailure('Due task ${dueTask.id} not selectable cooks=$cooks meal=${mealIndex + 1} texts=[$texts]');
              }
              if (mealCompleted()) { finished = true; break; }
              continue;
            }

            // 2. Start one startable task (critical-path first, cook lanes preferred)
            final f2 = facts();
            final startable = [for (final t in tasks) if (canStartReal(t, f2)) t]
              ..sort((a, b) {
                final ca = cpLen(a), cb = cpLen(b);
                if (ca != cb) return cb.compareTo(ca);
                final an = needsCook(a.recipe) ? 0 : 1, bn = needsCook(b.recipe) ? 0 : 1;
                return an != bn ? an - bn : a.id.compareTo(b.id);
              });

            DishTask? toStart;
            for (final t in startable) {
              if (needsCook(t.recipe)) { toStart = t; break; }
              if (!t.recipe.needs.contains('burner')) { toStart = t; break; }
            }

            if (toStart != null) {
              var started = false;
              final trace = <String>[];
              for (var s = 1; s <= cooks; s++) {
                final occ = occupiedLanes(facts()).contains('备餐人 $s');
                trace.add('side$s cookBusy=$occ');
                if (needsCook(toStart.recipe) && occ) continue;
                final selOk = await selectOnPanel(s, toStart.id);
                trace.add('selOn$s=$selOk(disp=${displayedTaskOnSide(s)})');
                if (selOk) {
                  final btnF = find.byKey(ValueKey('team-act-$s'));
                  final b = tester.widget<FilledButton>(btnF);
                  trace.add('btnOn=$b.onPressed label=${btnF.evaluate().isEmpty ? 'NONE' : findText(tester.element(btnF))}');
                  final ok = await actOnPanelTask(s, toStart);
                  trace.add('actOk=$ok');
                  if (ok) { started = true; break; }
                }
              }
              if (!started) {
                final ff = facts();
                throw TestFailure('Failed to start target ${toStart.id} (${toStart.dish}·${toStart.recipe.title}, needs=${toStart.recipe.needs}) '
                    'at min=${(simNow - nowMs) ~/ mMs} cooks=$cooks meal=${mealIndex + 1}\nTrace: $trace\n'
                    'fact=${ff[toStart.id]}\nOccupied=${occupiedLanes(ff)}');
              }
              continue;
            }

            // 3. Nothing startable & nothing due -> wait until next running deadline
            final deadlines = <int>[
              for (final v in facts().values)
                if (v is Map && v['status'] == 'running' && (v['deadline'] as int) > simNow) v['deadline'] as int,
            ]..sort();
            if (deadlines.isEmpty) {
              final f3 = facts();
              final unfinishedList = [
                for (final t in tasks)
                  if (f3[t.id]?['status'] != 'done')
                    '${t.id}(${t.recipe.title}, st=${f3[t.id]?['status']}, parents=${taskParents(t, deps).map((p) => '$p:${f3[p]?['status']}').join(',')}, needs=${t.recipe.needs})',
              ];
              throw TestFailure('DEADLOCK cooks=$cooks meal=${mealIndex + 1}: $unfinishedList');
            }
            final next = deadlines.first;
            accumulateOverlap(simNow, next);
            simNow = next;
            await tester.pump(const Duration(seconds: 1));
            await tester.pump(const Duration(milliseconds: 60));
          }

          expect(finished, isTrue, reason: 'Meal cooks=$cooks index=$mealIndex did not finish');
          expect(stuckTurns, 0, reason: 'Startable tasks should always start via button');

          await tester.pump(const Duration(seconds: 1));
          await tester.pump();

          final elapsedMin = ((simNow - nowMs) / mMs).ceil();
          stressResults[cooks]!.add({
            'index': mealIndex,
            'names': menu.map((d) => d.name).join('、'),
            'serial': serialMin,
            'plan': plan.minutes,
            'elapsed': elapsedMin,
            'overlapMin': (overlapMs / mMs).round(),
            'dualHandsMin': (dualHandsMs / mMs).round(),
            'riceParallelMin': (riceParallelMs / mMs).round(),
          });
          expect(elapsedMin, lessThan(serialMin), reason: '每顿都必须比纯串行省时');
          expect(riceParallelMs, greaterThan(0), reason: '每顿都应发生电饭煲计时与其他工序并行');
          expect(overlapMs, greaterThan(0), reason: '每顿都应发生计时与人手并行');
          expect(tester.takeException(), isNull);
        },
        timeout: const Timeout(Duration(minutes: 4)),
      );
    }
  }

  tearDownAll(() {
    if (stressResults[1]!.length != 10 || stressResults[2]!.length != 10) return;
    for (final cooks in [1, 2]) {
      final list = [...stressResults[cooks]!]..sort((a, b) => (a['index'] as int).compareTo(b['index'] as int));
      print('================ STRESS SUMMARY cooks=$cooks (burners=1, wok=1, rice_cooker=1) ================');
      var sSerial = 0, sPlan = 0, sElapsed = 0, sOverlap = 0, sDual = 0;
      for (final r in list) {
        final serial = r['serial'] as int, elapsed = r['elapsed'] as int;
        sSerial += serial; sPlan += r['plan'] as int; sElapsed += elapsed;
        sOverlap += r['overlapMin'] as int; sDual += r['dualHandsMin'] as int;
        print('Meal ${(r['index'] as int) + 1}: ${r['names']} | 串行 ${serial}m -> 实跑 ${elapsed}m '
            '(省 ${serial - elapsed}m / ${((serial - elapsed) / serial * 100).toStringAsFixed(1)}%), '
            '排程预测 ${r['plan']}m, 计时+动手重叠 ${r['overlapMin']}m, 两人同时动手 ${r['dualHandsMin']}m');
      }
      print('AVERAGE cooks=$cooks: 串行均值 ${(sSerial / 10).toStringAsFixed(1)}m -> 实跑均值 ${(sElapsed / 10).toStringAsFixed(1)}m '
          '(平均节省 ${((sSerial - sElapsed) / sSerial * 100).toStringAsFixed(1)}%), 排程预测均值 ${(sPlan / 10).toStringAsFixed(1)}m, '
          '平均重叠 ${(sOverlap / 10).toStringAsFixed(1)}m, 平均双人同时动手 ${(sDual / 10).toStringAsFixed(1)}m');
      if (cooks == 1) {
        expect(sDual, 0);
      } else {
        expect(sDual, greaterThan(0));
      }
    }
  });
}
