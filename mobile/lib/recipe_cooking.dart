import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'kitchen_editing.dart';
import 'kitchen_store.dart';
import 'meal_planner.dart';
import 'recipe_cooking_steps.dart';
import 'recipe_step_visual.dart';
import 'step_title_formatter.dart';

const _sessions = 'recipe_cooking';

Map<String, dynamic>? recipeCookingDraft(String dishId) =>
    kitchen.rows(_sessions).where((row) => row['id'] == dishId).firstOrNull;

Future<void> openRecipeCooking(
  BuildContext context,
  Dish dish,
  num people,
) async {
  await kitchen.load();
  if (!context.mounted) return;
  final saved = recipeCookingDraft(dish.id);
  final sourcePeople = dish.profile == null
      ? 4
      : dish.profile!.servings ?? kitchen.recipePortionBases[dish.id];
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RecipeCookingPage(
        dish: dish,
        people: saved?['people'] as num? ?? people,
        sourcePeople: saved == null
            ? sourcePeople
            : saved['source_people'] as int?,
        draft: saved,
      ),
    ),
  );
}

String recipeTimerClock(int seconds) {
  String pad(int value) => value.toString().padLeft(2, '0');
  final hours = seconds ~/ 3600;
  final minutes = (seconds ~/ 60) % 60;
  return '${hours == 0 ? '' : '${pad(hours)}:'}${pad(minutes)}:${pad(seconds % 60)}';
}

Future<int?> showRecipeTimerDuration(
  BuildContext context, {
  int? initialSeconds,
  String title = '自定计时',
  String confirm = '开始计时',
}) => showDialog<int>(
  context: context,
  builder: (_) => _SetRecipeTimer(initialSeconds, title, confirm),
);

class _Reminder {
  const _Reminder(this.title, {required this.deadline, required this.pausedMs});

  static _Reminder? read(Object? data) => switch (data) {
    {
      'title': final String title,
      'deadline': final int? deadline,
      'paused': final int? paused,
    }
        when deadline != null || (paused != null && paused > 0) =>
      _Reminder(title, deadline: deadline, pausedMs: paused),
    _ => null,
  };

  final String title;
  final int? deadline;
  final int? pausedMs;

  int remainingAt(int now) {
    final milliseconds = deadline == null ? pausedMs! : deadline! - now;
    return milliseconds > 0 ? milliseconds : 0;
  }

  Map<String, Object?> get json => {
    'title': title,
    'deadline': deadline,
    'paused': pausedMs,
  };
}

class RecipeCookingPage extends StatefulWidget {
  const RecipeCookingPage({
    super.key,
    required this.dish,
    required this.people,
    required this.sourcePeople,
    this.draft,
    this.clock = DateTime.now,
  });

  final Dish dish;
  final num people;
  final int? sourcePeople;
  final Map<String, dynamic>? draft;
  final DateTime Function() clock;

  @override
  State<RecipeCookingPage> createState() => _RecipeCookingPageState();
}

class _RecipeCookingPageState extends State<RecipeCookingPage> {
  late final _steps = recipeCookingSteps(
    widget.dish,
    widget.people,
    widget.sourcePeople,
  );
  late int _index = _initialStepIndex();

  int _initialStepIndex() {
    final savedIndex = widget.draft?['step'];
    if (savedIndex is! int || savedIndex < 0) return 0;
    final index = widget.draft?['step_format'] == 'source_direction'
        ? savedIndex
        : migrateRecipeCookingIndex(widget.dish, savedIndex);
    return index < _steps.length ? index : 0;
  }

  late _Reminder? _reminder = _Reminder.read(widget.draft?['timer']);
  late int _now = widget.clock().millisecondsSinceEpoch;
  Timer? _pulse;
  bool _saving = false;
  bool? _exact;

  String get _alarmKey => 'single-recipe:${widget.dish.id}';

  @override
  void initState() {
    super.initState();
    _pulse = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_reminder?.deadline case final int deadline when _now < deadline) {
        setState(() => _now = widget.clock().millisecondsSinceEpoch);
      }
    });
  }

  @override
  void dispose() {
    _pulse?.cancel();
    super.dispose();
  }

  void _toast(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _notification(String method) async {
    try {
      await kitchenDevice.invokeMethod<void>(method);
    } on MissingPluginException {
      // Android provides this bridge.
    } on PlatformException {
      _toast('暂时打不开系统提醒设置。');
    }
  }

  Future<void> _syncAlarm(_Reminder? timer) async {
    try {
      if (timer?.deadline == null) {
        await kitchenDevice.invokeMethod<void>('cancelAlarm', {
          'key': _alarmKey,
        });
        return;
      }
      final exact = await kitchenDevice.invokeMethod<bool>('setAlarm', {
        'key': _alarmKey,
        'title': '${widget.dish.name} · ${timer!.title}',
        'when': timer.deadline,
      });
      if (mounted) setState(() => _exact = exact);
    } on MissingPluginException {
      // An in-app countdown also works without platform notifications.
    } on PlatformException {
      _toast('系统提醒设置失败，页面上的倒计时仍可使用。');
    }
  }

  Future<void> _update(
    int index,
    _Reminder? timer, {
    bool alarm = false,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await kitchen.upsert(_sessions, {
        'id': widget.dish.id,
        'people': widget.people,
        'source_people': widget.sourcePeople,
        'step': index,
        'step_format': 'source_direction',
        'timer': timer?.json,
      });
      if (mounted) {
        setState(() {
          _index = index;
          _reminder = timer;
          _now = widget.clock().millisecondsSinceEpoch;
        });
      }
      if (alarm) await _syncAlarm(timer);
    } on PlatformException {
      _toast('进度未能保存，请再试一次。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _beginTimer(RecipeCookingStep step, int? seconds) async {
    seconds ??= await showRecipeTimerDuration(context);
    if (seconds == null || !mounted) return;
    final end = widget.clock().millisecondsSinceEpoch + seconds * 1000;
    await _update(
      _index,
      _Reminder(step.title, deadline: end, pausedMs: null),
      alarm: true,
    );
  }

  Future<void> _pauseOrResume(_Reminder timer) async {
    final now = widget.clock().millisecondsSinceEpoch;
    final remaining = timer.remainingAt(now);
    if (remaining == 0) return;
    final next = timer.deadline == null
        ? _Reminder(timer.title, deadline: now + remaining, pausedMs: null)
        : _Reminder(timer.title, deadline: null, pausedMs: remaining);
    await _update(_index, next, alarm: true);
  }

  Future<void> _finish({bool discard = false}) async {
    if (_saving) return;
    final hasTimer =
        (_reminder?.remainingAt(widget.clock().millisecondsSinceEpoch) ?? 0) >
        0;
    if (discard || hasTimer) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(discard ? '放弃本次跟做？' : '完成这道菜并结束计时？'),
          content: discard ? const Text('当前进度和计时会清除。') : null,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('再看看'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(discard ? '放弃跟做' : '确认完成'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await kitchen.remove(_sessions, widget.dish.id);
      if (_reminder != null) await _syncAlarm(null);
      if (mounted) Navigator.pop(context);
    } on PlatformException {
      _toast('进度未能清除，请再试一次。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _timerPanel(RecipeCookingStep step) {
    final reminder = _reminder;
    final theme = Theme.of(context);
    if (reminder == null) {
      final preset = step.reminderSeconds;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (preset != null)
            Text(
              step.reminderStart ?? '按原谱开始操作后再启动。时间到了，先检查实际状态。',
              style: theme.textTheme.bodySmall,
            ),
          Wrap(
            spacing: 8,
            children: [
              if (preset != null)
                FilledButton.icon(
                  onPressed: _saving ? null : () => _beginTimer(step, preset),
                  icon: const Icon(Icons.timer_outlined),
                  label: Text('开始计时 ${recipeTimerClock(preset)}'),
                ),
              OutlinedButton(
                onPressed: _saving ? null : () => _beginTimer(step, null),
                child: const Text('自定计时'),
              ),
            ],
          ),
        ],
      );
    }
    final seconds = (reminder.remainingAt(_now) + 999) ~/ 1000;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reminder.title, style: theme.textTheme.titleSmall),
            Text(
              recipeTimerClock(seconds),
              key: const Key('single-recipe-countdown'),
              style: theme.textTheme.headlineMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (seconds == 0)
              const Text('时间到了，请检查实际状态。')
            else if (reminder.deadline == null)
              const Text('计时已暂停。'),
            Wrap(
              spacing: 6,
              children: [
                if (seconds > 0)
                  TextButton(
                    onPressed: _saving ? null : () => _pauseOrResume(reminder),
                    child: Text(reminder.deadline == null ? '继续计时' : '暂停计时'),
                  ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _update(_index, null, alarm: true),
                  child: Text(seconds == 0 ? '清除提醒' : '取消计时'),
                ),
                if (seconds > 0 && reminder.deadline != null)
                  TextButton(
                    onPressed: () => _notification('notificationPermission'),
                    child: const Text('系统提醒设置'),
                  ),
                if (_exact == false && seconds > 0 && reminder.deadline != null)
                  TextButton(
                    onPressed: () => _notification('exactAlarmSettings'),
                    child: const Text('开启准时提醒'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final step = _steps.elementAtOrNull(_index);
    if (step == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.dish.name)),
        body: const Center(child: Text('这道菜暂时没有可跟做的步骤。')),
      );
    }
    final last = _index == _steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.dish.name),
        actions: [
          PopupMenuButton<String>(
            tooltip: '跟做选项',
            enabled: !_saving,
            onSelected: (_) => _finish(discard: true),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'discard', child: Text('放弃本次跟做')),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          spacing: 10,
          children: [
            if (_index > 0)
              OutlinedButton(
                onPressed: _saving
                    ? null
                    : () => _update(_index - 1, _reminder),
                child: const Text('上一步'),
              ),
            Expanded(
              child: FilledButton(
                onPressed: _saving
                    ? null
                    : last
                    ? () => _finish()
                    : () => _update(_index + 1, _reminder),
                child: Text(last ? '完成这道菜' : '这步完成，下一步'),
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        children: [
          Text(
            '${recipeQuantity(widget.people.toDouble(), '人份')} · 第 ${_index + 1} / ${_steps.length} 步',
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: (_index + 1) / _steps.length),
          const SizedBox(height: 18),
          Text(
            formatStepTitle(step.title),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            step.originalOnly ? '中文操作提示\n${step.detail}' : step.detail,
            style: theme.textTheme.bodyLarge,
          ),
          if (step.original case final String original)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('查看英文步骤原文'),
              children: [
                Align(alignment: Alignment.centerLeft, child: Text(original)),
              ],
            ),
          const SizedBox(height: 12),
          _timerPanel(step),
          const SizedBox(height: 12),
          if (step.image case final int frame) ...[
            RecipeImage(widget.dish.id, frame),
            Text('制作示意图', style: theme.textTheme.labelSmall),
          ] else if (!isPublishedRecipe(widget.dish.id))
            RecipeStepVisual(action: step.action),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('查看食材和调料用量'),
            children: [
              for (final amount in recipeCookingAmounts(widget.dish))
                _amountRow(amount),
            ],
          ),
        ],
      ),
    );
  }

  Widget _amountRow(RecipeAmount amount) {
    final scaled = amount.scaled(widget.people, widget.sourcePeople);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(scaled == null ? amount.displayRaw : amount.displayName),
      trailing: scaled == null ? null : Text(scaled),
    );
  }
}

class _SetRecipeTimer extends StatefulWidget {
  const _SetRecipeTimer(this.initialSeconds, this.title, this.confirm);

  final int? initialSeconds;
  final String title;
  final String confirm;

  @override
  State<_SetRecipeTimer> createState() => _SetRecipeTimerState();
}

class _SetRecipeTimerState extends State<_SetRecipeTimer> {
  late final _minutes = TextEditingController(
    text: widget.initialSeconds == null
        ? null
        : '${widget.initialSeconds! ~/ 60}',
  );
  late final _seconds = TextEditingController(
    text: widget.initialSeconds == null
        ? null
        : '${widget.initialSeconds! % 60}',
  );
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  int get _total =>
      (int.tryParse(_minutes.text) ?? 0) * 60 +
      (int.tryParse(_seconds.text) ?? 0);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _minutes,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            cursorHeight: kitchenCaretHeight(context),
            decoration: const InputDecoration(labelText: '分钟'),
            validator: (_) =>
                _total < 1 || _total > 43200 ? '请填 1 秒到 12 小时。' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _seconds,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            cursorHeight: kitchenCaretHeight(context),
            decoration: const InputDecoration(labelText: '秒'),
            validator: (value) =>
                (int.tryParse(value ?? '') ?? 0) > 59 ? '秒数请填 0 到 59。' : null,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) Navigator.pop(context, _total);
        },
        child: Text(widget.confirm),
      ),
    ],
  );
}
