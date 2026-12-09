'use strict';

const get = (id) => document.getElementById(id);
const form = get('meal-form');
const controls = form.elements;
const pages = ['home', 'planner', 'library', 'design', 'calendar', 'journal', 'profile', 'kitchen', 'history'];
const numberFields = ['people', 'count', 'budget', 'cooks', 'burners'];
const checkFields = ['wok', 'rice', 'steamer', 'oven', 'microwave'];
const stateKey = 'zhiwei-desktop-workspace';
const workspace = localStorage.getItem(stateKey) || crypto.randomUUID();
localStorage.setItem(stateKey, workspace);
const workspaceHeaders = { 'X-Kitchen-Workspace': workspace };
const clockFormat = new Intl.DateTimeFormat('zh-CN', { hour: '2-digit', minute: '2-digit', hour12: false });
const currency = new Intl.NumberFormat('zh-CN', { style: 'currency', currency: 'CNY', maximumFractionDigits: 2 });
let catalog = [];
let catalogById = new Map();
let selected = new Set();
let state = { current: null, history: [], favorites: [], lessLiked: [], recentMenus: [], calendar: {}, profile: {}, guides: {}, posts: [] };
let revision = 0;
let saved = Promise.resolve();
let plan;
let live;
let liveSequence;
let focusedCookingTask = '';
let modelAvailable = false;
let canGenerate = false;
let page = 'home';
let recipeFilter = '全部';
let guideId;
let scheduledMeal;
let photoOnly = false;
let libraryLimit = 24;
let noticeTimer;
let editingTimer;
let planToolQuantities = {};

const time = (ms) => clockFormat.format(ms);
const minutesMs = 60_000;
const money = (cents) => currency.format(cents / 100);
const elements = {
  create(tag, props, ...children) {
    const result = document.createElement(tag);
    for (const [key, value] of Object.entries(props || {})) {
      if (key === 'class') result.className = value;
      else if (key === 'click') result.addEventListener('click', value);
      else if (value != null) result.setAttribute(key, value);
    }
    result.append(...children.filter((item) => item != null));
    return result;
  },
};
const el = elements.create;
const button = (text, click, className = 'secondary', props = {}) =>
  el('button', { type: 'button', class: className, click, ...props }, text);

function notify(text) {
  const notice = get('notice');
  notice.textContent = text;
  notice.hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { notice.hidden = true; }, 5500);
}

function compute(method, data = {}) {
  const value = JSON.parse(window.kitchenPlanner(method, JSON.stringify(data)));
  if (value.error) throw new Error(value.error);
  return value;
}

function computeFor(method, current, extra = {}) {
  return compute(method, {
    brief: current.brief,
    menu: current.ids,
    facts: current.facts,
    prepared: current.prepared ?? [],
    tableGuide: current.tableGuide === true,
    graphVersion: current.graphVersion,
    graph: current.graph,
    durations: current.durations,
    suggest: current.phase !== 'cooking',
    now: Date.now(),
    ...extra,
  });
}

async function json(url, options) {
  const response = await fetch(url, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || '请求失败，请稍后重试。');
  return result;
}

function persist() {
  const snapshot = structuredClone(state);
  saved = saved.catch(() => {}).then(async () => {
    const result = await json('/web/workspace', {
      method: 'PUT',
      headers: { ...workspaceHeaders, 'Content-Type': 'application/json' },
      body: JSON.stringify({ state: snapshot, revision }),
    });
    revision = result.revision;
  });
  saved.catch((error) => notify('保存失败。' + error.message));
}

function showPage(next, scroll = true) {
  page = next;
  for (const name of pages) get(name + '-page').hidden = name !== next;
  for (const tab of document.querySelectorAll('[data-page]')) {
    if (tab.dataset.page === next) tab.setAttribute('aria-current', 'page');
    else tab.removeAttribute('aria-current');
  }

  if (next === 'home') renderHome();
  if (next === 'library') renderLibrary({ motion: true });
  if (next === 'history') renderHistory();
  if (next === 'design') renderDesign();
  if (next === 'calendar') renderCalendar();
  if (next === 'journal') renderJournal();
  if (next === 'profile') renderProfile();
  if (next === 'kitchen') renderKitchen();
  if (next === 'planner' && state.current?.phase === 'cooking') drawExecution();
  if (scroll) window.scrollTo({ top: 0, behavior: 'instant' });
}

function dateInput(date) {
  const local = new Date(date.getTime() - date.getTimezoneOffset() * minutesMs);
  return local.toISOString().slice(0, 16);
}

function defaults() {
  return { people: '', count: '', budget: 80, scene: '家常', cooks: 1, burners: 1,
    request: '', avoid: '', inventory: '', wok: true, rice: true, steamer: false,
    oven: false, microwave: false, ...state.profile,
    target: Date.now() + 75 * minutesMs, locked: [] };
}

function fill(brief) {
  for (const name of [...numberFields, 'scene', 'request', 'avoid', 'inventory']) {
    controls[name].value = brief[name];
  }
  for (const name of checkFields) controls[name].checked = brief[name];
  planToolQuantities = brief.toolQuantities ?? {};
  renderKitchenSummary();
  controls.target.value = dateInput(new Date(brief.target));
  selected = new Set(brief.locked);
  renderSelected();
}

function readForm() {
  const request = controls.request.value.trim();
  const counts = { 一: 1, 两: 2, 二: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9, 十: 10 };
  const readNumber = (match) => match ? (counts[match[1]] ?? Number(match[1])) : 0;
  const describedPeople = readNumber(request.match(/(\d{1,2}|[一两二三四五六七八九十])\s*(?:个?人|口|位)/));
  const describedDishes = readNumber(request.match(/(\d{1,2}|[一两二三四五六七八九十])\s*道/));
  const people = Number(controls.people.value) || (describedPeople >= 1 && describedPeople <= 16 ? describedPeople : 3);
  const explicitCount = Number(controls.count.value) || describedDishes;
  const suggested = controls.scene.value === '正式招待' ? Math.min(8, people + 2) : Math.min(8, people + 1);
  const named = canGenerate && request ? compute('named', { request }) : [];
  const locked = [...new Set([...selected, ...named])];
  return {
    ...Object.fromEntries(numberFields.map((name) => [name, Number(controls[name].value)])),
    ...Object.fromEntries(checkFields.map((name) => [name, controls[name].checked])),
    toolQuantities: currentToolQuantities(),
    people, count: explicitCount || Math.max(locked.length, suggested),
    autoCount: explicitCount === 0,
    taste: state.profile.taste || '',
    favorites: state.favorites,
    lessLiked: state.lessLiked,
    history: /(不知道|吃什么|没想好|推荐给我)/.test(request) ? cookingHistory() : {},
    completedCounts: cookingHistory(),
    recent: state.recentMenus.flat(),
    ...Object.fromEntries(['scene', 'request', 'avoid', 'inventory'].map((name) => [name, controls[name].value.trim()])),
    target: new Date(controls.target.value).getTime(),
    locked,
  };
}

function renderSelected() {
  get('locked').replaceChildren(...[...selected].map((id) =>
    el('span', { class: 'chip' }, catalogById.get(id)?.name || id,
      button('×', () => { selected.delete(id); renderSelected(); }, '', {
        'aria-label': '移除' + (catalogById.get(id)?.name || id),
      }))));
}

function updateLibrarySelection() {
  get('selection').hidden = !selected.size;
  get('selected-count').textContent = '已选 ' + selected.size + ' 道';
  get('selected-names').textContent = [...selected].map((id) => catalogById.get(id)?.name ?? id).join('、');
}

function toggleDish(dish, control) {
  if (selected.has(dish.id)) selected.delete(dish.id);
  else if (selected.size < 8) selected.add(dish.id);
  else return notify('一桌最多先安排 8 道菜。');
  const picked = selected.has(dish.id);
  control.setAttribute('aria-pressed', String(picked));
  control.querySelector('.recipe-pick-label').textContent = picked ? '已选 · 移除' : '选入本餐';
  renderSelected();
  updateLibrarySelection();
}

function photo(dish, className = '') {
  if (!dish?.image) return null;
  return el('img', { src: '/assets/' + dish.image, alt: dish.name, loading: 'lazy', class: className });
}

let wheelDishes = [];
let wheelTurn = 0;

function turnRecipeWheel(direction = 0) {
  if (!wheelDishes.length) return;
  wheelTurn += direction;
  const count = wheelDishes.length;
  const index = (wheelTurn % count + count) % count;
  const dish = wheelDishes[index];
  const wheel = get('recipe-wheel');
  const plate = get('wheel-dish');
  wheel.hidden = false;
  plate.style.setProperty('--photo-entry', direction * 22 + 'px');
  plate.setAttribute('aria-label', '查看' + dish.name + '的做法');
  plate.replaceChildren(el('span', { class: 'wheel-dish-cover' }, dish.imageElement));
  get('wheel-name').textContent = dish.name;
}

get('wheel-prev').addEventListener('click', () => turnRecipeWheel(-1));
get('wheel-next').addEventListener('click', () => turnRecipeWheel(1));
get('wheel-dish').addEventListener('click', () => {
  const count = wheelDishes.length;
  if (count) showRecipe(wheelDishes[(wheelTurn % count + count) % count].id);
});

function renderLibrary({ motion = false, previousLimit = 0 } = {}) {
  const term = get('search').value.trim().toLowerCase();
  const filtered = catalog.filter((dish) => {
    const category = recipeFilter === '全部' ||
      (recipeFilter === '收藏' ? state.favorites.includes(dish.id) : dish.kind === recipeFilter);
    return category && [dish.name, dish.originalName, dish.kind, dish.origin,
      ...dish.tags, ...(dish.searchNames || [])].join(' ').toLowerCase().includes(term);
  });
  const filters = get('library-filters');
  if (!filters.children.length) {
    filters.replaceChildren(...['全部', '主食', '蔬菜', '主菜', '热菜', '凉菜', '汤', '收藏']
      .map((filter) => button(filter, () => {
        if (recipeFilter === filter) return;
        recipeFilter = filter;
        libraryLimit = 24;
        renderLibrary({ motion: true });
      }, 'category-filter', { 'data-filter': filter })));
  }
  for (const filter of filters.children) {
    filter.setAttribute('aria-pressed', String(filter.dataset.filter === recipeFilter));
  }

  get('library-count').textContent = filtered.length + ' 道菜';
  get('more-recipes').hidden = filtered.length <= libraryLimit;
  updateLibrarySelection();
  const cards = filtered.slice(previousLimit, libraryLimit).map((dish, index) => {
    const picked = selected.has(dish.id);
    const choose = el('button', {
      type: 'button', class: 'recipe-pick', 'aria-pressed': String(picked),
      'aria-label': dish.name + '，选入或移出本餐', click: (event) => toggleDish(dish, event.currentTarget),
    },
    el('span', { class: 'recipe-pick-mark', 'aria-hidden': 'true' }),
    el('span', { class: 'recipe-pick-label' }, picked ? '已选 · 移除' : '选入本餐'));
    return el('article', {
      class: 'recipe' + (motion && index < 8 ? ' recipe-enter' : ''),
      style: motion && index < 8 ? '--card-delay:' + (index * 24) + 'ms' : null,
    }, recipePhoto(dish, () => showRecipe(dish.id)), el('div', { class: 'card-copy' },
      button(dish.name, () => showRecipe(dish.id), 'card-title'),
      el('p', { class: 'meta' }, dish.origin || dish.kind),
      el('div', { class: 'recipe-card-footer' },
        el('span', { class: 'recipe-time' }, '约 ' + dish.minutes + ' 分钟'), choose)));
  });
  const list = get('recipe-list');
  if (previousLimit) list.append(...cards);
  else list.replaceChildren(...(cards.length ? cards : [el('p', { class: 'library-empty' },
    recipeFilter === '收藏' && !term ? '还没有收藏菜谱。打开菜谱后点「收藏菜谱」，下次就在这里找。' :
      '没有符合条件的菜谱，可以换个关键词或分类。')]));
}

function showRecipe(id, current, override) {
  try {
    const input = current || override || { brief: readForm(), ids: [], facts: {} };
    const dish = computeFor('recipe', input, { id, spoon: state.profile.spoon });
    const favorite = state.favorites.includes(id);
    const image = photo(dish, 'detail-hero');
    const cover = image ? el('figure', { class: 'recipe-figure' }, image,
      dish.illustration || dish.credit
        ? el('figcaption', { class: 'caption' }, dish.illustration ? '成品示意' : dish.credit)
        : null) : null;
    const save = button(favorite ? '取消收藏' : '收藏菜谱', () => {
      const wasSaved = state.favorites.includes(id);
      if (wasSaved) state.favorites = state.favorites.filter((entry) => entry !== id);
      else {
        state.favorites.push(id);
        state.lessLiked = state.lessLiked.filter((entry) => entry !== id);
        refreshFeedback();
      }
      save.textContent = wasSaved ? '收藏菜谱' : '取消收藏';
      save.setAttribute('aria-pressed', String(!wasSaved));
      persist();
      if (page === 'library' && recipeFilter === '收藏') renderLibrary();
    }, 'secondary', { 'aria-pressed': String(favorite) });
    const feedback = () => state.lessLiked.includes(id);
    const refreshFeedback = () => {
      less.textContent = feedback() ? '恢复推荐' : '少推荐这道';
      less.setAttribute('aria-pressed', String(feedback()));
    };
    const less = button(feedback() ? '恢复推荐' : '少推荐这道', () => {
      state.lessLiked = feedback() ? state.lessLiked.filter((entry) => entry !== id) : [...state.lessLiked.slice(-23), id];
      if (feedback() && state.favorites.includes(id)) {
        state.favorites = state.favorites.filter((entry) => entry !== id);
        save.textContent = '收藏菜谱';
        save.setAttribute('aria-pressed', 'false');
      }
      refreshFeedback();
      persist();
    }, 'text-action', { 'aria-pressed': String(feedback()) });

    get('recipe-detail').replaceChildren(
      el('header', { class: 'recipe-lead' + (cover ? ' with-cover' : '') },
        cover,
        el('div', { class: 'recipe-lead-copy' },
          el('p', { class: 'recipe-kind' }, dish.origin || dish.kind),
          el('h2', { id: 'recipe-dialog-title' }, dish.name),
          dish.originalName ? el('p', { class: 'meta' }, dish.originalName) : null,
          el('p', { class: 'recipe-length' }, '约 ' + dish.minutes + ' 分钟'),
          el('div', { class: 'actions' },
            dish.directions.length ? button(state.guides[id] ? '继续跟做' : '开始跟做',
              () => openGuide(id, input), 'primary') : null, save, less))),
      el('div', { class: 'recipe-body' },
        el('section', { class: 'recipe-ingredients' },
          el('h3', {}, current ? '本餐备料' : '食材用量'),
          current ? null : recipeServingControl(id, input),
          dish.scaleKnown ? null : el('p', { class: 'muted' }, '此菜未标注原方人数，显示原方用量。'),
          amounts(dish.ingredients)),
        el('section', { class: 'recipe-method' },
          el('h3', {}, '做法'),
          el('ol', { class: 'directions' },
            ...dish.directions.map((step) => el('li', {},
              el('strong', {}, step.title),
              step.minutes ? el('span', { class: 'recipe-time' }, '约 ' + step.minutes + ' 分钟') : null,
              el('p', {}, step.detail),
              step.image ? el('img', { src: '/assets/' + step.image, alt: step.title, loading: 'lazy' }) : null))))));
    if (!get('recipe-dialog').open) get('recipe-dialog').showModal();
  } catch (error) { notify(error.message); }
}

function amounts(rows) {
  return el('ul', { class: 'amount-list' },
    ...rows.map((row) => el('li', {}, el('span', {}, row.name), el('span', {}, row.amount + (row.measure ? ' · ' + row.measure : '')))));
}

async function generate(event) {
  event.preventDefault();
  if (!canGenerate) return;
  const brief = readForm();
  if (brief.count < 1 || brief.count > 8) return notify('一桌可安排 1 到 8 道菜。');
  if (brief.target < Date.now()) return notify('请把开饭时间设在当前时间之后。');
  if (state.current?.phase === 'cooking' && !window.confirm('开始新计划会替换正在进行的这餐，继续吗？')) return;
  const run = get('generate');
  if (run.disabled) return;
  run.disabled = true;
  run.textContent = '正在搭配这顿饭…';
  try {
    const proposal = compute('propose', { brief, autoCount: brief.autoCount, now: Date.now() });
    const current = { brief, ids: proposal.ids, facts: {}, durations: {}, phase: 'review', tableGuide: true, graphVersion: 2,
      source: proposal.modelRequest ? '本机菜谱推荐' : '自选菜单', events: [] };
    let resolved = computeFor('plan', current);
    if (proposal.modelRequest) {
      try {
        const recommendation = await json('/web/recommend-menu', {
          method: 'POST', headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ ...proposal.modelRequest, fallback_ids: current.ids, use_model: modelAvailable }),
          signal: AbortSignal.timeout(modelAvailable ? 10_000 : 1_500),
        });
        if (recommendation.source === 'deepseek') {
          const suggested = {
            ...current, ids: recommendation.dish_ids,
            brief: { ...brief, count: brief.autoCount ? recommendation.dish_ids.length : brief.count },
          };
          const balanced = computeFor('balance', suggested);
          const mixAdjusted = balanced.some((id, index) => id !== suggested.ids[index]);
          suggested.ids = balanced;
          const suggestion = computeFor('plan', suggested);
          if ((current.ids.length > 1 && suggested.ids.length === 1) ||
              suggestion.ready > Math.max(brief.target, resolved.ready) ||
              (resolved.status === 'feasible' && suggestion.status !== 'feasible') ||
              suggestion.mixPenalty > resolved.mixPenalty) {
            notify('已采用更符合这餐搭配和开饭时间的本机菜单。');
          } else {
            resolved = suggestion;
            current.ids = suggested.ids;
            current.brief = suggested.brief;
            current.source = '联网菜单推荐';
            current.reason = mixAdjusted ? '已按这餐的饮食要求、预算和厨具调整菜品搭配。' : recommendation.reason;
            current.evidence = recommendation.evidence?.filter((entry) => balanced.includes(entry.recipe_id));
          }
        } else {
          current.evidence = recommendation.evidence;
          if (recommendation.notice) notify(recommendation.notice + ' 已采用本机搭配。');
        }
      } catch (_) {
        if (modelAvailable) notify('联网推荐暂不可用，已采用本机搭配。');
      }
      if (resolved.feasibleSwap) {
        const alternative = { ...current, ids: resolved.feasibleSwap };
        const checked = computeFor('plan', alternative);
        if (checked.status === 'feasible') {
          current.ids = alternative.ids;
          current.reason = '已按这餐的开饭时间调整做法或菜品，保留原有饮食要求和指定菜品。';
          current.evidence = current.evidence?.filter((entry) => current.ids.includes(entry.recipe_id));
          resolved = checked;
        }
      }
    }
    state.current = current;
    if (proposal.modelRequest) state.recentMenus = [current.ids, ...state.recentMenus.slice(0, 1)];
    plan = resolved;
    renderCurrent();
    persist();
    get('plan-result').scrollIntoView({ behavior: 'smooth', block: 'start' });
  } catch (error) {
    notify(error.message);
  } finally {
    run.disabled = false;
    run.textContent = '生成菜单和计划';
  }
}

function metrics(entries) {
  return el('div', { class: 'metrics' }, ...entries.map(([label, value]) =>
    el('div', { class: 'metric' }, el('span', { class: 'meta' }, label), el('strong', {}, value))));
}

function reviewCard(dish, current) {
  const evidence = current.evidence?.find((entry) => entry.recipe_id === dish.id);
  return el('article', { class: 'menu-card' }, photo(dish),
    el('div', { class: 'card-copy' },
      button(dish.name, () => showRecipe(dish.id, current), 'card-title'),
      el('p', { class: 'meta' }, dish.kind + (dish.cost == null ? ' · 价格待补' : ' · 约 ' + money(dish.cost))),
      el('p', { class: 'portion-caption' }, dish.portion),
      evidence?.facts?.length
        ? el('details', { class: 'menu-evidence' }, el('summary', {}, '菜谱依据'),
            el('ul', {}, ...evidence.facts.map((fact) => el('li', {}, fact))))
        : null,
      button('查看做法', () => showRecipe(dish.id, current))));
}

const stepLabels = ['现在做', '接下来', '再下一步'];
const stepTitle = (task) => [...new Set([task.dish, task.title])].join(' · ');

function positionsOf(nodes) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return new Map();
  return new Map([...nodes].map((node) => [node, node.getBoundingClientRect()]));
}

function animatePositions(positions, parent) {
  for (const [node, before] of positions) {
    if (node.parentNode !== parent) continue;
    node.getAnimations().find((animation) => animation.id === 'reflow')?.cancel();
    const after = node.getBoundingClientRect();
    const x = before.left - after.left;
    const y = before.top - after.top;
    if (Math.abs(x) < 1 && Math.abs(y) < 1) continue;
    const animation = node.animate(
      [{ translate: x + 'px ' + y + 'px' }, { translate: '0px 0px' }],
      { duration: 320, easing: 'cubic-bezier(.2,.75,.25,1)' },
    );
    animation.id = 'reflow';
  }
}

function stepList(onOpen, label) {
  const section = el('div', { class: 'step-sequence', 'aria-label': label, role: 'group' });
  const rows = new Map();
  let previous = [];
  function render(entries, offset = 0, selected = '') {
    const ids = entries.map(({ task }) => task.id);
    const changed = previous.length !== ids.length || previous.some((id, index) => id !== ids[index]);
    const positions = changed ? positionsOf(section.children) : null;
    const focused = section.contains(document.activeElement) ? document.activeElement : null;
    const children = entries.map(({ task, label, caption, urgent }, index) => {
      if (!rows.has(task.id)) {
        const number = el('span', { class: 'step-number', 'aria-hidden': 'true' });
        const role = el('span', { class: 'step-role' });
        const state = el('span', { class: 'step-caption' });
        const dishName = task.dish && task.dish !== task.title ? el('span', { class: 'step-dish' }, task.dish) : null;
        const names = el('strong', { class: 'step-name' }, task.title || stepTitle(task));
        const row = el('button', {
          type: 'button', class: 'step-summary', 'data-step-summary': task.id,
          click: () => onOpen(task.id),
        }, el('span', { class: 'step-top' }, role, number),
          el('span', { class: 'step-copy' }, dishName, names),
          el('span', { class: 'step-foot' }, state, el('span', { class: 'step-chevron', 'aria-hidden': 'true' }, '›')));
        rows.set(task.id, { row, number, role, state });
      }
      const { row, number, role, state } = rows.get(task.id);
      const position = String(index + offset + 1);
      if (number.textContent !== position.padStart(2, '0')) number.textContent = position.padStart(2, '0');
      if (role.textContent !== (label ?? '')) role.textContent = label ?? '';
      if (state.textContent !== caption) state.textContent = caption;
      row.classList.toggle('is-current', index === 0 && Boolean(label));
      row.classList.toggle('is-urgent', index === 0 && Boolean(label) && Boolean(urgent));
      row.setAttribute('aria-expanded', String(task.id === selected));
      return row;
    });
    if (changed) {
      section.replaceChildren(...children);
      animatePositions(positions, section);
      if (focused && children.includes(focused)) focused.focus({ preventScroll: true });
      if (previous.length && previous[0] !== ids[0] && entries[0]?.label &&
          !matchMedia('(prefers-reduced-motion: reduce)').matches) {
        children[0].animate([
          { backgroundColor: entries[0].urgent ? '#f7d9cb' : '#dce7d6' },
          { backgroundColor: getComputedStyle(children[0]).backgroundColor },
        ], { duration: 420, easing: 'ease-out' });
      }
      previous = ids;
    }
  }
  return { section, render };
}

function timetable(task, tail = []) {
  return el('article', { class: 'task', 'data-task': task.id },
    el('div', { class: 'task-head' },
      el('h3', {}, task.dish + ' · ' + task.title),
      el('span', { class: 'step-time meta' }, time(task.start) + '–' + time(task.end))),
    el('p', { class: 'meta' }, '约 ' + task.minutes + ' 分钟 · ' + task.lanes.join('、')),
    ...tail);
}

function plannedStepSequence(tasks, current) {
  const steps = tasks.map((task) => ({
    task,
    caption: time(task.start) + ' 开始 · 约 ' + task.minutes + ' 分钟',
  }));
  const detail = el('section', { class: 'step-inspector', tabindex: '-1', hidden: '' });
  const guide = stepList(open, '最先做的三步');
  const remaining = stepList(open, '其余工序');
  let selected = '';
  function render() {
    guide.render(steps.slice(0, 3).map((step, index) => ({ ...step, label: stepLabels[index] })), 0, selected);
    remaining.render(steps.slice(3), 3, selected);
  }
  function open(id) {
    const task = tasks.find((step) => step.id === id);
    selected = task.id;
    detail.hidden = false;
    detail.replaceChildren(timetable(task, [
      taskInstructions(task, current),
    ]), button('收起详情', () => {
      selected = '';
      detail.hidden = true;
      render();
      [...guide.section.children, ...remaining.section.children].find((row) =>
        row.dataset.stepSummary === id)?.focus({ preventScroll: true });
    }));
    render();
    detail.focus({ preventScroll: true });
    detail.scrollIntoView({ block: 'nearest' });
  }
  render();
  return el('div', { class: 'planned-step-sequence' }, guide.section,
    steps.length > 3 ? el('details', { class: 'step-rest' },
      el('summary', {}, '其余 ' + (steps.length - 3) + ' 步'), remaining.section) : null,
    detail);
}

function timelineOverview(tasks) {
  if (!tasks.length) return null;
  const start = Math.min(...tasks.map((task) => task.start));
  const end = Math.max(...tasks.map((task) => task.end));
  const span = Math.max(1, end - start);
  const groups = new Map();
  const segments = new Map();
  const marker = el('span', { class: 'overview-marker', 'aria-hidden': 'true' });
  const upcoming = el('ul', { class: 'overview-active' });
  const instant = el('strong', {});
  const snapshot = el('div', { class: 'overview-snapshot', 'aria-live': 'polite' },
    instant, upcoming);
  const chart = el('div', { class: 'overview-chart' },
    el('div', { class: 'overview-axis' }, el('span', {}, time(start)), el('span', {}, time(end))),
    marker);
  const position = (at) => (at - start) / span * 100;
  for (const task of tasks) {
    if (!groups.has(task.dish)) groups.set(task.dish, []);
    groups.get(task.dish).push(task);
  }

  function selectStep(step) {
    // Find the busiest instant during this step, including partially overlapping steps.
    const candidates = [step.start, ...tasks
      .filter((task) => task.start > step.start && task.start < step.end)
      .map((task) => task.start)];
    let at = step.start;
    let active = [];
    for (const candidate of candidates) {
      const simultaneous = tasks.filter((task) => task.start <= candidate && candidate < task.end);
      if (simultaneous.length > active.length) {
        at = candidate;
        active = simultaneous;
      }
    }
    chart.style.setProperty('--overview-position', position(at) + '%');
    const activeIds = new Set(active.map((task) => task.id));
    for (const [id, segment] of segments) {
      segment.classList.toggle('is-active', activeIds.has(id));
      segment.setAttribute('aria-pressed', String(id === step.id));
    }
    instant.textContent = time(at) + (active.length > 1 ? ' · 同时进行 ' + active.length + ' 项' : ' · 进行 1 项');
    upcoming.replaceChildren(...active.map((task) =>
      el('li', { class: task.id === step.id ? 'selected-step' : '' },
        el('span', {}, task.dish + ' · ' + task.title),
        el('span', { class: 'meta' }, '约 ' + task.minutes + ' 分钟 · ' + task.lanes.join('、')))));
  }

  for (const [dish, steps] of groups) {
    const track = el('div', { class: 'overview-track' });
    for (const step of steps) {
      const appliance = step.lanes.some((lane) => !lane.startsWith('备餐人'));
      const offset = position(step.start);
      const width = position(step.end) - offset;
      const title = step.dish + ' · ' + step.title + ' ' + time(step.start) + '–' + time(step.end);
      const segment = button('', () => selectStep(step), appliance ? 'heat' : 'prep',
        { title, 'aria-label': title, 'data-overview-step': step.id,
          style: 'left:' + offset + '%;width:' + width + '%' });
      segments.set(step.id, segment);
      track.append(segment);
    }
    chart.append(el('div', { class: 'overview-row' }, el('span', { title: dish }, dish), track));
  }
  const initial = tasks.find((task) => tasks.some((other) =>
    task.id !== other.id && task.start < other.end && other.start < task.end)) ?? tasks[0];
  selectStep(initial);
  return el('div', { class: 'timeline-overview', 'aria-label': '各菜的工序与厨具' },
    el('p', { class: 'meta overview-hint' }, '点一下工序，查看那段时间可以同时做什么。'),
    chart,
    el('p', { class: 'overview-legend' },
      el('span', { class: 'prep' }, '人手操作'), el('span', { class: 'heat' }, '占用厨具')),
    snapshot);
}

function renderCurrent() {
  const current = state.current;
  const result = get('plan-result');
  get('resume-home').hidden = current?.phase !== 'cooking';
  result.hidden = !current;
  get('planner-workflow').classList.toggle('with-result', Boolean(current));
  get('planner-workflow').classList.toggle('with-cooking', current?.phase === 'cooking');
  form.hidden = current?.phase === 'cooking';
  get('execution').hidden = current?.phase !== 'cooking';
  const timing = get('plan-timeline');
  timing.hidden = current?.phase !== 'review';
  if (!current) return;
  if (!timing.hidden) {
    timing.replaceChildren(
      el('h2', { id: 'timeline-title' }, '整桌时间线'),
      el('div', { class: 'timeline-layout' },
        plannedStepSequence(plan.tasks, current),
        timelineOverview(plan.tasks)));
  }
  const shopping = el('details', { class: 'shopping' }, el('summary', {}, '采购清单'), amounts(plan.shopping));
  result.replaceChildren(el('section', { class: 'panel' },
    el('div', { class: 'heading' }, el('div', {}, el('h2', {}, '这顿饭的菜单'),
      el('p', { class: 'muted' }, current.brief.scene + ' · ' + current.brief.people +
        ' 人 · ' + current.ids.length + ' 道 · ' + current.source)),
      el('div', { class: 'actions review-actions' },
        button('加入膳食计划', () => scheduleMeal({ ids: current.ids, brief: current.brief })),
        current.phase === 'review' ? button('查看排程', () => {
          timing.querySelector('.step-summary')?.focus({ preventScroll: true });
          timing.scrollIntoView({ block: 'start' });
        }) : null,
        current.phase === 'review' ? button('开始做饭', () => get('cooking-view-dialog').showModal(), 'primary') : null)),
    el('div', { class: plan.status === 'feasible' ? 'good' : 'warn' },
      plan.message, plan.bottleneck ? el('div', {}, plan.bottleneck) : null),
    current.reason ? el('p', { class: 'muted' }, current.reason) : null,
    metrics([['建议开始', time(plan.begin)], ['预计上桌', time(plan.ready)],
      [plan.priced ? '食材估算' : '已标价食材估算', money(plan.cost)]]),
    el('div', { class: 'menu-grid' }, ...plan.menu.map((dish) => reviewCard(dish, current))),
    shopping,
    current.phase === 'review' && plan.adjustments.length
      ? el('section', { class: 'actions', 'aria-label': '排程调整建议' },
          ...plan.adjustments.map((option) =>
            button(option.title + ' · ' + time(option.ready), () => applyAdjustment(option))))
      : null));
  if (current.phase === 'cooking') drawExecution();
}

function applyAdjustment(option) {
  const current = state.current;
  if (option.prepared.length > (current.prepared?.length ?? 0) &&
      !window.confirm('这些食材已经备好了吗？确认后会从剩余计划中移除对应备菜步骤。')) return;
  const updated = { ...current, ids: option.ids, prepared: option.prepared };
  if (option.ids.some((id) => !current.ids.includes(id))) {
    updated.source = '已调整菜单';
    updated.reason = undefined;
    updated.evidence = current.evidence?.filter((entry) => option.ids.includes(entry.recipe_id));
  }
  try {
    plan = computeFor('plan', updated);
    state.current = updated;
    renderCurrent();
    persist();
  } catch (error) { notify(error.message); }
}

function startCooking(view = 'list') {
  const current = state.current;
  if (current?.phase !== 'review') return;
  current.phase = 'cooking';
  if (plan.graph) current.graph = plan.graph;
  sceneDockExpanded = false;
  get('notice').hidden = true;
  current.cookingView = view;
  sceneStation = '';
  sceneTask = '';
  focusedCookingTask = '';
  Object.assign(cookingCamera, kitchenScene.camera(true));
  selectedStation = '';
  noticedTimers = new Map();
  current.startedAt = Date.now();
  for (const id of plan.preparedTasks) {
    current.facts[id] = { status: 'done', start: current.startedAt, end: current.startedAt, lanes: [] };
  }
  renderCurrent();
  persist();
  if (view === 'list') get('execution').scrollIntoView({ behavior: 'smooth' });
}

function formatRemaining(ms) {
  const seconds = Math.max(0, Math.ceil(ms / 1000));
  return Math.floor(seconds / 60).toString().padStart(2, '0') + ':' +
    (seconds % 60).toString().padStart(2, '0');
}

function secondsRemaining(fact, now) {
  return fact.status === 'paused' ? fact.remaining : Math.max(0, fact.deadline - now);
}

let selectedStation = '';
let noticedTimers = new Map();

function refreshClocks() {
  const current = state.current;
  if (current?.phase !== 'cooking' || page !== 'planner') return;
  const now = Date.now();
  const cue = liveSequence?.refresh(now);
  const due = new Set();
  for (const [id, fact] of Object.entries(current.facts)) {
    if (fact.status !== 'running' || fact.deadline > now) continue;
    due.add(id);
    if (current.cookingView !== '3d' && cue?.id === id && noticedTimers.get(id) !== fact.deadline) {
      noticedTimers.set(id, fact.deadline);
      const task = live?.tasks.find((item) => item.id === id);
      if (task) notify('计时到 · ' + task.title + '。检查后确认完成或延时。');
    }
  }
  for (const clock of document.querySelectorAll('#execution [data-clock]')) {
    const fact = current.facts[clock.dataset.clock];
    if (!fact || fact.status === 'done') continue;
    const remaining = secondsRemaining(fact, now);
    const card = clock.closest('[data-timer-task]');
    const meter = card?.querySelector('.timer-meter');
    const duration = Math.max(1, fact.durationMs ?? fact.deadline - fact.start, remaining);
    if (meter) meter.style.setProperty('--elapsed', (100 * (1 - remaining / duration)) + '%');
    card?.classList.toggle('is-due', due.has(clock.dataset.clock));
    clock.textContent = due.has(clock.dataset.clock) ? '计时到 · 待检查' :
      (fact.status === 'paused' ? '已暂停 · ' : '剩余 ') + formatRemaining(remaining);
  }
  for (const station of get('execution').querySelectorAll('[data-station-id]')) {
    const status = stationStatus(station.dataset.stationId, current, now);
    station.dataset.status = status.kind;
    station.querySelector('.station-status').textContent = status.label;
    station.querySelector('.station-alert').hidden = !['due', 'complete'].includes(status.kind);
  }
  if (current.cookingView === '3d') cookingScene?.refresh(now, cue);
}

function taskAction(id, operation, seconds) {
  const current = state.current;
  if (!current || current.phase !== 'cooking') return;
  const now = Date.now();
  try {
    live = computeFor('live', current, { now });
    const task = live.tasks.find((entry) => entry.id === id);
    const fact = current.facts[id];
    let message;
    if (operation === 'start') {
      if (!task?.canStart) return notify('请先完成前置步骤或等厨具空出。');
      const duration = current.durations[id] ?? task.minutes * 60;
      current.facts[id] = { status: 'running', start: now, deadline: now + duration * 1000, durationMs: duration * 1000, lanes: task.startLanes ?? task.lanes };
      message = '启动计时';
    } else if (fact && fact.status !== 'done') {
      switch (operation) {
        case 'pause':
          fact.remaining = secondsRemaining(fact, now);
          fact.status = 'paused';
          message = '暂停计时';
          break;
        case 'resume':
          fact.status = 'running';
          fact.deadline = now + fact.remaining;
          message = '继续计时';
          break;
        case 'extend':
        case 'retime': {
          const previous = secondsRemaining(fact, now);
          const time = operation === 'extend' ? previous + 5 * minutesMs : seconds * 1000;
          const elapsed = Math.max(0, (fact.durationMs ?? fact.deadline - fact.start) - previous);
          fact.durationMs = elapsed + time;
          if (fact.status === 'paused') fact.remaining = time;
          else fact.deadline = now + time;
          message = operation === 'extend' ? '延长 5 分钟' : '修改剩余时间';
          break;
        }
        case 'done':
          fact.status = 'done';
          fact.end = now;
          if (get('notice').textContent.startsWith('计时到 · ' + task.title + '。')) get('notice').hidden = true;
          message = '确认完成';
          break;
        default:
          return;
      }
    }
    if (!message) return;
    current.events.push({ at: now, title: task.dish + ' · ' + task.title, message });
    if (operation === 'done') {
      const nextId = timerHandoff(task, current);
      if (nextId && !current.facts[nextId]) {
        const next = live.tasks.find((step) => step.id === nextId);
        if (next && (next.dependencies ?? [next.previous]).filter(Boolean)
          .every((id) => current.facts[id]?.status === 'done')) {
          const retainedKinds = nextId === 'rice-1' ? ['rice_cooker'] : ['burner', 'steamer'];
          const retained = new Set(live.stations.filter(({ kind }) => retainedKinds.includes(kind)).map(({ id }) => id));
          const lanes = fact.lanes.filter((lane) => retained.has(lane));
          const duration = (current.durations[next.id] ?? next.minutes * 60) * 1000;
          current.facts[next.id] = { status: 'running', start: now, deadline: now + duration, durationMs: duration, lanes };
        }
      }
    }
    drawExecution();
    persist();
  } catch (error) { notify(error.message); }
}

function openTimer(task, fact) {
  editingTimer = { id: task.id, active: Boolean(fact) };
  const seconds = fact ? Math.ceil(secondsRemaining(fact, Date.now()) / 1000)
    : state.current.durations[task.id] ?? task.minutes * 60;
  get('timer-title').textContent = fact ? '修改剩余时间' : '修改步骤时长';
  get('timer-form').elements.minutes.value = Math.floor(seconds / 60);
  get('timer-form').elements.seconds.value = seconds % 60;
  get('timer-error').textContent = '';
  get('timer-dialog').showModal();
}

function taskInstructions(task, current) {
  const directions = task.instructions ?? [];
  const dishId = task.dishIds?.length === 1 ? task.dishIds[0] :
    (!task.dishIds ? task.id.slice(0, task.id.lastIndexOf('-')) : null);
  return el('div', { class: 'task-instructions' },
    directions.length ? el('ol', {},
      ...directions.map((step) => el('li', {}, el('strong', {}, step.title), el('p', {}, step.detail)))) : null,
    dishId && catalogById.has(dishId)
      ? button('打开完整菜谱', () => showRecipe(dishId, current), 'text-action')
      : null);
}

function taskControls(task, current, fact) {
  const custom = current.durations[task.id];
  if (fact) {
    return [
      el('div', { class: 'task-timer-readout' },
        el('span', { class: 'timer-meter', 'aria-hidden': 'true' }),
        el('div', { 'data-clock': task.id, class: 'clock' })),
      el('div', { class: 'actions' },
        button(fact.status === 'paused' ? '继续' : '暂停',
          () => taskAction(task.id, fact.status === 'paused' ? 'resume' : 'pause')),
        button('延长 5 分钟', () => taskAction(task.id, 'extend')),
        button('修改剩余时间', () => openTimer(task, fact)),
        button(timerHandoff(task, current) ? '已启动，接着计时' : '确认完成',
          () => taskAction(task.id, 'done'), 'primary')),
    ];
  }
  return [
    el('p', { class: 'meta' }, '推荐时长 ' + task.minutes + ' 分钟' +
      (custom ? ' · 本次计时 ' + formatRemaining(custom * 1000) : '')),
    task.canStart ? el('div', { class: 'actions' },
      button('开始计时', () => taskAction(task.id, 'start'), 'primary'),
      button('修改时长', () => openTimer(task))) : null,
  ];
}

function timerHandoff(task, current) {
  if (!current.tableGuide) return '';
  return { 'rice-0': 'rice-1', 'fish-1': 'fish-2' }[task.id] ?? '';
}

function executionCard(task, current, expand) {
  const fact = current.facts[task.id];
  const status = fact ? 'running' : task.canStart ? 'ready' : 'waiting';
  const priorIds = (task.dependencies ?? [task.previous]).filter((id) => id && current.facts[id]?.status !== 'done');
  const priorNames = live.tasks.filter((entry) => priorIds.includes(entry.id)).map((entry) => entry.title);
  const reason = priorNames.length ? '先完成：' + priorNames.join('、') : '等厨具或人手空出';
  const guide = taskInstructions(task, current);
  return el('article', {
    class: 'task cooking-step ' + status, 'data-task': task.id, 'data-timer-task': task.id,
  },
  el('div', { class: 'task-head' },
    el('div', {}, el('p', { class: 'cooking-dish' }, task.dish), el('h3', {}, task.title)),
    el('span', { class: 'step-status' }, fact ? (fact.status === 'paused' ? '已暂停' : '进行中') :
      task.canStart ? '可开始' : '待开始')),
  el('p', { class: 'meta' },
    [fact ? '已开始 ' + time(fact.start) : '预计 ' + time(task.start), (task.startLanes ?? task.lanes).join(' · '),
      task.handsFree ? '可与其他工序并行' : null].filter(Boolean).join(' · ')),
  fact || task.canStart
    ? el('details', { class: 'cooking-directions', open: expand ? '' : null }, el('summary', {}, '怎么做'), guide)
    : el('details', { class: 'cooking-directions' }, el('summary', {}, reason + ' · 查看做法'), guide),
  ...taskControls(task, current, fact));
}

function cookingStepGuide(current, pending, onOpen, { full = false, open = false } = {}) {
  const facts = current.facts;
  const rules = compute('attentionRules');
  const shortlisted = pending.map((task) => ({
    id: task.id, start: task.start, parents: task.dependencies ?? (task.previous ? [task.previous] : []),
    ready: task.canStart,
    watchedHeat: task.needs.includes('cook') && task.needs.some((kind) => rules.heat.includes(kind)),
  }));
  const attentionById = new Map(shortlisted.map((task) => [task.id, task]));
  const primary = stepList(onOpen, '当前及接下来的两步');
  const other = stepList(onOpen, '完整工序列表');
  const more = el('details', { class: full ? 'step-rest scene-queue' : 'step-rest', open: open ? '' : null },
    el('summary', {}, full ? '全部未完成工序 · ' + pending.length : '其余 ' + Math.max(0, pending.length - 3) + ' 步'),
    other.section);
  more.hidden = full ? pending.length === 0 : pending.length <= 3;
  let selected = '';

  function refresh(now, selectedTask = selected) {
    selected = selectedTask;
    const cue = compute('attention', { tasks: shortlisted, facts, now });
    const overdue = (fact) => fact?.status === 'running' && fact.deadline <= now;
    const rank = (task) => task.id === cue.id ? 0 :
      overdue(facts[task.id]) ? (attentionById.get(task.id).watchedHeat ? 1 : 2) : 3;
    const nextAt = (task) => facts[task.id]?.status === 'running' ? facts[task.id].deadline :
      facts[task.id]?.status === 'paused' ? now : task.start;
    const ordered = [...pending].sort((a, b) =>
      rank(a) - rank(b) || nextAt(a) - nextAt(b) || a.id.localeCompare(b.id));
    const rows = ordered.map((task) => {
      const fact = facts[task.id];
      const urgent = overdue(fact);
      const caption = urgent ? '到点 · 先检查状态' :
        fact?.status === 'paused' ? '已暂停 · 继续计时' :
        fact?.status === 'running'
          ? task.id === cue.id ? '剩余 ' + formatRemaining(fact.deadline - now) : time(fact.deadline) + ' 检查' :
        !task.canStart
          ? (attentionById.get(task.id).parents.some((id) => facts[id]?.status !== 'done') ? '待前一步' : '等厨具或人手') +
            ' · 预计 ' + time(task.start)
          : task.start > now + minutesMs ? '建议 ' + time(task.start) + ' 开始' : '可开始 · ' + task.minutes + ' 分钟';
      return { task, caption, urgent };
    });
    const first = {
      check: '现在检查',
      watch: '现在看计时',
      resume: '现在继续',
      start: (ordered[0]?.start ?? 0) > now + minutesMs ? '待开工' : stepLabels[0],
    }[cue.action] ?? '等待条件';
    primary.render(rows.slice(0, 3).map((row, index) => ({
      ...row, label: index === 0 ? first : stepLabels[index],
    })), 0, selected);
    other.render(full ? rows : rows.slice(3), full ? 0 : 3, selected);
    return cue;
  }
  return { top: primary.section, more, refresh, rules };
}

const stationIcons = {
  wok: `
    <path fill="#122f28" opacity=".6" d="M8 47c0-2 11-4 25-4s24 2 24 4-10 4-24 4S8 49 8 47Z" stroke="none"/>
    <g class="tool-toss">
      <path d="m10 29-6-4h12m29 1 11-7a3 3 0 0 1 3 5l-14 8" fill="#8ba9a1" stroke="#c9dcc3"/>
      <path d="M11 30h37c-2 11-9 16-19 16-9 0-16-5-18-16Z" fill="#668981" stroke="#d1e2ce"/>
      <path d="M15 33c4 5 10 8 17 8" stroke="#99b6a2" opacity=".75"/>
      <path d="M11 30c6-3 31-3 37 0" stroke="#fff0c1"/>
    </g>
    <g class="tool-garnish" stroke="none">
      <path d="M23 26c-1-4 2-6 6-6 0 4-3 6-6 6Z" fill="#b2cf7d"/>
      <rect x="34" y="20" width="5.5" height="4" rx="1.2" fill="#eda36e" transform="rotate(16 36 22)"/>
      <circle cx="30" cy="25" r="1.3" fill="#f7ce87"/>
    </g>
    <path class="tool-vapor" d="M17 23c-4-5 4-6 1-11m23 12c-2-3 3-5 2-8" stroke="#e1edcf"/>`,
  burner: `
    <path fill="#122f28" opacity=".6" d="M7 47h50l-6 4H13Z" stroke="none"/>
    <rect x="8" y="39" width="48" height="10" rx="4" fill="#769692" stroke="#b9d2bd"/>
    <path d="M14 38v-5l9 3m27 2v-5l-9 3M12 44h21" stroke="#d2e5cc"/>
    <circle cx="47" cy="44" r="2" fill="#dceabd" stroke="none"/>
    <g class="tool-flames" stroke="none">
      <path d="M31 36c-7 0-12-5-10-11 1-3 4-5 6-8 3-5 3-10 3-10 9 5 13 12 12 20-1 5-5 9-11 9Z" fill="#f0a161"/>
      <path d="M32 36c-4 0-7-3-6-7 1-4 5-7 6-10 5 5 6 8 6 12-1 3-3 5-6 5Z" fill="#ffe09a"/>
      <path d="M23 35c-5 0-8-4-7-7l3-5c0 5 2 7 4 9Zm18 0c5 0 8-4 7-7l-3-5c0 5-2 7-4 9Z" fill="#9cccbc"/>
    </g>`,
  board: `
    <path d="M18 19h30a4 4 0 0 1 4 4v25a4 4 0 0 1-4 4H13a5 5 0 0 1-5-5V24a5 5 0 0 1 5-5h5Z" fill="#c18b58" stroke="#f0c286"/>
    <path d="M15 25h28a3 3 0 0 1 3 3v14a3 3 0 0 1-3 3H16a3 3 0 0 1-3-3V28a3 3 0 0 1 2-3Z" stroke="#f2c784" opacity=".6"/>
    <circle cx="19" cy="29" r="2" fill="#664633" stroke="none"/>
    <path d="M17 35c3-2 6-2 9 0m-10 4c3-2 7-2 10 0" stroke="#8c5f41" opacity=".72"/>
    <g class="tool-chopped" fill="#afd17d" stroke="#335946">
      <circle cx="42" cy="37" r="3.3"/><circle cx="37" cy="42" r="3.4"/>
      <path d="m43 44 3-2 3 3-5 2Z" fill="#eea57b" stroke="none"/>
    </g>
    <g class="tool-knife">
      <path d="M19 25 36 13l7 7-13 12-9 1-2-8Z" fill="#d6e5d9" stroke="#f8edce"/>
      <path d="m36 13 8-6a3.4 3.4 0 0 1 4 5l-6 7Z" fill="#749b83" stroke="#d0e5be"/>
      <path d="m24 27 12-9" stroke="#96b3a4"/>
    </g>`,
  rice_cooker: `
    <path fill="#122f28" opacity=".6" d="M10 49c0-2 9-3 22-3s22 1 22 3-9 3-22 3-22-1-22-3Z" stroke="none"/>
    <path d="M12 27h40v13c0 6-4 9-9 9H21c-5 0-9-3-9-9Z" fill="#a9be9b" stroke="#e6edce"/>
    <path d="M11 25c2-6 9-8 21-8s19 2 21 8v3H11Z" fill="#dde5be" stroke="#f1edcf"/>
    <path d="M26 17v-3c0-1 1-2 3-2h6c2 0 3 1 3 2v3" stroke="#f3e8bf"/>
    <rect x="22" y="33" width="20" height="10" rx="4" fill="#315f4c" stroke="none"/>
    <path d="M26 38h5" stroke="#f4d591"/>
    <circle class="tool-indicator" cx="37" cy="38" r="1.8" fill="#ffd27a" stroke="none"/>
    <path class="tool-vapor" d="M23 17c-4-4 4-5 2-10m18 10c-3-3 4-5 2-9" stroke="#eaf3d6"/>`,
  steamer: `
    <path fill="#122f28" opacity=".6" d="M10 49h44l-6 4H16Z" stroke="none"/>
    <path d="M12 35H6m46 0h6M12 25h40v16a6 6 0 0 1-6 6H18a6 6 0 0 1-6-6Z" fill="#86a89d" stroke="#d5e6d3"/>
    <path d="M12 33h40m-37 7h33" stroke="#426d63"/>
    <path d="M11 26c2-5 10-8 21-8s19 3 21 8Z" fill="#cedcc4" stroke="#f4efce"/>
    <path d="M27 18v-4h10v4" stroke="#e6e6ba"/>
    <path class="tool-vapor" d="M20 17c-6-5 5-7 1-13m11 11c-4-4 4-6 2-11m10 15c-5-5 5-6 2-11" stroke="#eaf3d6"/>`,
  oven: `
    <rect x="11" y="7" width="42" height="43" rx="6" fill="#8da69c" stroke="#d0e5cc"/>
    <path d="M12 18h40" stroke="#e5ebce"/>
    <circle cx="21" cy="12.5" r="1.4" fill="#f5d38c" stroke="none"/>
    <circle cx="31" cy="12.5" r="1.4" fill="#3e6557" stroke="none"/>
    <circle cx="42" cy="12.5" r="1.4" fill="#3e6557" stroke="none"/>
    <rect x="17" y="23" width="30" height="20" rx="3" fill="#244b3d" stroke="#b2c9af"/>
    <g class="tool-heat" stroke="#f1b976"><path d="m21 29 3-3 4 3 4-3 4 3 4-3 3 3m-20 9h18"/></g>`,
  microwave: `
    <rect x="6" y="13" width="52" height="34" rx="6" fill="#a8bbaa" stroke="#dce7cb"/>
    <rect x="11" y="18" width="32" height="23" rx="4" fill="#2f5c4a" stroke="#e0e9cb"/>
    <path d="M48 22h5m-5 5h5" stroke="#325a4b"/>
    <circle class="tool-indicator" cx="50.5" cy="36" r="2.5" fill="#f5c778" stroke="none"/>
    <g class="tool-microwave-plate">
      <ellipse cx="27" cy="34" rx="11" ry="2.6" fill="#aebc9b" stroke="#e3dfb7"/>
      <path class="tool-vapor" d="M23 31c-3-3 3-4 2-7m7 7c-3-3 3-4 2-7" stroke="#e8d897"/>
    </g>`,
};

function stationIcon(kind) {
  const icon = el('span', { class: 'station-icon', 'aria-hidden': 'true' });
  icon.innerHTML = '<svg viewBox="0 0 64 56" fill="none" stroke-width="1.5" ' +
    'stroke-linecap="round" stroke-linejoin="round">' + (stationIcons[kind] || stationIcons.board) + '</svg>';
  return icon;
}

function stationStatus(name, current, now) {
  const related = live.tasks.filter((task) => current.facts[task.id]?.lanes.includes(name));
  const active = related.find((task) => current.facts[task.id].status !== 'done');
  if (active) {
    const fact = current.facts[active.id];
    if (fact.status === 'paused') return { kind: 'paused', label: '暂停 · 占用', task: active, fact };
    if (fact.deadline <= now) return { kind: 'due', label: '待检查', task: active, fact };
    return { kind: 'busy', label: '使用中', task: active, fact };
  }
  const last = related.filter((task) => now - current.facts[task.id].end <= 25000)
    .sort((a, b) => current.facts[b.id].end - current.facts[a.id].end)[0];
  return last ? { kind: 'complete', label: '刚完成', task: last } : { kind: 'idle', label: '空闲' };
}

function showStation(name, current, focus) {
  const detail = get('station-detail');
  selectedStation = name;
  for (const station of get('execution').querySelectorAll('[data-station-id]')) {
    station.setAttribute('aria-expanded', String(station.dataset.stationId === name));
  }
  detail.hidden = !name;
  if (!name) return;
  const status = stationStatus(name, current, Date.now());
  const { task, fact } = status;
  detail.replaceChildren(
    el('div', { class: 'heading' }, el('div', {}, el('h3', {}, name),
      el('p', { class: 'meta' }, task ? task.dish + ' · ' + task.title : '当前空闲')),
      button('收起', () => showStation('', current, false))),
    fact ? el('div', { class: 'station-task', 'data-timer-task': task.id },
      ...taskControls(task, current, fact),
      el('details', { class: 'cooking-directions', open: '' },
        el('summary', {}, '怎么做'), taskInstructions(task, current))) :
      task ? el('p', { class: 'meta' }, '这一步已确认完成，厨具已释放。') : null);
  refreshClocks();
  if (focus) {
    detail.focus({ preventScroll: true });
    detail.scrollIntoView({ block: 'nearest' });
  }
}

function toolDock(current) {
  return el('aside', { class: 'cooking-dock', 'aria-label': '厨具状态' },
    el('section', { id: 'station-detail', class: 'station-detail', tabindex: '-1', hidden: '' }),
    el('div', { class: 'dock-board' },
      el('h3', {}, '我的厨具'),
      el('div', { class: 'stations' }, ...live.stations.map((station) =>
        el('button', {
          type: 'button', class: 'station', 'data-station-id': station.id,
          'aria-expanded': 'false', 'aria-controls': 'station-detail',
          click: () => showStation(selectedStation === station.id ? '' : station.id, current, true),
        },
        stationIcon(station.kind), el('span', { class: 'station-alert', 'aria-hidden': 'true', hidden: '' }, '!'),
        el('strong', {}, station.id), el('span', { class: 'station-status' }))))));
}

const kitchenAreas = [
  { id: '备菜台', kind: 'prep' },
  { id: '出餐台', kind: 'plate' },
];
const kitchenToolGroups = [
  ['炉上锅具', [
    ['wok', '炒锅', 'wok'], [null, '平底锅', 'frying_pan'], [null, '汤锅', 'stockpot'],
    ['steamer', '蒸锅', 'steamer'],
  ]],
  ['厨房电器', [
    ['rice', '电饭锅', 'rice_cooker'], ['oven', '烤箱', 'oven'], ['microwave', '微波炉', 'microwave'],
    [null, '空气炸锅', 'air_fryer'], [null, '电压力锅', 'pressure_cooker'],
    [null, '料理机', 'blender'], [null, '电水壶', 'kettle'],
  ]],
  ['备菜用具', [
    [null, '菜板', 'board', 1], [null, '水槽', 'sink'], [null, '备料碗', 'prep_bowl'],
  ]],
];
const kitchenTools = kitchenToolGroups.flatMap(([, tools]) => tools);

function toolCount(value) {
  return Math.min(4, Math.max(0, Math.floor(Number(value) || 0)));
}

function currentToolQuantities() {
  return Object.fromEntries(kitchenTools.map(([field, , kind, fallback = 0]) => [
    kind,
    field ? (controls[field].checked ? Math.max(1, toolCount(planToolQuantities[kind])) : 0)
      : toolCount(planToolQuantities[kind] ?? fallback),
  ]));
}

function renderKitchenSummary() {
  const quantities = currentToolQuantities();
  get('plan-kitchen-summary').textContent = kitchenTools.filter(([, , kind]) => quantities[kind] > 0)
    .map(([, name, kind]) => name + ' × ' + quantities[kind]).join(' · ');
}
const previewCamera = kitchenScene.camera();
const cookingCamera = kitchenScene.camera(true);
let sceneDockExpanded = false;
let sceneTask = '';
let kitchenPreview;
let cookingScene;
let sceneStation = '';

function kitchenSettings(fields) {
  return {
    stove: fields.stove.value,
    tableware: fields.tableware.value,
    cooks: Number(fields.cooks.value),
    burners: Number(fields.burners.value),
    toolQuantities: Object.fromEntries(kitchenTools.map(([, , kind]) => [kind, toolCount(fields[kind].value)])),
    ...Object.fromEntries(kitchenTools.filter(([field]) => field)
      .map(([field, , kind]) => [field, toolCount(fields[kind].value) > 0])),
  };
}

function sceneViewport(view, onSelect, immersive = false) {
  const canvas = el('canvas', {
    width: kitchenScene.width, height: kitchenScene.height,
    role: 'img', 'aria-label': '3D 厨房模型',
  }, '此浏览器无法绘制 3D 厨房。');
  const scene = kitchenScene.create(canvas, view, onSelect, immersive);
  const tools = el('div', { class: 'kitchen-camera', role: 'group', 'aria-label': '视角控制' },
    button('向左转', () => scene.changeView(-.17, 0)),
    button('向右转', () => scene.changeView(.17, 0)),
    button('放大', () => scene.changeView(0, 0, 1.12)),
    button('缩小', () => scene.changeView(0, 0, 1 / 1.12)),
    button('重置视角', () => scene.reset()),
    el('span', { class: 'meta' }, '拖动旋转 · 双指缩放'));
  return { scene, figure: el('figure', { class: 'kitchen-viewport' }, canvas, tools) };
}

function updateKitchenPreview() {
  if (!kitchenPreview) return;
  const settings = kitchenSettings(get('kitchen-form').elements);
  const burners = toolCount(settings.burners);
  const stations = [
    ...Array.from({ length: burners }, (_, i) => ({ id: '灶口 ' + (i + 1), kind: 'burner' })),
    ...kitchenTools.flatMap(([, name, kind]) =>
      Array.from({ length: settings.toolQuantities[kind] }, (_, i) => ({ id: i ? name + ' ' + (i + 1) : name, kind }))),
    ...kitchenAreas,
  ];
  kitchenPreview.scene.setModel(stations, settings);
}

function renderKitchen() {
  const profile = defaults();
  const fields = get('kitchen-form').elements;
  for (const name of ['cooks', 'burners']) fields[name].value = profile[name];
  const inventory = get('kitchen-inventory');
  if (!inventory.children.length) {
    inventory.append(...kitchenToolGroups.map(([title, tools]) =>
      el('div', { class: 'kitchen-inventory-group' }, el('h3', {}, title),
        el('div', { class: 'kitchen-inventory' }, ...tools.map(([, name, kind]) =>
          el('label', {}, name, el('input', { name: kind, type: 'number', min: '0', max: '4', required: '' })))))));
  }
  for (const [field, , kind, fallback = 0] of kitchenTools) {
    const savedCount = profile.toolQuantities?.[kind];
    fields[kind].value = field ? (profile[field] ? Math.max(1, savedCount ?? 1) : 0) : savedCount ?? fallback;
  }
  fields.stove.value = profile.stove ?? 'gas';
  fields.tableware.value = profile.tableware ?? 'porcelain';
  get('resume-kitchen').hidden = state.current?.phase !== 'cooking';
  kitchenPreview ??= sceneViewport(previewCamera);
  if (!kitchenPreview.figure.isConnected) get('kitchen-preview').append(kitchenPreview.figure);
  updateKitchenPreview();
}

function changeCookingView(view) {
  if (state.current?.phase !== 'cooking') return;
  state.current.cookingView = view;
  if (page !== 'planner') {
    showPage('planner', false);
    if (view === 'list') get('execution').scrollIntoView({ block: 'start' });
  } else {
    drawExecution();
  }
  get('switch-cooking-view').focus({ preventScroll: true });
  persist();
}

function cookingWorkbench(current, pending, queueOpen) {
  const stations = [...live.stations, ...kitchenAreas];
  const equipmentIds = new Set(live.stations.map(({ id }) => id));
  const prepIds = new Set(live.stations.filter(({ kind }) => ['board', 'sink', 'prep_bowl'].includes(kind))
    .map(({ id }) => id));
  const tasks = new Map(stations.map(({ id }) => [id, []]));
  for (const task of live.tasks) {
    const lanes = current.facts[task.id]?.lanes ?? task.startLanes ?? task.lanes;
    // Advance preparation is confirmed before the session and never occupies a station.
    if (!lanes.length && current.facts[task.id]?.status === 'done') continue;
    const equipment = lanes.filter((lane) => equipmentIds.has(lane));
    for (const id of equipment) tasks.get(id).push(task);
    if (lanes.some((lane) => prepIds.has(lane)) || (!equipment.length && !task.serving)) {
      tasks.get('备菜台').push(task);
    }
    if (task.serving) tasks.get('出餐台').push(task);
  }
  const openTasks = (id) => tasks.get(id).filter((task) =>
    !['done', 'cancelled'].includes(current.facts[task.id]?.status));
  const guide = cookingStepGuide(current, pending, (id) => select(firstStation.get(id) ?? '', true, id),
    { full: true, open: queueOpen });
  const attention = guide.rules;
  const orderedStations = [...stations].sort((a, b) =>
    (attention.stations.indexOf(a.kind) + 1 || 99) - (attention.stations.indexOf(b.kind) + 1 || 99));
  const firstStation = new Map();
  for (const { id } of orderedStations) {
    for (const task of tasks.get(id)) {
      if (!firstStation.has(task.id)) firstStation.set(task.id, id);
    }
  }
  liveSequence = { refresh: (now) => guide.refresh(now, sceneTask) };
  const byTask = new Map(pending.map((task) => [task.id, task]));
  const detail = el('section', { class: 'scene-detail', id: 'scene-detail', 'aria-label': '工位操作', tabindex: '-1' });
  const buttons = new Map();
  let previousSignature;
  let cue = {};
  let cueStation = '';

  function drawDetails() {
    const entries = sceneStation ? openTasks(sceneStation) : [];
    const task = byTask.get(sceneTask) ?? entries.find((item) => item.id === cue.id) ??
      entries.find((item) => current.facts[item.id]) ?? entries.find((item) => item.canStart) ?? entries[0];
    const list = stepList((id) => select(sceneStation, true, id), '该工位的其他步骤');
    const rest = entries.filter((item) => item.id !== task?.id);
    list.render(rest.map((item) => ({
      task: item,
      caption: current.facts[item.id] ? '查看计时' : '预计 ' + time(item.start),
    })));
    detail.replaceChildren(
      ...(sceneStation ? [el('h3', {}, sceneStation)] : []),
      task ? executionCard(task, current, true) :
        el('p', { class: 'muted' }, sceneStation ? '这个工位没有待做工序。' : '选择上方步骤或点一个工位。'),
      ...(rest.length ? [list.section] : []),
    );
  }
  function use(id, now) {
    const entries = tasks.get(id);
    const active = entries.filter((task) => ['running', 'paused'].includes(current.facts[task.id]?.status));
    const overdue = active.filter((task) => current.facts[task.id].status === 'running' &&
      current.facts[task.id].deadline <= now);
    if (overdue.length) {
      if (id === cueStation && cue.action === 'check') return ['due', '现在检查'];
      return overdue.some((task) => firstStation.get(task.id) === id)
        ? ['queued', '待检查'] : ['held', '同一步骤占用'];
    }
    if (active.some((task) => current.facts[task.id].status === 'running')) return ['busy', '使用中'];
    if (active.length) return ['paused', '暂停 · 占用'];
    if (entries.some((task) => current.facts[task.id]?.status === 'done' && !current.facts[task.id].prepared &&
      now - current.facts[task.id].end <= attention.completedMs)) {
      return ['complete', '刚完成'];
    }
    return entries.some((task) => task.canStart) ? ['ready', '可开始'] : ['idle', '空闲'];
  }
  function refresh(now, currentCue = {}) {
    cue = currentCue;
    cueStation = firstStation.get(cue.id) ?? '';
    const statuses = new Map();
    for (const [id, tile] of buttons) {
      const [kind, label] = use(id, now);
      statuses.set(id, kind);
      if (tile.dataset.status !== kind) {
        tile.dataset.status = kind;
        tile.querySelector('small').textContent = label;
        const badge = tile.querySelector('.station-alert');
        badge.hidden = !['due', 'complete'].includes(kind);
        badge.textContent = kind === 'complete' ? '✓' : '!';
      }
      tile.setAttribute('aria-pressed', String(id === sceneStation));
    }
    const signature = JSON.stringify([sceneStation, ...statuses]);
    if (signature !== previousSignature) {
      view.scene.setState(statuses, sceneStation);
      previousSignature = signature;
    }
  }
  function select(id, focus, taskId = '') {
    sceneStation = id;
    sceneTask = taskId;
    setDockExpanded(true);
    drawDetails();
    detail.parentElement.scrollTop = 0;
    refreshClocks();
    if (focus) detail.focus({ preventScroll: true });
  }

  function setDockExpanded(expanded) {
    sceneDockExpanded = expanded;
    steps.hidden = !expanded;
    dockToggle.textContent = expanded ? '收起工序' : '展开工序';
    dockToggle.setAttribute('aria-expanded', String(expanded));
  }

  const view = sceneViewport(cookingCamera, (id) => select(id, true), true);
  view.scene.setModel(stations, state.profile);
  const stationBar = el('div', { class: 'scene-stations', 'aria-label': '厨房工位', role: 'group' });
  for (const { id } of stations) {
    const tile = el('button', {
      type: 'button', class: 'scene-station', 'aria-pressed': 'false', 'aria-controls': 'scene-detail',
      'data-scene-station': id, click: () => select(id, false),
    }, el('strong', {}, id), el('small', {}),
    el('span', { class: 'station-alert', 'aria-hidden': 'true', hidden: '' }, '!'));
    buttons.set(id, tile);
    stationBar.append(tile);
  }
  if (!tasks.has(sceneStation)) sceneStation = '';
  drawDetails();
  const steps = el('div', { class: 'immersive-steps', tabindex: '0', id: 'immersive-steps',
    role: 'region', 'aria-label': '本餐工序' }, detail, guide.more);
  const dockToggle = button('', () => setDockExpanded(!sceneDockExpanded), 'secondary',
    { class: 'secondary dock-toggle', 'aria-controls': 'immersive-steps' });
  setDockExpanded(sceneDockExpanded);
  const section = el('div', { class: 'kitchen-workstations' }, view.figure,
    el('div', { class: 'immersive-dock' },
      guide.top,
      el('div', { class: 'immersive-dock-bar' }, stationBar, dockToggle), steps));
  return { section, refresh, resize: view.scene.resize };
}

function cookingList(current, pending, queueOpen) {
  const guide = cookingStepGuide(current, pending, (id) => open(id, true), { open: queueOpen });
  const byTask = new Map(pending.map((task) => [task.id, task]));
  const detail = el('section', {
    id: 'cooking-step-detail', class: 'step-inspector', 'aria-label': '工序详情', tabindex: '-1', hidden: '',
  });
  liveSequence = { refresh: (now) => guide.refresh(now, focusedCookingTask) };

  function open(id, focus) {
    const task = byTask.get(id);
    focusedCookingTask = task?.id ?? '';
    detail.hidden = !task;
    if (task) {
      detail.replaceChildren(executionCard(task, current, true), button('收起详情', () => {
        open('', false);
        refreshClocks();
        const row = [...guide.top.children, ...guide.more.querySelectorAll('.step-summary')]
          .find((item) => item.dataset.stepSummary === id);
        row?.focus({ preventScroll: true });
      }));
    } else {
      detail.replaceChildren();
    }
    if (focus) {
      refreshClocks();
      detail.focus({ preventScroll: true });
      detail.scrollIntoView({ block: 'nearest' });
    }
  }

  open(focusedCookingTask, false);
  return el('div', { class: 'cooking-queue' }, guide.top, detail, guide.more);
}

function placeExecution(execution, immersive) {
  const dialog = get('immersive-kitchen');
  if (immersive) {
    if (execution.parentNode !== dialog) dialog.append(execution);
    if (!dialog.open) {
      dialog.append(get('notice'));
      dialog.showModal();
    }
    cookingScene.resize();
  } else if (execution.parentNode === dialog) {
    dialog.close();
    get('execution-anchor').after(execution);
    document.body.append(get('notice'));
  }
}

function drawExecution() {
  const current = state.current;
  if (!current || current.phase !== 'cooking') return;
  live = computeFor('live', current);
  const pending = live.tasks.filter((task) => !['done', 'cancelled'].includes(current.facts[task.id]?.status));
  const completed = live.tasks.length - pending.length;
  const last = current.events.at(-1);
  const execution = get('execution');
  const threeDimensional = current.cookingView === '3d';
  const stepsSelector = threeDimensional ? '.immersive-dock > .step-sequence' : '.cooking-queue > .step-sequence';
  const previousSteps = execution.querySelector(stepsSelector);
  const previousLead = previousSteps?.firstElementChild?.dataset.stepSummary;
  const oldPositions = new Map([...positionsOf(previousSteps?.children ?? [])]
    .map(([row, bounds]) => [row.dataset.stepSummary, bounds]));
  const queueOpen = execution.querySelector(threeDimensional ? '.scene-queue' : '.cooking-queue > .step-rest')?.open;
  const focusAfterUpdate = execution.contains(document.activeElement) &&
    document.activeElement.closest('[data-timer-task]');
  if (sceneTask && !pending.some((task) => task.id === sceneTask)) {
    sceneTask = '';
    sceneStation = '';
    sceneDockExpanded = false;
  }
  const queue = threeDimensional ? null : cookingList(current, pending, queueOpen);
  cookingScene = threeDimensional ? cookingWorkbench(current, pending, queueOpen) : undefined;
  execution.hidden = false;
  execution.replaceChildren(el('section', { class: 'panel cooking-workbench' },
    el('header', { class: 'cooking-heading' },
    el('div', { class: 'heading' }, el('h2', {}, threeDimensional ? '3D 厨房' : '整桌做饭步骤'),
      el('div', { class: 'actions' },
        button(threeDimensional ? '切换到步骤列表' : '切换到 3D 厨房',
          () => changeCookingView(threeDimensional ? 'list' : '3d'), 'secondary', { id: 'switch-cooking-view' }),
        button(completed === live.tasks.length ? '保存并结束本餐' : '结束本餐', () => finishMeal(completed === live.tasks.length)))),
    metrics([['目标上桌', time(current.brief.target)], ['重新估算上桌', time(live.ready)],
      ['已完成步骤', completed + ' / ' + live.tasks.length]]),
    last ? el('p', { class: last.message === '确认完成' && !threeDimensional ? 'completion-alert' : 'muted last-cooking-event',
      'aria-live': 'polite' }, last.message === '确认完成' ? last.title + ' 已完成' : last.message + ' · ' + last.title) : null,
    ...(threeDimensional ? live.notes.map((note) => el('p', { class: 'warn' }, note)) : []),
    pending.length ? null : el('p', { class: 'good cooking-finished' }, '这桌菜的步骤都已完成，可以保存用餐记录。')),
    cookingScene?.section,
    queue,
    !threeDimensional && live.notes.length ? el('details', { class: 'step-rest' },
      el('summary', {}, '出菜提醒 · ' + live.notes.length + ' 项'),
      ...live.notes.map((note) => el('p', { class: 'warn' }, note))) : null,
    threeDimensional ? null : toolDock(current)));
  placeExecution(execution, threeDimensional && page === 'planner');
  if (!threeDimensional && selectedStation && live.stations.some((station) => station.id === selectedStation)) {
    showStation(selectedStation, current, false);
  }
  refreshClocks();
  const nextSteps = execution.querySelector(stepsSelector);
  if (nextSteps && oldPositions.size && previousLead !== nextSteps.firstElementChild?.dataset.stepSummary) {
    const moved = new Map();
    for (const row of nextSteps.children) {
      const before = oldPositions.get(row.dataset.stepSummary);
      if (before) moved.set(row, before);
    }
    animatePositions(moved, nextSteps);
  }
  if (focusAfterUpdate && !threeDimensional) {
    const target = focusedCookingTask ? get('cooking-step-detail') : queue.querySelector('.step-summary');
    target?.focus({ preventScroll: true });
  }
}

function finishMeal(completed) {
  const current = state.current;
  if (!completed && !window.confirm('还有步骤没有确认完成。是否结束并保留这次的进度记录？')) return;
  state.history.unshift({
    id: crypto.randomUUID(), date: Date.now(), ids: current.ids, brief: current.brief,
    completed, events: current.events,
  });
  state.history = state.history.slice(0, 24);
  state.current = null;
  placeExecution(get('execution'), false);
  cookingScene = undefined;
  liveSequence = undefined;
  renderCurrent();
  fill(defaults());
  persist();
  showPage('history');
}

function renderHistory() {
  const cards = state.history.map((item) =>
    el('article', { class: 'panel' },
      el('h2', {}, item.ids.map((id) => catalogById.get(id)?.name || id).join('、')),
      el('p', { class: 'muted' }, new Date(item.date).toLocaleString('zh-CN') +
        ' · ' + item.brief.people + ' 人 · ' + (item.completed ? '已完成' : '提前结束')),
      item.events.length ? el('details', {}, el('summary', {}, '查看执行记录'),
        el('ul', {}, ...item.events.map((event) =>
          el('li', {}, time(event.at) + ' · ' + event.message + ' · ' + event.title)))) : null,
      el('div', { class: 'actions' },
        button('记录这餐', () => openPostForMeal(item)),
        button('再做这桌菜', () => {
        if (state.current?.phase === 'cooking') return notify('请先结束正在进行的这餐。');
        fill({ ...item.brief, target: Date.now() + 75 * minutesMs, locked: item.ids });
        showPage('planner');
        form.scrollIntoView();
      }))));
  get('history-list').replaceChildren(...(cards.length ? cards :
    [el('p', { class: 'panel muted' }, '结束一顿饭后，这里会保留菜单和执行记录。')]));
}

get('timer-form').addEventListener('submit', (event) => {
  event.preventDefault();
  const fields = event.currentTarget.elements;
  const seconds = Number(fields.minutes.value) * 60 + Number(fields.seconds.value);
  if (!Number.isInteger(seconds) || seconds < 1 || seconds > 43200) {
    get('timer-error').textContent = '请输入 1 秒至 720 分钟。';
    return;
  }
  get('timer-dialog').close();
  if (editingTimer.guided) startGuideTimer(seconds);
  else if (editingTimer.active) taskAction(editingTimer.id, 'retime', seconds);
  else if (state.current?.phase === 'cooking') {
    state.current.durations[editingTimer.id] = seconds;
    drawExecution();
    persist();
  }
});

get('timer-cancel').addEventListener('click', () => get('timer-dialog').close());
for (const tab of document.querySelectorAll('[data-page]')) tab.addEventListener('click', () => { if (tab.dataset.page === 'journal') photoOnly = false;
  if (tab.dataset.page === 'library') recipeFilter = '全部';
  showPage(tab.dataset.page); });
get('sample').addEventListener('click', () => {
  fill({ ...defaults(), people: 3, count: 4, request: '我们一家三口，做番茄炒蛋、清炒西兰花、番茄鸡蛋汤和米饭。',
    locked: ['egg', 'broccoli', 'soup', 'rice'] });
  notify('晚餐条件已填好，点击生成菜单和计划。');
});
get('choose').addEventListener('click', () => showPage('library'));
get('use-selection').addEventListener('click', () => {
  if (state.current?.phase === 'cooking') return notify('请先结束正在进行的这餐。');
  controls.count.value = selected.size;
  showPage('planner');
  form.scrollIntoView();
});
get('search').addEventListener('input', () => { libraryLimit = 24; renderLibrary(); });
get('more-recipes').addEventListener('click', () => {
  const previousLimit = libraryLimit;
  libraryLimit += 24;
  renderLibrary({ motion: true, previousLimit });
});
form.addEventListener('submit', generate);
for (const name of checkFields) controls[name].addEventListener('change', renderKitchenSummary);

async function init() {
  fill(defaults());
  const files = ['recipe_library.json', 'recipe_localizations.json', 'recipe_covers.json'];
  const [recipes, translation, covers] = await Promise.all(files.map(async (file) => {
    const response = await fetch('/assets/' + file);
    if (!response.ok) throw new Error('菜谱文件加载失败。');
    return response.text();
  }));
  catalog = compute('init', { recipes, translation, covers });
  catalogById = new Map(catalog.map((dish) => [dish.id, dish]));
  wheelDishes = ['noodle', 'fish', 'egg', 'cucumber'].map((id) => {
    const dish = catalogById.get(id);
    const imageElement = photo(dish);
    if (!imageElement) return null;
    imageElement.loading = 'eager';
    imageElement.alt = '';
    return { id, name: dish.name, imageElement };
  }).filter(Boolean);
  get('wheel-prev').hidden = get('wheel-next').hidden = wheelDishes.length < 2;
  turnRecipeWheel();
  const heroDishes = {
    planner: 'fish', design: 'egg', calendar: 'rice', journal: 'cucumber', profile: 'noodle', kitchen: 'soup', history: 'broccoli',
  };
  for (const [section, id] of Object.entries(heroDishes)) {
    const image = photo(catalogById.get(id));
    if (!image) continue;
    image.alt = '';
    get(section + '-page').querySelector('.page-heading').append(
      el('div', { class: 'section-cover', 'aria-hidden': 'true' },
        el('span', { class: 'section-cover-image' }, image)));
  }

  const service = get('service');
  service.textContent = '菜谱已就绪';
  json('/demo/health').then((health) => {
    modelAvailable = health.configured;
  }).catch(() => {});
  try {
    const workspace = await json('/web/workspace', { headers: workspaceHeaders });
    revision = workspace.revision;
    if (workspace.state) state = { ...state, ...workspace.state };
    if (!state.current) fill(defaults());
    if (state.current) {
      fill(state.current.brief);
      plan = computeFor('plan', state.current, { now: state.current.startedAt || Date.now() });
      renderCurrent();
    }
  } catch (error) {
    notify('读取上次进度失败。' + error.message);
  }

  canGenerate = true;
  get('generate').disabled = false;
  get('calendar-date').value = dateInput(new Date()).slice(0, 10);
  renderHome();
  renderLibrary();
  renderHistory();
  if (page === 'kitchen') renderKitchen();
  setInterval(() => { refreshClocks(); refreshGuideClock(); }, 1000);
  setInterval(() => {
    if (state.current?.phase === 'cooking' && page === 'planner' && !get('timer-dialog').open) {
      drawExecution();
    }
  }, 60_000);
}
const tableChoices = ['rice', 'egg', 'fish', 'cucumber', 'noodle', 'broccoli'];
const tableSelection = new Set(['rice', 'egg', 'fish', 'cucumber']);

function placeDish(id) {
  const adding = !tableSelection.has(id);
  const picker = get('table-picker');
  const control = picker.querySelector('[data-table-choice="' + id + '"]');
  const source = (control.querySelector('img') ?? control).getBoundingClientRect();
  const stage = get('table-builder');
  const table = get('table-dishes');
  const positions = positionsOf(table.children);
  const existingGhost = stage.querySelector('[data-returning-dish="' + id + '"]');
  existingGhost?.remove();
  const animate = !matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (adding) tableSelection.add(id);
  else {
    tableSelection.delete(id);
    if (animate) {
      const visual = get('table-dishes').querySelector('[data-plate="' + id + '"] .plate-rim');
      if (visual) returnPlate(visual, stage, source, id);
    }
  }
  renderTable(adding && animate ? { id, source } : undefined);
  animatePositions(positions, table);
}

function plateOffsets(from, to) {
  return {
    x: (from.left + from.width / 2) - (to.left + to.width / 2),
    y: (from.top + from.height / 2) - (to.top + to.height / 2),
    scale: Math.max(.15, Math.min(.6, from.width / to.width)),
  };
}

function returnPlate(visual, stage, source, id) {
  const current = visual.getBoundingClientRect();
  const bounds = stage.getBoundingClientRect();
  const ghost = visual.cloneNode(true);
  ghost.classList.add('table-plate-ghost');
  ghost.setAttribute('aria-hidden', 'true');
  ghost.dataset.returningDish = id;
  ghost.style.left = (current.left - bounds.left) + 'px';
  ghost.style.top = (current.top - bounds.top) + 'px';
  ghost.style.width = current.width + 'px';
  ghost.style.height = current.height + 'px';
  stage.append(ghost);
  const { x, y, scale } = plateOffsets(source, current);
  const animation = ghost.animate([
    { opacity: 1, transform: 'none' },
    { opacity: .9, transform: 'translate(' + x * .5 + 'px,' + (y * .5 - 16) + 'px) scale(.66) rotate(12deg)', offset: .56 },
    { opacity: 0, transform: 'translate(' + x + 'px,' + y + 'px) scale(' + scale + ') rotate(25deg)' },
  ], { duration: 470, easing: 'cubic-bezier(.35,.04,.22,1)' });
  const clean = () => ghost.remove();
  animation.finished.then(clean, clean);
}

function renderTable(arrival) {

  const picker = get('table-picker');
  if (!picker.children.length) {
    picker.replaceChildren(...tableChoices.map((id) => {
      const dish = catalogById.get(id);
      const image = photo(dish, 'picker-photo');
      if (image) image.alt = '';
      return el('button', {
        type: 'button', class: 'pick-dish', 'data-table-choice': id, click: () => placeDish(id),
      }, image, el('span', { class: 'pick-name' }, dish.name),
      el('span', { class: 'pick-mark', 'aria-hidden': 'true' }, '＋'));
    }));
  }
  for (const control of picker.children) {
    const selected = tableSelection.has(control.dataset.tableChoice);
    control.setAttribute('aria-pressed', String(selected));
    control.querySelector('.pick-mark').textContent = selected ? '✓' : '＋';
  }

  const plateZone = get('table-dishes');
  plateZone.classList.toggle('is-empty', !tableSelection.size);
  const plates = new Map([...plateZone.children].map((plate) => [plate.dataset.plate, plate]));
  for (const [id, plate] of plates) if (!tableSelection.has(id)) plate.remove();
  for (const id of tableSelection) {
    if (plates.has(id)) continue;
    const dish = catalogById.get(id);
    const image = photo(dish, 'plate-photo');
    if (image) image.alt = '';
    const visual = el('span', { class: 'plate-rim' }, image ||
      el('span', { class: 'plate-missing', 'aria-hidden': 'true' }, dish.kind));
    const plate = el('button', {
      type: 'button', class: 'table-plate', 'data-plate': id,
      'aria-label': '移走' + dish.name,
      click: () => { placeDish(id); picker.querySelector('[data-table-choice="' + id + '"]').focus(); },
    }, visual, el('span', { class: 'plate-caption' }, dish.name));
    plateZone.append(plate);
    if (id === arrival?.id) {
      const { x, y, scale } = plateOffsets(arrival.source, visual.getBoundingClientRect());
      plate.classList.add('table-plate-moving');
      const animation = visual.animate([
        { opacity: .55, transform: 'translate(' + x + 'px,' + y + 'px) scale(' + scale + ') rotate(27deg)' },
        { opacity: 1, transform: 'translate(' + x * .39 + 'px,' + (y * .31 - 23) + 'px) scale(.87) rotate(-10deg)', offset: .66 },
        { opacity: 1, transform: 'none' },
      ], { duration: 530, easing: 'cubic-bezier(.23,.65,.26,1)' });
      const settle = () => plate.classList.remove('table-plate-moving');
      animation.finished.then(settle, settle);
    }

  }

  get('place-meal').disabled = !tableSelection.size;
  get('table-count').textContent = tableSelection.size
    ? tableSelection.size + ' 道菜已上桌'
    : '选一道菜，开始摆桌';
}

get('place-meal').addEventListener('click', () => {
  if (!tableSelection.size) return;
  prepareFrom({ ids: [...tableSelection] });
});

function recipePhoto(dish, click) {
  const image = photo(dish);
  return image ? el('button', { type: 'button', class: 'recipe-photo',
    click, 'aria-label': '查看' + dish.name }, image) : el('div', { class: 'placeholder-photo' }, dish.kind);
}

function renderHome() {
  if (catalog.length) renderTable();
  get('resume-home').hidden = state.current?.phase !== 'cooking';
  const picks = ['egg', 'fish', 'noodle', 'cucumber'].map((id) => catalogById.get(id)).filter(Boolean);
  get('featured-recipes').replaceChildren(...picks.map((dish) =>
    el('article', { class: 'recipe' },
      recipePhoto(dish, () => showRecipe(dish.id)),
      el('div', { class: 'card-copy' },
        button(dish.name, () => showRecipe(dish.id), 'card-title'),
        el('p', { class: 'meta' }, dish.kind + ' · 约 ' + dish.minutes + ' 分钟')))));
}

function recipeServingControl(id, input) {
  const label = el('label', { class: 'recipe-people' }, '用餐人数');
  const people = el('input', { type: 'number', min: '1', max: '16', value: input.brief.people });
  people.addEventListener('change', () => {
    if (!people.checkValidity() || !people.value) return;
    const portions = Number(people.value);
    showRecipe(id, null, { ...input, brief: { ...input.brief, people: portions } });
  });
  label.append(people);
  return label;
}

function cookingHistory() {
  const counts = {};
  for (const meal of state.history.filter((item) => item.completed).slice(0, 12)) {
    for (const id of meal.ids) counts[id] = (counts[id] || 0) + 1;
  }
  return counts;
}

function renderProfile() {
  const profile = defaults();
  const fields = get('profile-form').elements;
  for (const name of ['taste', 'avoid', 'spoon', 'cooks', 'burners']) fields[name].value = profile[name] ?? '';
  for (const name of checkFields) fields[name].checked = profile[name];
  get('favorites-count').textContent = state.favorites.length + ' 道已收藏';
}

const mealTemplates = [
  { slot: '早餐', title: '简单中式早餐', ids: ['rice', 'steam_egg', 'cucumber'], image: 'recipe-cucumber.jpg' },
  { slot: '午餐', title: '家常米饭搭配', ids: ['rice', 'egg', 'broccoli'], image: 'recipe-egg.jpg' },
  { slot: '晚餐', title: '清蒸鱼与时蔬', ids: ['rice', 'fish', 'broccoli'], image: 'recipe-fish.jpg' },
];
const dishNames = (ids) => ids.map((id) => catalogById.get(id)?.name || id).join('、');
const dayString = () => dateInput(new Date()).slice(0, 10);

function prepareFrom(idea, date) {
  if (state.current?.phase === 'cooking') return notify('请先结束正在进行的这餐。');
  const when = date ? new Date(date + 'T' + ({ 早餐: '08:00', 午餐: '12:00', 晚餐: '18:30' }[idea.slot])) : null;
  const brief = { ...defaults(), ...(idea.brief || {}), count: idea.ids.length,
    locked: idea.ids, target: when?.getTime() > Date.now() ? when.getTime() : Date.now() + 75 * minutesMs,
    steamer: idea.ids.includes('fish') || idea.ids.includes('steam_egg') || defaults().steamer };
  fill(brief);
  showPage('planner');
  form.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

function renderDesign() {
  get('meal-templates').replaceChildren(...mealTemplates.map((idea) =>
    el('article', { class: 'panel template' },
      el('img', { class: 'post-photo', src: '/assets/' + idea.image, alt: idea.title }),
      el('p', { class: 'caption' }, idea.slot),
      el('h2', {}, idea.title),
      el('p', { class: 'meta' }, dishNames(idea.ids)),
      el('div', { class: 'actions' },
        button('安排这餐', () => prepareFrom(idea), 'primary'),
        button('加入膳食计划', () => scheduleMeal(idea))))));
}

function scheduleMeal(selection) {
  scheduledMeal = selection;
  const fields = get('schedule-form').elements;
  fields.date.value = page === 'calendar' ? get('calendar-date').value : dayString();
  fields.slot.value = selection.slot || '晚餐';
  get('schedule-dialog').showModal();
}

function renderCalendar() {
  const date = get('calendar-date').value || dayString();
  get('calendar-board').replaceChildren(...mealTemplates.map((idea) => {
    const key = date + '/' + idea.slot;
    const stored = state.calendar[key];
    return el('article', { class: 'panel' },
      el('h2', {}, idea.slot),
      el('p', { class: 'muted' }, stored ? dishNames(stored.ids) : '这餐还没有安排。'),
      el('div', { class: 'actions' },
        stored ? button('安排这餐', () => prepareFrom(stored, date), 'primary') :
          button('采用' + idea.title, () => scheduleMeal(idea)),
        stored ? button('移除', () => {
          delete state.calendar[key];
          persist();
          renderCalendar();
        }) : null));
  }));
}

function openGuide(id, input) {
  guideId = id;
  state.guides[id] ??= { brief: input.brief, ids: input.ids, index: 0 };
  persist();
  get('recipe-dialog').close();
  renderGuide();
  get('guided-dialog').showModal();
}

function startGuideTimer(seconds) {
  const draft = state.guides[guideId];
  if (!draft) return;
  draft.deadline = Date.now() + seconds * 1000;
  draft.timerStep = draft.index;
  delete draft.remaining;
  persist();
  renderGuide();
}

function refreshGuideClock() {
  if (!get('guided-dialog').open) return;
  const draft = state.guides[guideId];
  const clock = get('guided-clock');
  if (!draft || !clock) return;
  if (draft.deadline) {
    const remaining = Math.max(0, draft.deadline - Date.now());
    clock.textContent = remaining ? '剩余 ' + formatRemaining(remaining) : '时间到，请检查实际状态。';
  } else if (draft.remaining != null) {
    clock.textContent = '暂停 · ' + formatRemaining(draft.remaining);
  }
}

function renderGuide(delta = 0) {
  const draft = state.guides[guideId];
  const dish = computeFor('recipe', draft, { id: guideId, spoon: state.profile.spoon });
  const step = dish.directions[draft.index];
  const estimate = step.minutes || Math.max(1, Math.round(dish.minutes / dish.directions.length));
  const timerActive = draft.deadline || draft.remaining != null;
  const changeStep = (delta) => {
    draft.index += delta;
    persist();
    renderGuide(delta);
  };
  const content = get('guided-content');
  content.replaceChildren(
    el('h2', { id: 'guided-title' }, dish.name),
    el('p', { class: 'meta' }, '第 ' + (draft.index + 1) + ' / ' + dish.directions.length + ' 步'),
    el('progress', { class: 'guided-progress', 'aria-label': '做菜步骤进度',
      value: draft.index + 1, max: dish.directions.length }),
    el('div', { class: 'guided-stage', style: delta ? '--guide-shift:' + (delta * 16) + 'px' : null },
      el('h3', { tabindex: '-1' }, step.title),
      el('p', { class: 'guided-step' }, step.detail),
      step.image ? el('img', { class: 'guided-image', src: '/assets/' + step.image, alt: step.title }) : null),

    el('div', { class: 'guided-timer' },
      timerActive && draft.timerStep != null
        ? el('p', { class: 'meta' }, dish.directions[draft.timerStep]?.title || step.title)
        : null,
      el('div', { id: 'guided-clock', class: 'clock' }, timerActive ? '' : '步骤建议 ' + estimate + ' 分钟'),
      el('div', { class: 'actions' },
        timerActive ? button(draft.deadline ? '暂停计时' : '继续计时', () => {
          if (draft.deadline) {
            draft.remaining = Math.max(0, draft.deadline - Date.now());
            delete draft.deadline;
          } else {
            draft.deadline = Date.now() + draft.remaining;
            delete draft.remaining;
          }
          persist();
          renderGuide();
        }) : button('开始计时', () => startGuideTimer(estimate * 60), 'primary'),
        button('修改时长', () => {
          editingTimer = { guided: true };
          const fields = get('timer-form').elements;
          const seconds = draft.deadline ? Math.max(1, Math.ceil((draft.deadline - Date.now()) / 1000)) :
            draft.remaining == null ? estimate * 60 : Math.max(1, Math.ceil(draft.remaining / 1000));
          get('timer-title').textContent = '设置单菜计时';
          get('timer-error').textContent = '';
          fields.minutes.value = Math.floor(seconds / 60);
          fields.seconds.value = seconds % 60;
          get('timer-dialog').showModal();
        }),
        timerActive ? button('取消计时', () => {
          delete draft.deadline;
          delete draft.remaining;
          persist();
          renderGuide();
        }) : null)),
    el('details', { class: 'shopping' }, el('summary', {}, '查看食材和用量'), amounts(dish.ingredients)),
    el('div', { class: 'actions' },
      draft.index > 0 ? button('上一步', () => changeStep(-1)) : null,
      draft.index + 1 < dish.directions.length ? button('这步完成，下一步', () => changeStep(1), 'primary') :
        button('完成跟做', () => {
          delete state.guides[guideId];
          persist();
          get('guided-dialog').close();
          notify('已完成这道菜的跟做。');
        }, 'primary')));
  if (delta) content.querySelector('.guided-stage h3').focus();
  refreshGuideClock();
}

let photoDatabase;
const photoUrls = new Map();
function openPhotoDatabase() {
  photoDatabase ??= new Promise((resolve, reject) => {
    const request = indexedDB.open('zhiwei-kitchen-photos', 1);
    request.onupgradeneeded = () => request.result.createObjectStore('photos');
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error('照片存储暂不可用。'));
  });
  return photoDatabase;
}

async function usePhotoStore(mode, action) {
  const db = await openPhotoDatabase();
  return new Promise((resolve, reject) => {
    const tx = db.transaction('photos', mode);
    const request = action(tx.objectStore('photos'));
    tx.oncomplete = () => resolve(request.result);
    tx.onabort = tx.onerror = () => reject(new Error('照片读写失败。'));
  });
}

async function storePhoto(file, id) {
  if (!file.type.startsWith('image/') || file.size > 16 * 1024 * 1024) {
    throw new Error('请选择 16 MB 以内的图片。');
  }
  const bitmap = await createImageBitmap(file);
  const ratio = Math.min(1, 1024 / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(bitmap.width * ratio));
  canvas.height = Math.max(1, Math.round(bitmap.height * ratio));
  canvas.getContext('2d').drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', .82));
  if (!blob) throw new Error('图片格式无法处理。');
  await usePhotoStore('readwrite', (store) => store.put(blob, id));
}

async function photoUrl(id) {
  if (!photoUrls.has(id)) {
    const blob = await usePhotoStore('readonly', (store) => store.get(id));
    if (!blob) throw new Error('此浏览器找不到这张照片。');
    photoUrls.set(id, URL.createObjectURL(blob));
  }
  return photoUrls.get(id);
}

function openPostForMeal(item) {
  const post = get('post-form');
  post.reset();
  post.dataset.meal = item.id || String(item.date);
  post.elements.title.value = ('做过 ' + dishNames(item.ids)).slice(0, 50);
  photoOnly = false;
  showPage('journal');
  post.elements.body.focus();
}

function renderJournal() {
  const form = get('post-form');
  form.hidden = photoOnly;
  const layout = form.parentElement;
  layout.classList.toggle('album', photoOnly);
  get('journal-title').textContent = photoOnly ? '美食相册' : '厨房动态';
  get('journal-title').nextElementSibling.textContent = photoOnly
    ? '浏览你为每一餐保存的成品照片。' : '记录做菜心得，给成品照片留个位置。';
  const posts = state.posts.filter((post) => !photoOnly || post.photo);
  const topics = photoOnly ? null : el('section', { class: 'panel' },
    el('h2', {}, '热门话题'),
    el('h3', {}, '一口锅怎么安排一桌菜？'),
    el('p', { class: 'meta' }, '先安排不用占锅的备菜。电饭锅工作时，还可以继续切配。'),
    button('试着排一桌', () => showPage('planner'), 'text-action'));
  const content = [
    topics,
    photoOnly ? el('div', { class: 'actions album-toolbar' }, button('返回厨房动态', () => { photoOnly = false; renderJournal(); })) : null,
    ...posts.map((post) => {
      const image = post.photo ? el('img', { class: 'post-photo', alt: post.title, hidden: '' }) : null;
      if (image) photoUrl(post.id).then((url) => { image.src = url; image.hidden = false; }).catch(() => {});
      return el('article', { class: 'panel' },
        el('h2', {}, post.title),
        el('p', { class: 'meta' }, new Date(post.at).toLocaleString('zh-CN')),
        post.body ? el('p', { class: 'post-text' }, post.body) : null,
        image,
        el('div', { class: 'actions' },
          button('复制分享文字', async () => {
            try {
              await navigator.clipboard.writeText([post.title, post.body].filter(Boolean).join('\n'));
              notify('已复制，可以发给朋友。');
            } catch (_) { notify('复制失败，请选中文字后手动复制。'); }
          }),
          post.photo ? button('下载照片', async () => {
            try {
              const link = el('a', { href: await photoUrl(post.id), download: '知味厨房照片.jpg' });
              link.click();
            } catch (error) { notify(error.message); }
          }) : null,
          button('删除', async () => {
            if (!window.confirm('删除这条动态？')) return;
            try {
              if (post.photo) await usePhotoStore('readwrite', (store) => store.delete(post.id));
              if (photoUrls.has(post.id)) URL.revokeObjectURL(photoUrls.get(post.id));
              photoUrls.delete(post.id);
              state.posts = state.posts.filter((entry) => entry.id !== post.id);
              persist();
              renderJournal();
            } catch (error) { notify(error.message); }
          })));
    }),
    posts.length ? null : el('p', { class: 'panel muted' }, photoOnly ? '还没有保存成品照片。' : '还没有发布厨房动态。'),
  ];
  get('journal-list').replaceChildren(...content.filter(Boolean));
}

get('home-search').addEventListener('submit', (event) => {
  event.preventDefault();
  recipeFilter = '全部';
  get('search').value = event.currentTarget.elements.query.value;
  libraryLimit = 24;
  showPage('library');
});
get('immersive-kitchen').addEventListener('cancel', (event) => {
  event.preventDefault();
  changeCookingView('list');
});
window.addEventListener('resize', () => {
  if (get('immersive-kitchen').open) cookingScene?.resize();
});
get('cooking-view-form').addEventListener('submit', (event) => {
  event.preventDefault();
  get('cooking-view-dialog').close();
  startCooking(event.submitter?.value === '3d' ? '3d' : 'list');
});
get('cooking-view-cancel').addEventListener('click', () => get('cooking-view-dialog').close());
get('kitchen-form').addEventListener('input', updateKitchenPreview);
get('kitchen-form').addEventListener('submit', (event) => {
  event.preventDefault();
  const settings = kitchenSettings(event.currentTarget.elements);
  Object.assign(state.profile, settings);
  for (const name of ['cooks', 'burners']) controls[name].value = settings[name];
  for (const name of checkFields) controls[name].checked = settings[name];
  planToolQuantities = settings.toolQuantities;
  renderKitchenSummary();
  persist();
  notify('已保存厨房设置，下次生成计划时会使用。');
});
get('resume-kitchen').addEventListener('click', () => changeCookingView('3d'));
get('profile-form').addEventListener('submit', (event) => {
  event.preventDefault();
  const fields = event.currentTarget.elements;
  state.profile = {
    ...state.profile,
    taste: fields.taste.value.trim(), avoid: fields.avoid.value.trim(),
    spoon: Number(fields.spoon.value) || undefined,
    cooks: Number(fields.cooks.value), burners: Number(fields.burners.value),
    ...Object.fromEntries(checkFields.map((name) => [name, fields[name].checked])),
  };
  controls.avoid.value = state.profile.avoid;
  controls.cooks.value = state.profile.cooks;
  controls.burners.value = state.profile.burners;
  for (const name of checkFields) controls[name].checked = state.profile[name];
  planToolQuantities = state.profile.toolQuantities ?? {};
  renderKitchenSummary();
  persist();
  notify('已保存厨房设置。');
});
get('favorites-link').addEventListener('click', () => {
  recipeFilter = '收藏';
  get('search').value = '';
  showPage('library');
});
get('album-link').addEventListener('click', () => { photoOnly = true; showPage('journal'); });
get('calendar-date').addEventListener('change', renderCalendar);
get('schedule-cancel').addEventListener('click', () => get('schedule-dialog').close());
get('schedule-form').addEventListener('submit', (event) => {
  event.preventDefault();
  if (!scheduledMeal) return;
  const fields = event.currentTarget.elements;
  const date = fields.date.value;
  const slot = fields.slot.value;
  const key = date + '/' + slot;
  if (state.calendar[key] && !window.confirm('这餐已有安排，是否替换？')) return;
  state.calendar[key] = { ...scheduledMeal, slot };
  persist();
  get('schedule-dialog').close();
  get('calendar-date').value = date;
  showPage('calendar');
});
get('post-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const form = event.currentTarget;
  const submit = form.querySelector('[type=submit]');
  const title = form.elements.title.value.trim();
  if (!title) return notify('请写下这顿饭的标题。');
  const file = form.elements.photo.files[0];
  const id = crypto.randomUUID();
  submit.disabled = true;
  try {
    if (file) await storePhoto(file, id);
    state.posts.unshift({ id, title, body: form.elements.body.value.trim(),
      photo: Boolean(file), meal: form.dataset.meal || null, at: Date.now() });
    form.reset();
    delete form.dataset.meal;
    persist();
    renderJournal();
    notify('已保存这餐的记录。');
  } catch (error) {
    notify(error.message);
  } finally {
    submit.disabled = false;
  }
});

init().catch((error) => {
  get('service').textContent = '加载失败';
  notify(error.message);
});
