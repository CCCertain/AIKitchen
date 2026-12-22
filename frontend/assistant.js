'use strict';

let assistantSession;
const assistantDialog = get('meal-assistant');
const assistantForm = get('assistant-form');
const assistantLog = get('assistant-log');

function assistantLine(who, message) {
  assistantLog.append(el('div', { class: 'assistant-message' },
    el('strong', {}, who), el('p', {}, message)));
  assistantLog.scrollTop = assistantLog.scrollHeight;
}

function assistantLane(lane, current = state.current) {
  return current?.cookNames?.[lane.match(/^备餐人 (\d+)$/)?.[1]] || lane;
}

function openMealAssistant() {
  const current = state.current;
  if (!current) return;
  try {
    computeFor('assistantOpen', current, {
      cooking: current.phase === 'cooking',
      cookNames: current.cookNames ?? {},
    });
    assistantSession = { current, controller: new AbortController() };
    assistantForm.reset();
    assistantLog.replaceChildren();
    assistantLine('做饭助手', current.phase === 'cooking'
      ? '可以问我还剩多久、查看某道工序，或调整正在进行的计时。'
      : '可以让我换菜、调整下厨人数，或预演增加厨具后的开饭时间。');
    get('assistant-send').disabled = false;
    get('assistant-status').textContent = '';
    assistantDialog.showModal();
  } catch (error) {
    notify(error.message);
  }
}

assistantDialog.addEventListener('close', () => {
  assistantSession?.controller.abort();
  assistantSession = undefined;
});

function activeAssistant() {
  const session = assistantSession;
  if (!assistantDialog.open || !session || session.current !== state.current) {
    throw new Error('这餐的助手已关闭。');
  }
  return session;
}

// Dart's shared MealAssistantAgent requests model turns through this adapter.
window.webAssistantTurn = async (body) => {
  const { controller } = activeAssistant();
  const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(25000)]);
  const payload = JSON.parse(body);
  const encoder = new TextEncoder();
  for (const message of payload.messages) {
    if (message.role === 'tool' && message.content.length > 4000) {
      const result = JSON.parse(message.content);
      message.content = JSON.stringify({ ok: result.ok, message: result.message });
    }
  }
  let request = JSON.stringify(payload);
  while (encoder.encode(request).length > 24000) {
    const next = payload.messages.findIndex((entry, index) => index > 0 && entry.role === 'user');
    if (next < 0) break;
    payload.messages.splice(0, next);
    request = JSON.stringify(payload);
  }
  const result = await json('/demo/assistant/turn', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: request,
    signal,
  });
  activeAssistant();
  return JSON.stringify(result);
};

function assistantForecast(current, result, now = Date.now()) {
  return {
    ready_at: time(result.ready),
    late_minutes: Math.max(0, Math.ceil((result.ready - current.brief.target) / minutesMs)),
    remaining_minutes: Math.max(0, Math.ceil((result.ready - now) / minutesMs)),
    freshness: result.notes,
  };
}

function assistantStartedDishes(current, result) {
  return current.ids.filter((id) => {
    const name = catalogById.get(id)?.name;
    return result.tasks.some((task) => current.facts[task.id] &&
      (task.dishIds?.includes(id) || task.id.startsWith(id + '-') || task.dish === name));
  });
}

window.webAssistantCookingSnapshot = () => {
  const { current } = activeAssistant();
  const now = Date.now();
  const result = computeFor('live', current, { now });
  const tasks = result.tasks.map((task) => {
    const fact = current.facts[task.id];
    return {
      task_id: task.id,
      title: stepTitle(task),
      status: fact?.status ?? 'pending',
      ready: task.canStart,
      plan_start: time(task.start),
      plan_end: time(task.end),
      lanes: (fact?.lanes ?? task.lanes).map((lane) => assistantLane(lane, current)),
      ...(fact && fact.status !== 'done' ? { remaining_seconds: Math.ceil(secondsRemaining(fact, now) / 1000) } : {}),
    };
  });
  const active = tasks.filter((task) => ['running', 'paused'].includes(task.status));
  const ready = tasks.filter((task) => task.ready && task.status === 'pending');
  const upcoming = [...active, ...ready].slice(0, 4);
  const forecast = assistantForecast(current, result, now);
  return JSON.stringify({
    ...forecast,
    now: new Date(now).toISOString(),
    target_at: new Date(current.brief.target).toISOString(),
    progress: {
      total: tasks.length,
      ...Object.fromEntries(['done', 'running', 'paused', 'pending'].map((status) =>
        [status, tasks.filter((task) => task.status === status).length])),
    },
    next_task: upcoming[0] ?? tasks.find((task) => task.status === 'pending'),
    current_tasks: upcoming.map((task) => ({
      ...task,
      instructions: result.tasks.find((row) => row.id === task.task_id)?.instructions?.slice(0, 3) ?? [],
    })),
    tasks: [...upcoming, ...tasks.filter((task) => !upcoming.includes(task))].slice(0, 24),
    started_dish_ids: assistantStartedDishes(current, result),
    forecast,
  });
};

function adjustLiveMeal(current, name, args, result, now) {
  const next = { ...current, brief: { ...current.brief }, ids: [...current.ids] };
  if (name === 'replace_dish' || name === 'remove_dish' || name === 'add_dish') {
    // The shared Dart workspace has checked menu, lock, prep and budget rules.
    if (name === 'add_dish') next.ids.push(args.dish_id);
    else if (name === 'remove_dish') next.ids = next.ids.filter((id) => id !== args.dish_id);
    else next.ids[next.ids.indexOf(args.dish_id)] = args.replacement_id;
    next.brief.count = next.ids.length;
    delete next.graph;
    const scheduled = computeFor('plan', next, { now, suggest: false });
    next.graph = scheduled.graph;
    const unchanged = Object.keys(current.facts).every((id) => {
      const original = result.tasks.find((task) => task.id === id);
      const revised = scheduled.tasks.find((task) => task.id === id);
      return original && revised && original.dish === revised.dish &&
        original.title === revised.title &&
        JSON.stringify(original.dependencies) === JSON.stringify(revised.dependencies) &&
        JSON.stringify(original.dishIds) === JSON.stringify(revised.dishIds) &&
        JSON.stringify(original.batchPortions) === JSON.stringify(revised.batchPortions);
    });
    if (!unchanged) throw new Error('这次换菜会影响已经开始或完成的工序，已保留当前菜单。');
  } else if (name === 'sync_cook_names') {
    next.cookNames = args.cook_names;
  } else if (['adjust_resources', 'shift_serve_at', 'preview_change'].includes(name)) {
    const minutes = name === 'shift_serve_at' ? args.minutes : args.delay_minutes ?? 0;
    if (!Number.isInteger(minutes) || Math.abs(minutes) > 480) throw new Error('开饭时间调整超出范围。');
    if (minutes) {
      next.brief.target += minutes * minutesMs;
      if (next.brief.target < now) throw new Error('开饭时间需晚于当前时间。');
    }
    if (args.cooks != null) {
      if (!Number.isInteger(args.cooks) || args.cooks < 1 || args.cooks > 8) throw new Error('下厨人数须为 1–8。');
      const occupied = Object.values(current.facts).filter((fact) => ['paused', 'running'].includes(fact.status));
      if (occupied.some((fact) => fact.lanes.some((lane) => Number(lane.match(/^备餐人 (\d+)$/)?.[1]) > args.cooks))) {
        throw new Error('有厨师仍在处理工序，请先确认相应工序完成。');
      }
      next.brief.cooks = args.cooks;
    }
  } else {
    throw new Error('该操作当前不可用。');
  }
  const recomputed = computeFor('live', next, { now });
  const after = assistantForecast(next, recomputed, now);
  if (name === 'preview_change') {
    return { ok: true, message: '已预演调整，当前做饭进度保留。',
      data: { before: assistantForecast(current, result, now), after } };
  }
  Object.assign(current, next);
  drawExecution();
  persist();
  return { ok: true, message: '已更新本餐安排。', data: after };
}

window.webAssistantCookingTool = (name, input) => {
  try {
    const { current } = activeAssistant();
    const args = JSON.parse(input);
    const operations = {
      start_step: 'start', pause_step: 'pause', resume_step: 'resume',
      complete_step: 'done', extend_step: 'retime',
    };
    const operation = operations[name];
    const now = Date.now();
    const result = computeFor('live', current, { now });
    if (!operation) return JSON.stringify(adjustLiveMeal(current, name, args, result, now));
    const id = args.task_id;
    const fact = current.facts[id];
    const task = result.tasks.find((row) => row.id === id);
    const allowed = task && (
      operation === 'start' ? task.canStart && !fact :
      operation === 'pause' ? fact?.status === 'running' :
      operation === 'resume' ? fact?.status === 'paused' :
      ['running', 'paused'].includes(fact?.status)
    );
    if (!allowed) throw new Error('工序状态已变化，当前无法执行该操作。');
    const minutes = args.minutes ?? 5;
    if (operation === 'retime' && (!Number.isInteger(minutes) || minutes < 1 || minutes > 120)) {
      throw new Error('延长时间须为 1–120 分钟。');
    }
    const seconds = operation === 'retime' ? Math.ceil(secondsRemaining(fact, now) / 1000) + minutes * 60 : undefined;
    const message = taskAction(id, operation, seconds);
    if (!message) throw new Error('工序操作未完成。');
    return JSON.stringify({ ok: true, message, data: { task_id: id, title: task.title } });
  } catch (error) {
    return JSON.stringify({ ok: false, message: error.message });
  }
};

assistantForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  const field = assistantForm.elements.message;
  const send = get('assistant-send');
  if (!field.value.trim() || send.disabled) return;
  const session = activeAssistant();
  const input = field.value.trim();
  field.value = '';
  assistantLine('你', input);
  send.disabled = true;
  get('assistant-status').textContent = '正在处理…';
  try {
    const reply = JSON.parse(await window.kitchenAssistantAsk(input));
    if (assistantSession !== session) return;
    if (reply.error) throw new Error(reply.error);
    if (reply.changed && session.current.phase === 'review') {
      const current = session.current;
      const next = {
        ...current, ids: reply.ids, cookNames: reply.cookNames,
        brief: { ...current.brief, ...reply.brief },
      };
      if (current.ids.join() !== next.ids.join()) {
        next.source = '做饭助手调整';
        next.reason = undefined;
        next.evidence = current.evidence?.filter((item) => next.ids.includes(item.recipe_id));
      }
      plan = computeFor('plan', next);
      Object.assign(current, next);
      renderCurrent();
      persist();
    }
    assistantLine('做饭助手', reply.reply || '已处理你的请求。');
  } catch (error) {
    if (assistantSession === session) {
      assistantLine('做饭助手', error.message + ' 可以继续使用本机排程和计时。');
      const current = session.current;
      computeFor('assistantOpen', current, {
        cooking: current.phase === 'cooking', cookNames: current.cookNames ?? {},
      });
    }
  } finally {
    if (assistantSession === session) {
      send.disabled = false;
      get('assistant-status').textContent = '';
    }
  }
});
