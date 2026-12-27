'use strict';

const get = (id) => document.getElementById(id);
const form = get('meal-form');
const controls = form.elements;
const pages = ['home', 'planner', 'library', 'design', 'calendar', 'journal', 'profile', 'kitchen', 'history'];
const numberFields = ['people', 'count', 'budget', 'cooks', 'burners'];
const checkFields = ['wok', 'rice', 'steamer', 'oven', 'microwave'];
const stateKey = 'zhiwei-desktop-workspace';
const lightingKey = 'wechef-kitchen-lighting';
const workspace = localStorage.getItem(stateKey) || crypto.randomUUID();
localStorage.setItem(stateKey, workspace);
const workspaceHeaders = { 'X-Kitchen-Workspace': workspace };
const clockFormat = new Intl.DateTimeFormat('zh-CN', { hour: '2-digit', minute: '2-digit', hour12: false });
const currency = new Intl.NumberFormat('zh-CN', { style: 'currency', currency: 'CNY', maximumFractionDigits: 2 });

let catalog = [];
const publishedExamples = {
  chicken: 'kung_pao',
  greens: 'htc_92f286f58f84ff0a18',
  soup: 'htc_414f79bd9c044d7a0e',
  rice: 'htc_65d4c06a5b4800be6a',
  teaEgg: 'htc_c75ae014f76e19cdf4',
  oats: 'htc_0f850528c9848307d3',
  shrimp: 'htc_61ffbcb05ceb03ee31',
  cucumber: 'htc_f5e44764c05423961b',
};
let libraryCatalog = [];
let updatedRecipeIds = new Set();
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
let savedLibraryScroll = 0;

/* Wechef V2 UI state */
let kitchenLighting = localStorage.getItem(lightingKey) || 'morning';
if (!['morning', 'dusk', 'night'].includes(kitchenLighting)) kitchenLighting = 'morning';
let homeKitchen = null;
let lastDelayDiff = null; // { title, deltaLabel, beforeReady, afterReady, shifted: [{label, from, to, delta}], unaffected: [] }
let dockCollapsed = false;
let dockMobileExpanded = false;
let lastKitchenSavedSignature = '';

const time = (ms) => clockFormat.format(ms);
const minutesMs = 60_000;
const money = (cents) => currency.format(cents / 100);
const isMobileViewport = () => window.matchMedia('(max-width: 760px)').matches;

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

function setGlobalLighting(mode) {
  if (!['morning', 'dusk', 'night'].includes(mode)) return;
  kitchenLighting = mode;
  localStorage.setItem(lightingKey, mode);
  for (const btn of document.querySelectorAll('[data-lighting]')) {
    btn.setAttribute('aria-pressed', String(btn.dataset.lighting === mode));
  }
  const labelMap = { morning: '清晨', dusk: '傍晚', night: '夜间' };
  for (const btn of document.querySelectorAll('[data-mobile-light]')) {
    btn.textContent = labelMap[mode];
  }
  homeKitchen?.scene?.setLighting?.(mode);
  kitchenPreview?.scene?.setLighting?.(mode);
  cookingScene?.setLighting?.(mode);
}

function syncHeaderChrome() {
  document.body.dataset.activePage = page;
  document.body.classList.toggle('is-scrolled', window.scrollY > 16);
}
window.addEventListener('scroll', syncHeaderChrome, { passive: true });
syncHeaderChrome();

function showPage(next, scroll = true) {
  page = next;
  for (const name of pages) get(name + '-page').hidden = name !== next;
  for (const tab of document.querySelectorAll('[data-page]')) {
    if (tab.dataset.page === next) tab.setAttribute('aria-current', 'page');
    else tab.removeAttribute('aria-current');
  }

  if (next === 'home') renderHome();
  if (next === 'library') renderLibrary();
  if (next === 'history') renderHistory();
  if (next === 'design') renderDesign();
  if (next === 'calendar') renderCalendar();
  if (next === 'journal') renderJournal();
  if (next === 'profile') renderProfile();
  if (next === 'kitchen') renderKitchen();
  if (next === 'planner' && state.current?.phase === 'cooking') drawExecution();
  if (scroll) window.scrollTo({ top: 0, behavior: 'instant' });
  syncHeaderChrome();
  document.querySelector('.top nav [aria-current]')?.scrollIntoView({
    inline: 'center',
    block: 'nearest',
    behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
  });
}

function dateInput(date) {
  const local = new Date(date.getTime() - date.getTimezoneOffset() * minutesMs);
  return local.toISOString().slice(0, 16);
}

function defaults() {
  return {
    people: '', count: '', budget: 80, scene: '家常', cooks: 1, burners: 1,
    request: '', avoid: '', inventory: '', wok: true, rice: true, steamer: false,
    oven: false, microwave: false, ...state.profile,
    target: Date.now() + 75 * minutesMs, locked: [],
  };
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
  else if (!updatedRecipeIds.has(dish.id)) return notify('这道菜尚未更新，请选择已更新的菜谱安排本餐。');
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
  plate.setAttribute('aria-label', '查看' + dish.name + '的做法');
  plate.replaceChildren(el('span', { class: 'wheel-dish-cover' }, dish.imageElement));
  get('wheel-name').textContent = dish.name;
  const wheelIndex = get('wheel-index');
  if (wheelIndex) wheelIndex.textContent = (index + 1) + ' / ' + count;
}

get('wheel-prev').addEventListener('click', () => turnRecipeWheel(-1));
get('wheel-next').addEventListener('click', () => turnRecipeWheel(1));
get('wheel-dish').addEventListener('click', () => {
  const count = wheelDishes.length;
  if (count) showRecipe(wheelDishes[(wheelTurn % count + count) % count].id);
});

function renderLibrary({ previousLimit = 0 } = {}) {
  const term = get('search').value.trim().toLowerCase();
  const exact = ['减脂', '减脂餐', '非减脂', '非减脂餐', '低卡', '低热量', '素食', '素食餐'].includes(term);
  const filtered = libraryCatalog.filter((dish) => {
    const category = recipeFilter === '全部' ||
      (recipeFilter === '收藏' ? state.favorites.includes(dish.id) : (dish.category || dish.kind) === recipeFilter);
    if (exact) return category && dish.catalogFilters.includes(term);
    return category && [dish.name, dish.originalName, dish.category || dish.kind, dish.origin,
      ...dish.tags, ...(dish.searchNames || [])].join(' ').toLowerCase().includes(term);
  });
  const filters = get('library-filters');
  if (!filters.children.length) {
    filters.replaceChildren(...['全部', '主食', '荤菜', '素菜', '汤', '甜点', '饮品', '收藏']
      .map((filter) => button(filter, () => {
        if (recipeFilter === filter) return;
        recipeFilter = filter;
        libraryLimit = 24;
        renderLibrary();
      }, 'category-filter', { 'data-filter': filter })));
  }
  for (const filter of filters.children) {
    filter.setAttribute('aria-pressed', String(filter.dataset.filter === recipeFilter));
  }

  get('library-count').textContent = filtered.length + ' 道菜';
  get('more-recipes').hidden = filtered.length <= libraryLimit;
  updateLibrarySelection();
  const cards = filtered.slice(previousLimit, libraryLimit).map((dish) => {
    const picked = selected.has(dish.id);
    const choose = el('button', {
      type: 'button', class: 'recipe-pick', 'aria-pressed': String(picked),
      'aria-label': dish.name + '，选入或移出本餐', click: (event) => toggleDish(dish, event.currentTarget),
    },
    el('span', { class: 'recipe-pick-label' }, picked ? '已选 · 移除' : '选入本餐'));
    return el('article', { class: 'recipe' },
      recipePhoto(dish, () => showRecipe(dish.id)),
      el('div', { class: 'card-copy' },
        button(dish.name, () => showRecipe(dish.id), 'card-title'),
        el('p', { class: 'meta' }, dish.origin || dish.kind),
        el('div', { class: 'recipe-card-footer' },
          el('span', { class: 'recipe-time' }, '约 ' + dish.minutes + ' 分钟'),
          choose)));
  });
  const list = get('recipe-list');
  if (previousLimit) list.append(...cards);
  else list.replaceChildren(...(cards.length ? cards : [el('p', { class: 'meta' },
    recipeFilter === '收藏' && !term ? '还没有收藏菜谱。打开菜谱后点「收藏菜谱」，下次就在这里找。' :
      '没有符合条件的菜谱，可以换个关键词或分类。')]));
}

function showRecipe(id, current, override) {
  try {
    if (page === 'library') savedLibraryScroll = window.scrollY;
    const input = current || override || { brief: readForm(), ids: [], facts: {} };
    const dish = computeFor('recipe', input, { id, spoon: state.profile.spoon });
    const favorite = state.favorites.includes(id);
    const image = photo(dish, 'detail-hero');
    const cover = image ? el('figure', { class: 'recipe-figure' }, image,
      dish.illustration || dish.credit
        ? el('figcaption', { class: 'meta' }, dish.illustration ? '成品示意' : dish.credit)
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
          el('p', { class: 'meta' }, dish.origin || dish.kind),
          el('h2', { id: 'recipe-dialog-title' }, dish.name),
          dish.originalName ? el('p', { class: 'meta' }, dish.originalName) : null,
          el('p', { class: 'recipe-time' }, '约 ' + dish.minutes + ' 分钟'),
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
              step.minutes ? el('span', { class: 'recipe-time' }, ' · 约 ' + step.minutes + ' 分钟') : null,
              el('p', {}, step.detail),
              step.image ? el('img', { src: '/assets/' + step.image, alt: step.title, loading: 'lazy' }) : null))))));
    if (!get('recipe-dialog').open) get('recipe-dialog').showModal();
  } catch (error) { notify(error.message); }
}

get('recipe-dialog').addEventListener('close', () => {
  if (page === 'library' && savedLibraryScroll > 0) {
    window.scrollTo({ top: savedLibraryScroll, behavior: 'instant' });
  }
});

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
  run.textContent = '正在搭配与排程…';
  try {
    const proposal = compute('propose', { brief, autoCount: brief.autoCount, now: Date.now() });
    const current = {
      brief, ids: proposal.ids, facts: {}, durations: {}, phase: 'review', tableGuide: true, graphVersion: 3,
      source: proposal.automatic ? '本机菜谱推荐' : '自选菜单', events: [],
    };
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
            current.source = '联网 AI 菜单建议';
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
    }
    if (proposal.automatic && resolved.feasibleSwap) {
      const alternative = { ...current, ids: resolved.feasibleSwap };
      const checked = computeFor('plan', alternative);
      if (checked.status === 'feasible') {
        current.ids = alternative.ids;
        current.reason = '已按这餐的开饭时间调整做法或菜品，保留原有饮食要求和指定菜品。';
        current.evidence = current.evidence?.filter((entry) => current.ids.includes(entry.recipe_id));
        resolved = checked;
      }
    }
    state.current = current;
    lastDelayDiff = null;
    if (proposal.automatic) state.recentMenus = [current.ids, ...state.recentMenus.slice(0, 1)];
    plan = resolved;
    renderCurrent();
    if (!plan.priced) notify('部分菜品暂缺价格，当前仅核算有价格的食材，请核对整桌预算。');
    persist();
    get('plan-result').scrollIntoView({
      behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
      block: 'start',
    });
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
      button('查看做法', () => showRecipe(dish.id, current), 'text-action')));
}

const stepLabels = ['现在做', '接下来', '再下一步'];
const stepTitle = (task) => [...new Set([task.dish, task.title])].join(' · ');

function stepList(onOpen, label) {
  const section = el('div', { class: 'step-sequence', 'aria-label': label, role: 'group' });
  const rows = new Map();
  let previous = [];
  function render(entries, offset = 0, selectedId = '') {
    const ids = entries.map(({ task }) => task.id);
    const changed = previous.length !== ids.length || previous.some((id, index) => id !== ids[index]);
    const focused = section.contains(document.activeElement) ? document.activeElement : null;
    const children = entries.map(({ task, label: roleLabel, caption, urgent }, index) => {
      if (!rows.has(task.id)) {
        const number = el('span', { class: 'step-number', 'aria-hidden': 'true' });
        const role = el('span', { class: 'step-role' });
        const stateNode = el('span', { class: 'step-caption' });
        const dishName = task.dish && task.dish !== task.title ? el('span', { class: 'step-dish' }, task.dish) : null;
        const names = el('strong', { class: 'step-name' }, task.title || stepTitle(task));
        const row = el('button', {
          type: 'button', class: 'step-summary', 'data-step-summary': task.id,
          click: () => onOpen(task.id),
        },
        el('span', { class: 'step-top' }, role, number),
        el('span', { class: 'step-copy' }, dishName, names),
        el('span', { class: 'step-foot' }, stateNode));
        rows.set(task.id, { row, number, role, state: stateNode });
      }
      const { row, number, role, state: stateNode } = rows.get(task.id);
      const position = String(index + offset + 1).padStart(2, '0');
      if (number.textContent !== position) number.textContent = position;
      if (role.textContent !== (roleLabel ?? '')) role.textContent = roleLabel ?? '';
      if (stateNode.textContent !== caption) stateNode.textContent = caption;
      const isCurrent = Boolean(roleLabel) && (index === 0 || task.parallelStart);
      row.classList.toggle('is-current', isCurrent);
      row.classList.toggle('is-urgent', Boolean(urgent));
      row.setAttribute('aria-expanded', String(task.id === selectedId));
      return row;
    });
    if (changed) {
      section.replaceChildren(...children);
      if (focused && children.includes(focused)) focused.focus({ preventScroll: true });
      previous = ids;
    }
  }
  return { section, render };
}

function timetable(task, tail = []) {
  return el('article', { class: 'task-card', 'data-task': task.id },
    el('div', { class: 'task-card-head' },
      el('div', {},
        el('p', { class: 'task-card-dish' }, task.dish),
        el('h3', { class: 'task-card-title' }, task.title)),
      el('span', { class: 'task-status-badge' }, time(task.start) + '–' + time(task.end))),
    el('p', { class: 'meta' }, '约 ' + task.minutes + ' 分钟 · ' + task.lanes.join('、')),
    ...tail);
}

function plannedStepSequence(tasks, current) {
  const steps = tasks.map((task) => ({
    task,
    caption: time(task.start) + ' 开始 · ' + task.minutes + '分',
  }));
  const detail = el('section', { class: 'step-inspector', tabindex: '-1', hidden: '' });
  const guide = stepList(open, '最先做的三步');
  const remaining = stepList(open, '其余工序');
  let picked = '';
  function render() {
    guide.render(steps.slice(0, 3).map((step, index) => ({ ...step, label: stepLabels[index] })), 0, picked);
    remaining.render(steps.slice(3), 3, picked);
  }
  function open(id) {
    const task = tasks.find((step) => step.id === id);
    picked = task.id;
    detail.hidden = false;
    detail.replaceChildren(timetable(task, [
      taskInstructions(task, current),
    ]), button('收起详情', () => {
      picked = '';
      detail.hidden = true;
      render();
      [...guide.section.children, ...remaining.section.children].find((row) =>
        row.dataset.stepSummary === id)?.focus({ preventScroll: true });
    }));
    render();
    detail.focus({ preventScroll: true });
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
  const upcoming = el('ul', { class: 'overview-active' });
  const instant = el('strong', {});
  const snapshot = el('div', { class: 'overview-snapshot', 'aria-live': 'polite' }, instant, upcoming);
  const axisTicks = [0, 0.25, 0.5, 0.75, 1].map((ratio) =>
    el('span', {}, time(Math.round(start + span * ratio))));
  const chart = el('div', { class: 'overview-chart' },
    el('div', { class: 'overview-axis' }, ...axisTicks));
  const position = (at) => (at - start) / span * 100;
  for (const task of tasks) {
    if (!groups.has(task.dish)) groups.set(task.dish, []);
    groups.get(task.dish).push(task);
  }

  function selectStep(step) {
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
    const activeIds = new Set(active.map((task) => task.id));
    for (const [id, segment] of segments) {
      segment.classList.toggle('is-active', activeIds.has(id));
      segment.setAttribute('aria-pressed', String(id === step.id));
    }
    instant.textContent = time(at) + (active.length > 1 ? ' · 同时进行 ' + active.length + ' 项' : ' · 进行 1 项');
    upcoming.replaceChildren(...active.map((task) =>
      el('li', { class: task.id === step.id ? 'selected-step' : '' },
        el('span', {}, task.dish + ' · ' + task.title),
        el('span', { class: 'meta' }, task.minutes + ' 分 · ' + task.lanes.join('、')))));
  }

  for (const [dish, steps] of groups) {
    const track = el('div', { class: 'overview-track' });
    for (const step of steps) {
      const appliance = step.lanes.some((lane) => !lane.startsWith('备餐人'));
      const offset = position(step.start);
      const widthPct = Math.max(2, position(step.end) - offset);
      const title = step.dish + ' · ' + step.title + ' ' + time(step.start) + '–' + time(step.end);
      const segment = button('', () => selectStep(step), appliance ? 'heat' : 'prep',
        { title, 'aria-label': title, 'data-overview-step': step.id,
          style: 'left:' + offset + '%;width:' + widthPct + '%' });
      segments.set(step.id, segment);
      track.append(segment);
    }
    chart.append(el('div', { class: 'overview-row' }, el('span', { title: dish }, dish), track));
  }
  const initial = tasks.find((task) => tasks.some((other) =>
    task.id !== other.id && task.start < other.end && other.start < task.end)) ?? tasks[0];
  selectStep(initial);
  return el('div', { class: 'timeline-overview', 'aria-label': '各菜的工序与厨具' },
    el('p', { class: 'meta' }, '同一时间标尺展示全部菜品；点任意色块查看同一时刻可并行的步骤。'),
    chart,
    el('p', { class: 'overview-legend' },
      el('span', { class: 'prep' }, '人手操作'), el('span', { class: 'heat' }, '占用厨具')),
    snapshot);
}

function renderCurrent() {
  const current = state.current;
  const result = get('plan-result');
  const cookingNow = current?.phase === 'cooking';
  const resumeHome = get('resume-home');
  const startHome = get('start-plan-home');
  if (resumeHome) resumeHome.hidden = !cookingNow;
  if (startHome) {
    startHome.className = cookingNow ? 'secondary' : 'primary';
    startHome.textContent = cookingNow ? '重新安排一餐' : '开始安排这顿饭';
  }
  result.hidden = !current;
  get('planner-workflow').classList.toggle('with-result', Boolean(current));
  get('planner-workflow').classList.toggle('with-cooking', cookingNow);
  form.hidden = cookingNow;
  get('execution').hidden = !cookingNow;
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
  const shopping = el('details', { class: 'step-rest' }, el('summary', {}, '采购清单'), amounts(plan.shopping));
  result.replaceChildren(el('section', { class: 'panel' },
    el('div', { class: 'heading' },
      el('div', {},
        el('h2', {}, '这顿饭的菜单'),
        el('p', { class: 'muted' },
          current.brief.scene + ' · ' + current.brief.people + ' 人 · ' + current.ids.length + ' 道 ',
          el('span', { class: 'source-tag' }, current.source),
          ' ',
          el('span', { class: 'source-tag' }, '确定性排程校验'))),
      el('div', { class: 'actions review-actions' },
        button('加入膳食计划', () => scheduleMeal({ ids: current.ids, brief: current.brief })),
        current.phase === 'review' ? button('查看排程', () => {
          timing.querySelector('.step-summary')?.focus({ preventScroll: true });
          timing.scrollIntoView({ block: 'start' });
        }) : null,
        current.phase === 'review' ? button('做饭助手', openMealAssistant) : null,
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
  if (cookingNow) drawExecution();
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
  dockCollapsed = false;
  dockMobileExpanded = false;
  lastDelayDiff = null;
  get('notice').hidden = true;
  current.cookingView = view;
  sceneStation = '';
  sceneTask = '';
  focusedCookingTask = '';
  Object.assign(cookingCamera, kitchenScene.camera(true, 'mid'));
  selectedStation = '';
  noticedTimers = new Map();
  current.startedAt = Date.now();
  for (const id of plan.preparedTasks) {
    current.facts[id] = { status: 'done', start: current.startedAt, end: current.startedAt, lanes: [] };
  }
  renderCurrent();
  persist();
  if (view === 'list') {
    get('execution').scrollIntoView({
      behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
      block: 'start',
    });
  }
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

/* ==================== DETERMINISTIC WAITING & +5 MIN DELAY FORECAST ==================== */
function explainWaiting(task, current, liveTasks) {
  const priorIds = (task.dependencies ?? [task.previous]).filter((id) => id && current.facts[id]?.status !== 'done');
  if (priorIds.length) {
    const prior = liveTasks.filter((entry) => priorIds.includes(entry.id))
      .map((entry) => entry.dish + ' · ' + entry.title);
    return '先完成前置：' + prior.join('、');
  }
  const needed = task.lanes ?? [];
  for (const other of liveTasks) {
    const f = current.facts[other.id];
    if (!f || !['running', 'paused'].includes(f.status)) continue;
    const shared = (f.lanes ?? []).filter((lane) => needed.includes(lane));
    if (shared.length) {
      return '等「' + shared.map((l) => assistantLane(l, current)).join('、') + '」空出（当前：' + other.dish + ' · ' + other.title + '）';
    }
  }
  return '待排程条件就绪';
}

function simulateDelayImpact(task, current, baselineLive, deltaMin = 5) {
  if (!task || !baselineLive) return null;
  try {
    const now = Date.now();
    const simFacts = structuredClone(current.facts);
    const simDurations = { ...(current.durations || {}) };
    const fact = simFacts[task.id];
    if (fact && fact.status !== 'done') {
      const prev = secondsRemaining(fact, now);
      const nextRem = prev + deltaMin * minutesMs;
      if (fact.status === 'paused') fact.remaining = nextRem;
      else fact.deadline = now + nextRem;
      fact.durationMs = Math.max(fact.durationMs ?? 0, nextRem);
    } else if (!fact) {
      simDurations[task.id] = (simDurations[task.id] ?? task.minutes * 60) + deltaMin * 60;
    } else {
      return null;
    }
    const simLive = computeFor('live', { ...current, facts: simFacts, durations: simDurations }, { now });
    const readyDeltaMin = Math.round((simLive.ready - baselineLive.ready) / minutesMs);
    const beforeById = new Map(baselineLive.tasks.map((t) => [t.id, t]));
    const shifted = [];
    const unaffectedDishes = new Set();
    for (const afterTask of simLive.tasks) {
      if (afterTask.id === task.id) continue;
      if (['done', 'cancelled'].includes(current.facts[afterTask.id]?.status)) continue;
      const beforeTask = beforeById.get(afterTask.id);
      if (!beforeTask) continue;
      const shiftMin = Math.round((afterTask.end - beforeTask.end) / minutesMs);
      if (shiftMin >= 1) {
        shifted.push({
          id: afterTask.id,
          dish: afterTask.dish,
          title: afterTask.title,
          from: time(beforeTask.start),
          to: time(afterTask.start),
          delta: shiftMin,
        });
      } else if (afterTask.dish !== task.dish) {
        unaffectedDishes.add(afterTask.dish);
      }
    }
    return {
      beforeReady: baselineLive.ready,
      afterReady: simLive.ready,
      readyDeltaMin,
      shifted,
      unaffected: [...unaffectedDishes].slice(0, 2),
    };
  } catch (_) {
    return null;
  }
}

function buildDelayDiff(task, beforeLive, afterLive, label) {
  const beforeById = new Map(beforeLive.tasks.map((t) => [t.id, t]));
  const shifted = [];
  for (const afterTask of afterLive.tasks) {
    const beforeTask = beforeById.get(afterTask.id);
    if (!beforeTask || afterTask.id === task.id) continue;
    const delta = Math.round((afterTask.start - beforeTask.start) / minutesMs);
    if (Math.abs(delta) >= 1) {
      shifted.push({
        label: afterTask.dish + ' · ' + afterTask.title,
        from: time(beforeTask.start),
        to: time(afterTask.start),
        delta,
      });
    }
  }
  return {
    title: task.dish + ' · ' + task.title,
    deltaLabel: label,
    beforeReady: beforeLive.ready,
    afterReady: afterLive.ready,
    readyDelta: Math.round((afterLive.ready - beforeLive.ready) / minutesMs),
    shifted: shifted.slice(0, 4),
  };
}

function renderDelayDiffBanner() {
  if (!lastDelayDiff) return null;
  const d = lastDelayDiff;
  const deltaText = d.readyDelta === 0
    ? '预计上桌维持 ' + time(d.afterReady) + '（未推迟开饭）'
    : '预计上桌 ' + time(d.beforeReady) + ' → ' + time(d.afterReady) + '（' + (d.readyDelta > 0 ? '+' : '') + d.readyDelta + ' 分）';
  return el('div', { class: 'delay-diff-banner', role: 'status', 'aria-live': 'polite' },
    el('div', {},
      el('strong', {}, '已更新排程：' + d.title + '（' + d.deltaLabel + '）'),
      el('div', {}, deltaText + '；进行中与已完成工序事实保持锁定。'),
      d.shifted.length
        ? el('ul', { class: 'delay-diff-list' }, ...d.shifted.map((item) =>
            el('li', {}, item.label + '：' + item.from + ' → ' + item.to + '（' + (item.delta > 0 ? '+' : '') + item.delta + ' 分）')))
        : el('div', { class: 'meta' }, '其余待做步骤时间未受明显影响。')),
    button('知道了', () => { lastDelayDiff = null; drawExecution(); }, 'text-action'));
}

/* ==================== PER-SECOND CLOCK UPDATE (READOUT ONLY, NO DOM REBUILD) ==================== */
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
    const id = clock.dataset.clock;
    const fact = current.facts[id];
    if (!fact || fact.status === 'done') continue;
    const remaining = secondsRemaining(fact, now);
    const card = clock.closest('[data-timer-task]');
    const bar = card?.querySelector('.timer-bar-fill');
    const duration = Math.max(1, fact.durationMs ?? fact.deadline - fact.start, remaining);
    if (bar) bar.style.setProperty('--elapsed', Math.min(100, Math.max(0, 100 * (1 - remaining / duration))).toFixed(1) + '%');
    const isDue = due.has(id);
    card?.classList.toggle('is-due', isDue);
    const nextText = isDue ? '00:00 · 到点检查' :
      (fact.status === 'paused' ? '暂停 ' : '') + formatRemaining(remaining);
    if (clock.textContent !== nextText) clock.textContent = nextText;
  }
  for (const station of get('execution').querySelectorAll('[data-station-id]')) {
    const status = stationStatus(station.dataset.stationId, current, now);
    if (station.dataset.status !== status.kind) {
      station.dataset.status = status.kind;
      const stateNode = station.querySelector('.rail-state');
      if (stateNode) stateNode.textContent = status.label;
    }
  }
  if (current.cookingView === '3d') cookingScene?.refresh(now, cue);
}

function taskAction(id, operation, seconds) {
  const current = state.current;
  if (!current || current.phase !== 'cooking') return;
  const now = Date.now();
  try {
    const beforeLive = computeFor('live', current, { now });
    live = beforeLive;
    const task = live.tasks.find((entry) => entry.id === id);
    const fact = current.facts[id];
    let message;
    if (operation === 'start') {
      if (!task?.canStart) return notify('请先完成前置步骤或等厨具空出。');
      const duration = current.durations[id] ?? task.minutes * 60;
      current.facts[id] = {
        status: 'running', start: now, deadline: now + duration * 1000,
        durationMs: duration * 1000, lanes: task.parallelLanes ?? task.startLanes ?? task.lanes,
      };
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
          const nextTime = operation === 'extend' ? previous + 5 * minutesMs : seconds * 1000;
          const elapsed = Math.max(0, (fact.durationMs ?? fact.deadline - fact.start) - previous);
          fact.durationMs = elapsed + nextTime;
          if (fact.status === 'paused') fact.remaining = nextTime;
          else fact.deadline = now + nextTime;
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
          .every((dep) => current.facts[dep]?.status === 'done')) {
          const lanes = task.handoff.lanes;
          const duration = (current.durations[next.id] ?? next.minutes * 60) * 1000;
          current.facts[next.id] = { status: 'running', start: now, deadline: now + duration, durationMs: duration, lanes };
        }
      }
    }
    if (operation === 'extend' || operation === 'retime') {
      const afterLive = computeFor('live', current, { now });
      lastDelayDiff = buildDelayDiff(task, beforeLive, afterLive, message);
    }
    drawExecution();
    persist();
    return message;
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

function timerHandoff(task, current) {
  if (!current.tableGuide) return '';
  return task.handoff?.id ?? '';
}

function renderImpactBlock(task, current, baselineLive) {
  const impact = simulateDelayImpact(task, current, baselineLive, 5);
  if (!impact) return null;
  if (impact.readyDeltaMin <= 0 && !impact.shifted.length) {
    return el('div', { class: 'impact-strip' },
      el('strong', {}, '若延误 5 分钟：'),
      el('span', { class: 'impact-safe' }, '不影响预计上桌（' + time(impact.afterReady) + '）'));
  }
  const affectedText = impact.shifted.slice(0, 2)
    .map((s) => s.dish + '·' + s.title + '（' + s.from + '→' + s.to + '）').join('、');
  const safeText = impact.unaffected.length ? '；' + impact.unaffected.join('、') + '不受影响' : '';
  return el('div', { class: 'impact-strip' },
    el('strong', {}, '若延误 5 分钟：'),
    impact.readyDeltaMin > 0
      ? el('span', { class: 'impact-delta' }, '上桌 ' + time(impact.beforeReady) + ' → ' + time(impact.afterReady) + '（+' + impact.readyDeltaMin + '分）')
      : el('span', { class: 'impact-safe' }, '上桌时间不变'),
    affectedText ? el('div', { class: 'meta' }, '波及：' + affectedText + safeText) : null);
}

function executionCard(task, current, expand, extraActions = []) {
  const fact = current.facts[task.id];
  const now = Date.now();
  const isDue = fact?.status === 'running' && fact.deadline <= now;
  const badgeState = isDue ? 'due' : fact ? (fact.status === 'paused' ? 'paused' : 'running') : (task.canStart ? 'ready' : 'waiting');
  const badgeLabel = isDue ? '到点检查' : fact ? (fact.status === 'paused' ? '已暂停 · 占用厨具' : '进行中') : (task.canStart ? '可开始' : '等待条件');
  const lanes = (fact?.lanes ?? task.parallelLanes ?? task.startLanes ?? task.lanes).map((lane) => assistantLane(lane, current));
  const primaryStation = lanes[0] || '';
  const secondaryStations = lanes.slice(1);
  const custom = current.durations[task.id];

  const controlsBlock = fact ? [
    el('div', { class: 'task-timer-row' },
      el('div', { 'data-clock': task.id, class: 'clock' },
        isDue ? '00:00 · 到点检查' : (fact.status === 'paused' ? '暂停 ' : '') + formatRemaining(secondsRemaining(fact, now))),
      el('div', { class: 'actions' },
        button(timerHandoff(task, current) ? '已启动，接着计时' : '确认完成',
          () => taskAction(task.id, 'done'), 'primary'),
        button(fact.status === 'paused' ? '继续' : '暂停',
          () => taskAction(task.id, fact.status === 'paused' ? 'resume' : 'pause')),
        button('延长 5 分钟', () => taskAction(task.id, 'extend')),
        button('改时间', () => openTimer(task, fact)),
        ...extraActions)),
    el('div', { class: 'timer-bar', 'aria-hidden': 'true' }, el('div', { class: 'timer-bar-fill' })),
  ] : [
    el('div', { class: 'task-timer-row' },
      el('div', { class: 'clock' }, formatRemaining((custom ?? task.minutes * 60) * 1000)),
      el('div', { class: 'actions' },
        task.canStart ? button('开始计时', () => taskAction(task.id, 'start'), 'primary') : null,
        task.canStart ? button('修改时长', () => openTimer(task)) : null,
        ...extraActions)),
  ];

  const reasonNote = !fact && !task.canStart ? el('p', { class: 'meta' }, explainWaiting(task, current, live.tasks)) : null;
  const secondaryNote = secondaryStations.length
    ? el('p', { class: 'meta' }, '同时占用：' + secondaryStations.join('、') + '（单次计时与确认）')
    : null;

  return el('article', {
    class: 'task-card' + (isDue ? ' is-due' : ''), 'data-task': task.id, 'data-timer-task': task.id,
  },
  el('div', { class: 'task-card-head' },
    el('div', {},
      el('p', { class: 'task-card-dish' }, task.dish + (primaryStation ? ' · ' + primaryStation : '')),
      el('h3', { class: 'task-card-title' }, task.title)),
    el('span', { class: 'task-status-badge', 'data-state': badgeState }, badgeLabel)),
  ...controlsBlock,
  reasonNote,
  secondaryNote,
  renderImpactBlock(task, current, live),
  el('details', { class: 'step-rest', open: expand ? '' : null },
    el('summary', {}, '查看具体做法'),
    taskInstructions(task, current)));
}

function cookingStepGuide(current, pending, onOpen, { full = false, open = false } = {}) {
  const facts = current.facts;
  const rules = compute('attentionRules');
  const shortlisted = pending.map((task) => ({
    id: task.id, start: task.parallelStart ? Math.min(Date.now(), task.start) : task.start, parents: task.dependencies ?? (task.previous ? [task.previous] : []),
    ready: task.canStart,
    watchedHeat: task.needs.includes('cook') && task.needs.some((kind) => rules.heat.includes(kind)),
  }));
  const attentionById = new Map(shortlisted.map((task) => [task.id, task]));
  const primary = stepList(onOpen, '当前及接下来的步骤');
  const other = stepList(onOpen, '完整工序列表');
  const more = el('details', { class: full ? 'step-rest scene-queue' : 'step-rest', open: open ? '' : null },
    el('summary', {}, full ? '全部未完成工序 · ' + pending.length : '其余 ' + Math.max(0, pending.length - 3) + ' 步'),
    other.section);
  more.hidden = full ? pending.length === 0 : pending.length <= 3;
  let picked = '';

  function refresh(now, selectedTask = picked) {
    picked = selectedTask;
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
      const caption = urgent ? '到点检查' :
        fact?.status === 'paused' ? '已暂停' :
        fact?.status === 'running' ? (task.attendance === 'light' || (task.handsFree && task.needs.includes('burner'))
          ? '留意火候 · ' : task.handsFree ? '后台计时 · ' : '') + formatRemaining(fact.deadline - now) :
        !task.canStart ? '预计 ' + time(task.start) :
        task.start > now + minutesMs ? '建议 ' + time(task.start) : task.minutes + ' 分钟';
      return { task, caption, urgent };
    });
    const first = {
      check: '到点检查',
      watch: '进行中',
      resume: '待继续',
      start: !ordered[0]?.parallelStart && (ordered[0]?.start ?? 0) > now + minutesMs ? '待开工' : stepLabels[0],
    }[cue.action] ?? '等待条件';
    const parallelLabel = (task) => {
      if (!task.parallelStart) return null;
      const cook = (task.parallelLanes ?? []).find((lane) => lane.startsWith('备餐人'));
      return cook ? stepLabels[0] + ' · ' + cook : stepLabels[0];
    };
    primary.render(rows.slice(0, 3).map((row, index) => ({
      ...row, label: index === 0 ? first : parallelLabel(row.task) ?? stepLabels[index],
    })), 0, picked);
    other.render((full ? rows : rows.slice(3)).map((row) => ({
      ...row, label: parallelLabel(row.task),
    })), full ? 0 : 3, picked);
    return cue;
  }
  return { top: primary.section, more, refresh, rules };
}

/* ==================== MONOCHROME LINEAR SVG COOKWARE ICONS ==================== */
const linearIcons = {
  wok: '<path d="M3 13h14a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6Z"/><path d="M17 13l4-2.5"/><path d="M7 9c0-1.5 1-1.5 1-3M11 9c0-1.5 1-1.5 1-3"/>',
  stockpot: '<path d="M5 10h14v7a3 3 0 0 1-3 3H8a3 3 0 0 1-3-3v-7Z"/><path d="M3 12h2M19 12h2M4 10h16"/><path d="M9 7h6"/>',
  frying_pan: '<circle cx="10" cy="13" r="6"/><path d="m15 10 6-4"/>',
  burner: '<circle cx="12" cy="14" r="6"/><path d="M12 11c1.8 1.5 2 3.8 0 5-2-1.2-1.8-3.5 0-5Z"/><path d="M5 14h2M17 14h2M12 7v2"/>',
  steamer: '<rect x="5" y="10" width="14" height="9" rx="2"/><path d="M5 14.5h14M8 10V8a4 4 0 0 1 8 0v2"/>',
  rice_cooker: '<rect x="5" y="9" width="14" height="11" rx="3"/><path d="M7 9a5 5 0 0 1 10 0"/><path d="M9 14h6"/>',
  oven: '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M4 9h16"/><rect x="7" y="12" width="10" height="5" rx="1"/>',
  microwave: '<rect x="3" y="6" width="18" height="12" rx="2"/><rect x="6" y="9" width="9" height="6" rx="1"/><path d="M18 10v4"/>',
  board: '<rect x="4" y="6" width="16" height="12" rx="2"/><circle cx="8" cy="12" r="1"/><path d="M12 10h5M12 14h4"/>',
  prep: '<rect x="4" y="6" width="16" height="12" rx="2"/><path d="M9 10v4M13 10v4M17 10v4"/>',
  plate: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="4.5"/>',
  sink: '<rect x="4" y="11" width="16" height="8" rx="2"/><path d="M12 11V6a2 2 0 0 1 4 0"/>',
  cook: '<circle cx="12" cy="8" r="3.5"/><path d="M5 20a7 7 0 0 1 14 0"/>',
};

function cookwareSvg(kind) {
  const span = el('span', { class: 'rail-icon', 'aria-hidden': 'true' });
  const body = linearIcons[kind] || linearIcons.cook;
  span.innerHTML = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">${body}</svg>`;
  return span;
}

function shortStationName(id, current) {
  const label = assistantLane(id, current);
  return label.replace('备餐人 ', '厨师').replace('灶口 ', '灶');
}

function stationStatus(name, current, now) {
  const related = live.tasks.filter((task) => current.facts[task.id]?.lanes.includes(name));
  const active = related.find((task) => current.facts[task.id].status !== 'done');
  if (active) {
    const fact = current.facts[active.id];
    if (fact.status === 'paused') return { kind: 'paused', label: '已暂停', task: active, fact };
    if (fact.deadline <= now) return { kind: 'due', label: '到点检查', task: active, fact };
    return { kind: 'busy', label: '进行中', task: active, fact };
  }
  const last = related.filter((task) => now - current.facts[task.id].end <= 25000)
    .sort((a, b) => current.facts[b.id].end - current.facts[a.id].end)[0];
  return last ? { kind: 'complete', label: '刚完成', task: last } : { kind: 'idle', label: '空闲' };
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

function stationsFromProfile(profile) {
  const burners = toolCount(profile.burners ?? 1);
  const quantities = {};
  for (const [field, , kind, fallback = 0] of kitchenTools) {
    const savedCount = profile.toolQuantities?.[kind];
    quantities[kind] = field ? (profile[field] ? Math.max(1, savedCount ?? 1) : 0) : (savedCount ?? fallback);
  }
  // Ensure at least one stockpot visual anchor on home showcase if user has default minimal config? No — strictly match real config!
  return [
    ...Array.from({ length: burners }, (_, i) => ({ id: '灶口 ' + (i + 1), kind: 'burner' })),
    ...kitchenTools.flatMap(([, name, kind]) =>
      Array.from({ length: quantities[kind] || 0 }, (_, i) => ({ id: i ? name + ' ' + (i + 1) : name, kind }))),
    ...kitchenAreas,
  ];
}

const previewCamera = kitchenScene.camera(false, 'preview');
const cookingCamera = kitchenScene.camera(true, 'mid');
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

function sceneViewport(view, onSelect, immersive = false, options = {}) {
  const canvas = el('canvas', {
    width: kitchenScene.width, height: kitchenScene.height,
    role: 'img', 'aria-label': '3D 厨房模型',
  }, '此浏览器无法绘制 3D 厨房。');
  const scene = kitchenScene.create(canvas, view, onSelect, immersive, { lighting: kitchenLighting, ...options });
  const tools = immersive ? null : el('div', { class: 'glass-bar kitchen-camera', role: 'group', 'aria-label': '预览视角与光线' },
    button('清晨', () => setGlobalLighting('morning'), '', { 'data-lighting': 'morning', 'aria-pressed': String(kitchenLighting === 'morning') }),
    button('傍晚', () => setGlobalLighting('dusk'), '', { 'data-lighting': 'dusk', 'aria-pressed': String(kitchenLighting === 'dusk') }),
    button('夜间', () => setGlobalLighting('night'), '', { 'data-lighting': 'night', 'aria-pressed': String(kitchenLighting === 'night') }),
    el('span', { class: 'glass-bar-divider', 'aria-hidden': 'true' }),
    button('重置视角', () => scene.reset(), ''));
  return { scene, figure: el('figure', { class: 'kitchen-viewport' }, canvas, tools) };
}

function updateKitchenPreview() {
  if (!kitchenPreview) return;
  const settings = kitchenSettings(get('kitchen-form').elements);
  const sig = JSON.stringify(settings);
  const badge = get('kitchen-save-state');
  if (badge) {
    const unsaved = Boolean(lastKitchenSavedSignature) && sig !== lastKitchenSavedSignature;
    badge.textContent = unsaved ? '预览中（尚未保存）' : '已与本地配置同步';
    badge.classList.toggle('is-unsaved', unsaved);
  }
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
  lastKitchenSavedSignature = JSON.stringify(kitchenSettings(fields));
  get('resume-kitchen').hidden = state.current?.phase !== 'cooking';
  kitchenPreview ??= sceneViewport(previewCamera, null, false, { mode: 'preview', showPins: false });
  if (!kitchenPreview.figure.isConnected) get('kitchen-preview').append(kitchenPreview.figure);
  updateKitchenPreview();
}

function syncHomeKitchen() {
  const host = get('home-kitchen-stage');
  if (!host) return;
  const profile = defaults();
  // Showcase the user's real configured kitchen at Dining-Table Far Shot
  if (!homeKitchen) {
    const canvas = el('canvas', { width: 960, height: 560, role: 'img', 'aria-label': '微厨实景厨房餐桌远景' });
    host.replaceChildren(canvas);
    const scene = kitchenScene.create(canvas, kitchenScene.camera(false, 'far'), null, false, {
      mode: 'far', lighting: kitchenLighting, showPins: false, interactive: true,
    });
    homeKitchen = { canvas, scene };
  }
  const stations = stationsFromProfile(profile);
  // If user has no stockpot yet on default home view, keep real profile faithfully without fabricating cookware
  homeKitchen.scene.setModel(stations, profile);
  homeKitchen.scene.setLighting(kitchenLighting);
  homeKitchen.scene.resize();
}

function changeCookingView(view) {
  if (state.current?.phase !== 'cooking') return;
  state.current.cookingView = view;
  if (page !== 'planner') {
    showPage('planner', false);
  } else {
    drawExecution();
  }
  if (view === 'list') {
    get('execution').scrollIntoView({ behavior: 'instant', block: 'start' });
  }
  get('switch-cooking-view')?.focus({ preventScroll: true });
  persist();
}

/* ==================== IMMERSIVE 3D COOKING WORKBENCH (DESKTOP + MOBILE) ==================== */
function cookingWorkbench(current, pending, queueOpen) {
  const stations = [...live.stations, ...kitchenAreas];
  const equipmentIds = new Set(live.stations.map(({ id }) => id));
  const prepIds = new Set(live.stations.filter(({ kind }) => ['board', 'sink', 'prep_bowl'].includes(kind))
    .map(({ id }) => id));
  const tasksByStation = new Map(stations.map(({ id }) => [id, []]));
  for (const task of live.tasks) {
    const lanes = current.facts[task.id]?.lanes ?? task.startLanes ?? task.lanes;
    if (!lanes.length && current.facts[task.id]?.status === 'done') continue;
    const equipment = lanes.filter((lane) => equipmentIds.has(lane));
    for (const id of equipment) tasksByStation.get(id).push(task);
    if (lanes.some((lane) => prepIds.has(lane)) || (!equipment.length && !task.serving)) {
      tasksByStation.get('备菜台').push(task);
    }
    if (task.serving) tasksByStation.get('出餐台').push(task);
  }

  const openTasks = (id) => (tasksByStation.get(id) || []).filter((task) =>
    !['done', 'cancelled'].includes(current.facts[task.id]?.status));
  const guide = cookingStepGuide(current, pending, (id) => select(firstStation.get(id) ?? '', true, id),
    { full: true, open: queueOpen });
  const attention = guide.rules;
  const orderedStations = [...stations].sort((a, b) =>
    (attention.stations.indexOf(a.kind) + 1 || 99) - (attention.stations.indexOf(b.kind) + 1 || 99));
  const firstStation = new Map();
  for (const { id } of orderedStations) {
    for (const task of tasksByStation.get(id)) {
      if (!firstStation.has(task.id)) firstStation.set(task.id, id);
    }
  }
  liveSequence = { refresh: (now) => guide.refresh(now, sceneTask) };
  const byTask = new Map(pending.map((task) => [task.id, task]));
  const completedCount = live.tasks.length - pending.length;
  const allDone = pending.length === 0;

  // Build 3D Viewport (switches to 'far' Dining Shot ONLY when full meal truly completed)
  const canvas = el('canvas', { width: kitchenScene.width, height: kitchenScene.height, role: 'img', 'aria-label': '实时 3D 厨房' });
  const canvasHost = el('div', { class: 'immersive-canvas-host' }, canvas);
  const scene = kitchenScene.create(canvas, cookingCamera, (id) => select(id, true), true, {
    mode: allDone ? 'far' : 'mid',
    lighting: kitchenLighting,
    showPins: !allDone,
  });
  scene.setModel(stations, state.profile);

  // Camera toolbar (glassmorphism on edge ONLY)
  let zoomed = false;
  const zoomBtn = button('看近一点', () => {
    if (zoomed) {
      scene.returnOverview();
      zoomed = false;
    } else {
      const targetId = sceneStation || firstStation.get(sceneTask || cue.id) || stations[0]?.id;
      if (targetId && scene.zoomToStation(targetId)) {
        sceneStation = targetId;
        zoomed = true;
      }
    }
    syncZoomButton();
  }, '');
  function syncZoomButton() {
    zoomBtn.textContent = zoomed ? '返回全景' : '看近一点';
    zoomBtn.classList.toggle('is-primary-pill', zoomed);
    zoomBtn.disabled = allDone;
  }
  syncZoomButton();

  const cycleLighting = () => {
    const order = ['morning', 'dusk', 'night'];
    setGlobalLighting(order[(order.indexOf(kitchenLighting) + 1) % order.length]);
  };
  const lightLabelMap = { morning: '清晨', dusk: '傍晚', night: '夜间' };
  const mobileLightBtn = button(lightLabelMap[kitchenLighting], cycleLighting, '', { 'data-mobile-light': 'true' });

  const camBar = el('div', { class: 'glass-bar', role: 'group', 'aria-label': '厨房视角与光线' },
    button('清晨', () => setGlobalLighting('morning'), 'mobile-hide', { 'data-lighting': 'morning', 'aria-pressed': String(kitchenLighting === 'morning') }),
    button('傍晚', () => setGlobalLighting('dusk'), 'mobile-hide', { 'data-lighting': 'dusk', 'aria-pressed': String(kitchenLighting === 'dusk') }),
    button('夜间', () => setGlobalLighting('night'), 'mobile-hide', { 'data-lighting': 'night', 'aria-pressed': String(kitchenLighting === 'night') }),
    isMobileViewport() ? mobileLightBtn : null,
    el('span', { class: 'glass-bar-divider mobile-hide', 'aria-hidden': 'true' }),
    zoomBtn,
    button('重置', () => { zoomed = false; syncZoomButton(); scene.reset(); }, 'mobile-hide'));

  const topActionBar = el('div', { class: 'glass-bar' },
    el('span', { class: 'meal-clock-pill' },
      el('span', { class: 'mobile-hide' }, '预计上桌 '),
      el('strong', {}, time(live.ready)),
      el('span', {}, ' · ' + completedCount + '/' + live.tasks.length)),
    el('span', { class: 'glass-bar-divider', 'aria-hidden': 'true' }),
    button('助手', openMealAssistant, 'mobile-hide'),
    button('列表', () => changeCookingView('list'), '', { id: 'switch-cooking-view' }),
    button(allDone ? '保存并结束' : '结束', () => finishMeal(allDone), allDone ? 'is-primary-pill' : ''));

  const topBar = el('div', { class: 'immersive-top-bar' }, camBar, topActionBar);

  // Bottom Solid Warm-White Control Dock
  const dock = el('section', { class: 'immersive-dock', 'aria-label': '当前做饭面板' });
  const dueQueueNode = el('div', { class: 'due-queue-bar', hidden: '' });
  const diffHost = el('div', {});
  const bodyHost = el('div', {});
  const stationButtons = new Map();
  let previousSignature = '';
  let cue = {};
  let cueStation = '';

  function activeFocusTask() {
    const entries = sceneStation ? openTasks(sceneStation) : [];
    return byTask.get(sceneTask) ?? entries.find((item) => item.id === cue.id) ??
      entries.find((item) => current.facts[item.id]) ?? entries.find((item) => item.canStart) ?? entries[0] ??
      byTask.get(cue.id) ?? pending[0] ?? null;
  }

  function updateViewportInsets() {
    if (!dock.isConnected) return;
    const dockH = dock.getBoundingClientRect().height;
    scene.setViewportInsets({ top: 56, bottom: dockH + 14 });
  }

  function renderDock() {
    dock.classList.toggle('is-collapsed', dockCollapsed);
    dock.classList.toggle('is-expanded-mobile', dockMobileExpanded && !dockCollapsed);
    diffHost.replaceChildren(...(lastDelayDiff ? [renderDelayDiffBanner()] : []));

    if (allDone) {
      dueQueueNode.hidden = true;
      bodyHost.replaceChildren(el('div', { class: 'completion-card' },
        el('div', {},
          el('h2', {}, '这桌菜已全部完成'),
          el('p', { class: 'muted' }, '全部 ' + live.tasks.length + ' 道工序已确认完成，可以回到餐桌开饭并保存本次烹饪记录。')),
        el('div', { class: 'actions' },
          button('保存并结束本餐', () => finishMeal(true), 'primary'))));
      requestAnimationFrame(updateViewportInsets);
      return;
    }

    const focusTask = activeFocusTask();
    const mobile = isMobileViewport();

    // Build shared cookware rail buttons
    stationButtons.clear();
    const buildRailBtn = (st) => {
      const btn = el('button', {
        type: 'button',
        class: mobile ? 'rail-item' : 'station-chip',
        'data-scene-station': st.id,
        'data-station-id': st.id,
        'aria-pressed': String(st.id === sceneStation),
        click: () => select(st.id, false),
      },
      mobile ? cookwareSvg(st.kind) : null,
      mobile
        ? el('span', { class: 'rail-meta' },
            el('span', { class: 'rail-name' }, shortStationName(st.id, current)),
            el('span', { class: 'rail-state' }, ''))
        : el('span', {}, assistantLane(st.id, current)),
      mobile ? el('span', { class: 'rail-dot', 'aria-hidden': 'true' }) : el('small', { class: 'rail-state' }, ''));
      stationButtons.set(st.id, btn);
      return btn;
    };

    if (mobile) {
      const headerRow = el('div', { class: 'heading', style: 'margin-bottom:4px' },
        el('strong', {}, sceneStation ? assistantLane(sceneStation, current) : '点左侧厨具或上方 3D 锅具'),
        el('div', { class: 'actions' },
          button(dockMobileExpanded ? '半屏' : '展开', () => {
            dockMobileExpanded = !dockMobileExpanded;
            dockCollapsed = false;
            renderDock();
          }, 'text-action'),
          button(dockCollapsed ? '显示步骤' : '收起', () => {
            dockCollapsed = !dockCollapsed;
            dockMobileExpanded = false;
            renderDock();
          }, 'text-action')));

      if (dockCollapsed) {
        const fact = focusTask ? current.facts[focusTask.id] : null;
        bodyHost.replaceChildren(
          headerRow,
          focusTask ? el('div', { class: 'task-timer-row', 'data-timer-task': focusTask.id },
            el('div', {},
              el('div', { class: 'meta' }, focusTask.dish),
              el('strong', {}, focusTask.title)),
            fact ? el('div', { class: 'clock', 'data-clock': focusTask.id }, formatRemaining(secondsRemaining(fact, Date.now()))) : null) : null);
      } else {
        const rail = el('div', { class: 'dock-mobile-rail', 'aria-label': '厨具列表' }, ...stations.map(buildRailBtn));
        const rightCol = el('div', { class: 'dock-mobile-steps' },
          focusTask ? executionCard(focusTask, current, false) : el('p', { class: 'muted' }, '当前工位空闲'),
          guide.top,
          guide.more);
        bodyHost.replaceChildren(headerRow, el('div', { class: 'dock-mobile-body' }, rail, rightCol));
      }
      requestAnimationFrame(updateViewportInsets);
      return;
    }

    // Desktop 3-Tier Bottom Dock
    const fact = focusTask ? current.facts[focusTask.id] : null;
    const now = Date.now();
    const isDue = fact?.status === 'running' && fact.deadline <= now;
    const focusLanes = focusTask ? (fact?.lanes ?? focusTask.parallelLanes ?? focusTask.startLanes ?? focusTask.lanes).map((l) => assistantLane(l, current)) : [];
    const primaryAction = !focusTask ? null : fact
      ? button(timerHandoff(focusTask, current) ? '已启动，接着计时' : '确认完成', () => taskAction(focusTask.id, 'done'), 'primary')
      : (focusTask.canStart ? button('开始计时', () => taskAction(focusTask.id, 'start'), 'primary') : null);

    const tier1 = focusTask ? el('div', { class: 'dock-tier1', 'data-timer-task': focusTask.id },
      el('div', {},
        el('div', { class: 'dock-focus-meta' },
          focusTask.dish + (focusLanes.length ? ' · ' + focusLanes.join('、') : '') +
          (sceneStation ? ' · 当前选中：' + assistantLane(sceneStation, current) : '')),
        el('h3', { class: 'dock-focus-title' }, focusTask.title)),
      el('div', { class: 'dock-timer-wrap' },
        el('div', { class: 'clock', 'data-clock': fact ? focusTask.id : null },
          fact ? (isDue ? '00:00 · 到点检查' : (fact.status === 'paused' ? '暂停 ' : '') + formatRemaining(secondsRemaining(fact, now)))
            : formatRemaining((current.durations[focusTask.id] ?? focusTask.minutes * 60) * 1000))),
      el('div', { class: 'actions' },
        primaryAction,
        fact ? button(fact.status === 'paused' ? '继续' : '暂停', () => taskAction(focusTask.id, fact.status === 'paused' ? 'resume' : 'pause')) : null,
        fact ? button('延长 5 分钟', () => taskAction(focusTask.id, 'extend')) : null,
        fact ? button('改时间', () => openTimer(focusTask, fact)) : null,
        button(dockCollapsed ? '展开面板' : '收起面板', () => {
          dockCollapsed = !dockCollapsed;
          if (dockCollapsed) sceneDockExpanded = false;
          renderDock();
        }, 'text-action'),
        !dockCollapsed ? button(sceneDockExpanded ? '收起全部工序' : '全部工序', () => {
          sceneDockExpanded = !sceneDockExpanded;
          renderDock();
        }, 'text-action') : null)) : null;

    if (dockCollapsed) {
      bodyHost.replaceChildren(tier1);
      requestAnimationFrame(updateViewportInsets);
      return;
    }

    // Tier 2: Parallel running/ready + Waiting reason + +5 min live impact
    const parallelTasks = pending.filter((t) => t.id !== focusTask?.id && (current.facts[t.id] || t.canStart)).slice(0, 3);
    const tier2Left = el('div', {},
      focusTask && !fact && !focusTask.canStart
        ? el('div', {}, el('strong', {}, '等待原因：'), explainWaiting(focusTask, current, live.tasks))
        : el('div', {},
            el('strong', {}, '并行与可开工：'),
            parallelTasks.length
              ? parallelTasks.map((t) => t.dish + '·' + t.title + (current.facts[t.id] ? '（进行中）' : '（可开始）')).join('；')
              : '当前无其他可并行步骤'),
      el('div', { class: 'dock-station-strip', style: 'margin-top:8px' }, ...stations.map(buildRailBtn)));
    const tier2Right = el('div', {},
      focusTask ? renderImpactBlock(focusTask, current, live) : null);

    const tier3 = sceneDockExpanded ? el('div', { class: 'dock-tier3' },
      el('div', {}, focusTask ? taskInstructions(focusTask, current) : null),
      el('div', {}, guide.top, guide.more)) : null;

    bodyHost.replaceChildren(...[tier1, el('div', { class: 'dock-tier2' }, tier2Left, tier2Right), tier3].filter(Boolean));
    requestAnimationFrame(updateViewportInsets);
  }

  function use(id, now) {
    const entries = tasksByStation.get(id) || [];
    const active = entries.filter((task) => ['running', 'paused'].includes(current.facts[task.id]?.status));
    const overdue = active.filter((task) => current.facts[task.id].status === 'running' && current.facts[task.id].deadline <= now);
    if (overdue.length) {
      if (id === cueStation && cue.action === 'check') return ['due', '到点检查'];
      return overdue.some((task) => firstStation.get(task.id) === id) ? ['queued', '待检查'] : ['held', '同步骤占用'];
    }
    if (active.some((task) => current.facts[task.id].status === 'running')) return ['busy', '进行中'];
    if (active.length) return ['paused', '已暂停'];
    if (entries.some((task) => current.facts[task.id]?.status === 'done' && !current.facts[task.id].prepared &&
      now - current.facts[task.id].end <= attention.completedMs)) {
      return ['complete', '刚完成'];
    }
    return entries.some((task) => task.canStart) ? ['ready', '可开始'] : ['idle', '空闲'];
  }

  function refreshDueQueue(now) {
    // Preserve stable alert order (earliest deadline first, never auto-swap focus)
    const overdueTasks = pending
      .filter((t) => current.facts[t.id]?.status === 'running' && current.facts[t.id].deadline <= now)
      .sort((a, b) => current.facts[a.id].deadline - current.facts[b.id].deadline || a.id.localeCompare(b.id));
    if (overdueTasks.length < 1) {
      dueQueueNode.hidden = true;
      return;
    }
    dueQueueNode.hidden = false;
    dueQueueNode.replaceChildren(
      el('strong', {}, overdueTasks.length > 1 ? '同时到点（' + overdueTasks.length + ' 项，按顺序处理）：' : '计时到点：'),
      ...overdueTasks.map((t) => button(t.dish + ' · ' + t.title, () => {
        select(firstStation.get(t.id) ?? '', false, t.id);
      }, 'due-queue-btn', { 'aria-pressed': String(sceneTask === t.id) })));
  }

  function refresh(now, currentCue = {}) {
    cue = currentCue;
    cueStation = firstStation.get(cue.id) ?? '';
    refreshDueQueue(now);
    const statuses = new Map();
    for (const st of stations) {
      const [kind, label] = use(st.id, now);
      statuses.set(st.id, kind);
      const tile = stationButtons.get(st.id);
      if (tile && tile.dataset.status !== kind) {
        tile.dataset.status = kind;
        const small = tile.querySelector('.rail-state');
        if (small) small.textContent = label;
      }
      tile?.setAttribute('aria-pressed', String(st.id === sceneStation));
    }
    const signature = JSON.stringify([sceneStation, ...statuses]);
    if (signature !== previousSignature) {
      scene.setState(statuses, sceneStation);
      previousSignature = signature;
    }
  }

  function select(id, from3d, taskId = '') {
    sceneStation = id;
    sceneTask = taskId;
    if (dockCollapsed) dockCollapsed = false;
    renderDock();
    refreshClocks();
  }

  if (!tasksByStation.has(sceneStation)) sceneStation = '';
  dock.append(dueQueueNode, diffHost, bodyHost);
  renderDock();

  const shell = el('div', { class: 'immersive-shell' }, canvasHost, topBar, dock);
  return {
    section: shell,
    refresh,
    resize: () => { scene.resize(); updateViewportInsets(); },
    setLighting: (mode) => scene.setLighting(mode),
    setFraming: (id) => scene.setFraming(id),
    dispose: () => scene.dispose?.(),
  };
}

/* ==================== PURE LIST MODE (LEFT COOKWARE RAIL + RIGHT STEPS) ==================== */
function cookingList(current, pending, queueOpen) {
  const stations = [...live.stations, ...kitchenAreas];
  const guide = cookingStepGuide(current, pending, (id) => open(id, true), { open: queueOpen });
  const byTask = new Map(pending.map((task) => [task.id, task]));
  const detail = el('section', { id: 'cooking-step-detail', 'aria-label': '工序详情', tabindex: '-1' });
  liveSequence = { refresh: (now) => guide.refresh(now, focusedCookingTask) };

  const railButtons = new Map();
  function selectStationInList(stationId) {
    selectedStation = selectedStation === stationId ? '' : stationId;
    for (const [id, btn] of railButtons) {
      btn.setAttribute('aria-pressed', String(id === selectedStation));
    }
    if (selectedStation) {
      const matched = pending.find((t) =>
        (current.facts[t.id]?.lanes ?? t.lanes).includes(selectedStation) ||
        (selectedStation === '备菜台' && !t.serving) ||
        (selectedStation === '出餐台' && t.serving));
      if (matched) open(matched.id, true);
      else detail.replaceChildren(el('div', { class: 'task-card' },
        el('h3', {}, assistantLane(selectedStation, current)),
        el('p', { class: 'muted' }, '这个厨具当前空闲，没有待执行工序。')));
    }
  }

  function open(id, focus) {
    const task = byTask.get(id) ?? pending[0];
    focusedCookingTask = task?.id ?? '';
    if (task) {
      detail.replaceChildren(executionCard(task, current, true));
    } else {
      detail.replaceChildren(el('div', { class: 'good' }, '这桌菜的全部步骤都已完成，可以保存并结束本餐。'));
    }
    if (focus) {
      refreshClocks();
      detail.focus({ preventScroll: true });
    }
  }

  const rail = el('aside', { class: 'cookware-rail', 'aria-label': '厨具清单' },
    ...stations.map((st) => {
      const btn = el('button', {
        type: 'button', class: 'rail-item', 'data-station-id': st.id,
        'aria-pressed': String(st.id === selectedStation),
        click: () => selectStationInList(st.id),
      },
      cookwareSvg(st.kind),
      el('span', { class: 'rail-meta' },
        el('span', { class: 'rail-name' }, shortStationName(st.id, current)),
        el('span', { class: 'rail-state' }, '空闲')),
      el('span', { class: 'rail-dot', 'aria-hidden': 'true' }));
      railButtons.set(st.id, btn);
      return btn;
    }));

  open(focusedCookingTask, false);
  const rightCol = el('div', { class: 'cooking-queue' },
    renderDelayDiffBanner(),
    detail,
    guide.top,
    guide.more);

  return el('div', { class: 'cooking-list-shell' }, rail, rightCol);
}

function placeExecution(execution, immersive) {
  const dialog = get('immersive-kitchen');
  if (immersive) {
    if (execution.parentNode !== dialog) dialog.append(execution);
    if (!dialog.open) {
      dialog.append(get('notice'));
      dialog.showModal();
    }
    cookingScene?.resize();
  } else if (execution.parentNode === dialog) {
    dialog.close();
    get('execution-anchor').after(execution);
    document.body.append(get('notice'));
  }
}

function drawExecution() {
  const current = state.current;
  if (!current || current.phase !== 'cooking') return;
  cookingScene?.dispose?.();
  live = computeFor('live', current);
  const pending = live.tasks.filter((task) => !['done', 'cancelled'].includes(current.facts[task.id]?.status));
  const completed = live.tasks.length - pending.length;
  const last = current.events.at(-1);
  const execution = get('execution');
  const threeDimensional = current.cookingView === '3d';
  const queueOpen = execution.querySelector(threeDimensional ? '.scene-queue' : '.cooking-queue > .step-rest')?.open;

  if (sceneTask && !pending.some((task) => task.id === sceneTask)) {
    sceneTask = '';
    sceneStation = '';
  }

  if (threeDimensional) {
    cookingScene = cookingWorkbench(current, pending, queueOpen);
    execution.hidden = false;
    execution.replaceChildren(cookingScene.section);
    placeExecution(execution, page === 'planner');
    refreshClocks();
    return;
  }

  cookingScene = undefined;
  const queue = cookingList(current, pending, queueOpen);
  execution.hidden = false;
  execution.replaceChildren(el('section', { class: 'panel cooking-workbench' },
    el('header', { class: 'cooking-heading' },
      el('div', { class: 'heading' },
        el('h2', {}, '整桌做饭步骤'),
        el('div', { class: 'actions' },
          button('做饭助手', openMealAssistant),
          button('切换到 3D 厨房', () => changeCookingView('3d'), 'secondary', { id: 'switch-cooking-view' }),
          button(completed === live.tasks.length ? '保存并结束本餐' : '结束本餐',
            () => finishMeal(completed === live.tasks.length), completed === live.tasks.length ? 'primary' : 'secondary'))),
      metrics([['目标上桌', time(current.brief.target)], ['预计上桌', time(live.ready)],
        ['已完成步骤', completed + ' / ' + live.tasks.length]]),
      last ? el('p', { class: 'meta', 'aria-live': 'polite' },
        last.message === '确认完成' ? last.title + ' 已完成' : last.message + ' · ' + last.title) : null,
      live.notes.length ? el('details', { class: 'step-rest' },
        el('summary', {}, '出菜提醒 · ' + live.notes.length + ' 项'),
        ...live.notes.map((note) => el('p', { class: 'warn' }, note))) : null),
    queue));
  placeExecution(execution, false);
  refreshClocks();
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
  lastDelayDiff = null;
  cookingScene?.dispose?.();
  cookingScene = undefined;
  liveSequence = undefined;
  placeExecution(get('execution'), false);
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
      item.events.length ? el('details', { class: 'step-rest' }, el('summary', {}, '查看执行记录'),
        el('ul', {}, ...item.events.map((event) =>
          el('li', {}, time(event.at) + ' · ' + event.message + ' · ' + event.title)))) : null,
      el('div', { class: 'actions', style: 'margin-top:12px' },
        button('记录这餐', () => openPostForMeal(item)),
        button('再做这桌菜', () => {
          if (state.current?.phase === 'cooking') return notify('请先结束正在进行的这餐。');
          fill({ ...item.brief, target: Date.now() + 75 * minutesMs, locked: item.ids });
          showPage('planner');
          form.scrollIntoView();
        }, 'primary'))));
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
for (const tab of document.querySelectorAll('[data-page]')) {
  tab.addEventListener('click', () => {
    if (tab.dataset.page === 'journal') photoOnly = false;
    if (tab.dataset.page === 'library') recipeFilter = '全部';
    showPage(tab.dataset.page);
  });
}
for (const btn of document.querySelectorAll('.home-light-bar [data-lighting]')) {
  btn.addEventListener('click', () => setGlobalLighting(btn.dataset.lighting));
}

get('sample').addEventListener('click', () => {
  const { chicken, greens, soup, rice } = publishedExamples;
  fill({ ...defaults(), people: 3, count: 4, request: '',
    locked: [chicken, greens, soup, rice].filter((id) => catalogById.has(id)) });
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
  renderLibrary({ previousLimit });
});
form.addEventListener('submit', generate);
for (const name of checkFields) controls[name].addEventListener('change', renderKitchenSummary);

/* Helper hook for reproducible Camera A/B/C verification & debugging */
window.wechefDebug = {
  setFraming: (id) => cookingScene?.setFraming?.(id),
  setLighting: (mode) => setGlobalLighting(mode),
  getState: () => ({ page, lighting: kitchenLighting, cookingView: state.current?.cookingView }),
};

async function init() {
  fill(defaults());
  syncHomeKitchen();
  const files = ['recipe_library.json', 'recipe_localizations.json', 'recipe_covers.json'];
  const [recipes, translation, covers] = await Promise.all(files.map(async (file) => {
    const response = await fetch('/assets/' + file);
    if (!response.ok) throw new Error('菜谱文件加载失败。');
    return response.text();
  }));
  catalog = compute('init', { recipes, translation, covers });
  const coverRecords = JSON.parse(covers);
  updatedRecipeIds = new Set(Object.keys(coverRecords)
    .filter((id) => coverRecords[id]?.team_updated === true));
  libraryCatalog = [...catalog];
  catalogById = new Map(catalog.map((dish) => [dish.id, dish]));
  wheelDishes = Object.values(publishedExamples).filter((id) => catalogById.has(id)).slice(0, 4).map((id) => {
    const dish = catalogById.get(id);
    const imageElement = photo(dish);
    if (!imageElement) return null;
    imageElement.loading = 'eager';
    imageElement.alt = '';
    return { id, name: dish.name, imageElement };
  }).filter(Boolean);
  get('wheel-prev').hidden = get('wheel-next').hidden = wheelDishes.length < 2;
  turnRecipeWheel();

  const service = get('service');
  service.textContent = '菜谱已就绪';
  json('/demo/health').then((health) => {
    modelAvailable = health.configured;
  }).catch(() => {});
  try {
    const ws = await json('/web/workspace', { headers: workspaceHeaders });
    revision = ws.revision;
    if (ws.state) state = { ...state, ...ws.state };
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
  setGlobalLighting(kitchenLighting);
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

function recipePhoto(dish, click) {
  const image = photo(dish);
  return image ? el('button', { type: 'button', class: 'recipe-photo',
    click, 'aria-label': '查看' + dish.name }, image) : el('div', { class: 'placeholder-photo' }, dish.kind);
}

function renderHome() {
  const cookingNow = state.current?.phase === 'cooking';
  const resumeHome = get('resume-home');
  const startHome = get('start-plan-home');
  if (resumeHome) resumeHome.hidden = !cookingNow;
  if (startHome) {
    startHome.className = cookingNow ? 'secondary' : 'primary';
    startHome.textContent = cookingNow ? '重新安排一餐' : '开始安排这顿饭';
  }
  syncHomeKitchen();
  const picks = Object.values(publishedExamples).map((id) => catalogById.get(id)).filter(Boolean).slice(0, 4);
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
  { slot: '早餐', title: '燕麦与茶叶蛋', ids: [publishedExamples.oats, publishedExamples.teaEgg, publishedExamples.cucumber] },
  { slot: '午餐', title: '家常米饭搭配', ids: [publishedExamples.rice, publishedExamples.chicken, publishedExamples.greens] },
  { slot: '晚餐', title: '白灼虾与时蔬', ids: [publishedExamples.rice, publishedExamples.shrimp, publishedExamples.greens] },
];
const dishNames = (ids) => ids.map((id) => catalogById.get(id)?.name || id).join('、');
const dayString = () => dateInput(new Date()).slice(0, 10);

function prepareFrom(idea, date) {
  if (state.current?.phase === 'cooking') return notify('请先结束正在进行的这餐。');
  const when = date ? new Date(date + 'T' + ({ 早餐: '08:00', 午餐: '12:00', 晚餐: '18:30' }[idea.slot])) : null;
  const brief = {
    ...defaults(), ...(idea.brief || {}), count: idea.ids.length,
    locked: idea.ids, target: when?.getTime() > Date.now() ? when.getTime() : Date.now() + 75 * minutesMs,
    steamer: idea.ids.includes('fish') || idea.ids.includes('steam_egg') || defaults().steamer,
  };
  fill(brief);
  showPage('planner');
  form.scrollIntoView({
    behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
    block: 'start',
  });
}

function renderDesign() {
  get('meal-templates').replaceChildren(...mealTemplates.filter((idea) => idea.ids.every((id) => catalogById.has(id))).map((idea) =>
    el('article', { class: 'panel template' },
      photo(catalogById.get(idea.ids[1]), 'post-photo'),
      el('p', { class: 'meta' }, idea.slot),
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
    clock.textContent = remaining ? formatRemaining(remaining) : '00:00 · 时间到，请检查实际状态';
  } else if (draft.remaining != null) {
    clock.textContent = '暂停 ' + formatRemaining(draft.remaining);
  }
}

function renderGuide(delta = 0) {
  const draft = state.guides[guideId];
  const dish = computeFor('recipe', draft, { id: guideId, spoon: state.profile.spoon });
  const step = dish.directions[draft.index];
  const estimate = step.minutes || Math.max(1, Math.round(dish.minutes / dish.directions.length));
  const timerActive = draft.deadline || draft.remaining != null;
  const changeStep = (d) => {
    draft.index += d;
    persist();
    renderGuide(d);
  };
  const content = get('guided-content');
  content.replaceChildren(
    el('h2', { id: 'guided-title' }, dish.name),
    el('p', { class: 'meta' }, '第 ' + (draft.index + 1) + ' / ' + dish.directions.length + ' 步'),
    el('progress', { class: 'guided-progress', 'aria-label': '做菜步骤进度',
      value: draft.index + 1, max: dish.directions.length }),
    el('div', { class: 'guided-stage' },
      el('h3', { tabindex: '-1' }, step.title),
      el('p', { class: 'guided-step' }, step.detail),
      step.image ? el('img', { class: 'guided-image', src: '/assets/' + step.image, alt: step.title }) : null),
    el('div', { class: 'task-card' },
      timerActive && draft.timerStep != null
        ? el('p', { class: 'meta' }, dish.directions[draft.timerStep]?.title || step.title)
        : null,
      el('div', { id: 'guided-clock', class: 'clock' }, timerActive ? '' : formatRemaining(estimate * 60_000)),
      el('div', { class: 'actions', style: 'margin-top:12px' },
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
    el('details', { class: 'step-rest' }, el('summary', {}, '查看食材和用量'), amounts(dish.ingredients)),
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
  const postForm = get('post-form');
  postForm.hidden = photoOnly;
  const layout = postForm.parentElement;
  layout.classList.toggle('album', photoOnly);
  get('journal-title').textContent = photoOnly ? '美食相册' : '厨房动态';
  get('journal-title').nextElementSibling.textContent = photoOnly
    ? '浏览你为每一餐保存的成品照片。' : '记录做菜心得，为成品照片留一个安静的位置。';
  const posts = state.posts.filter((post) => !photoOnly || post.photo);
  const topics = photoOnly ? null : el('section', { class: 'panel' },
    el('h2', {}, '日常做法笔记'),
    el('h3', {}, '一口锅怎么安排一桌菜？'),
    el('p', { class: 'meta' }, '先安排不用占锅的备菜。电饭锅工作时，还可以继续切配。'),
    button('试着排一桌', () => showPage('planner'), 'text-action'));
  const content = [
    topics,
    photoOnly ? el('div', { class: 'actions', style: 'margin-bottom:12px' },
      button('返回厨房动态', () => { photoOnly = false; renderJournal(); })) : null,
    ...posts.map((post) => {
      const image = post.photo ? el('img', { class: 'post-photo', alt: post.title, hidden: '' }) : null;
      if (image) photoUrl(post.id).then((url) => { image.src = url; image.hidden = false; }).catch(() => {});
      return el('article', { class: 'panel' },
        el('h2', {}, post.title),
        el('p', { class: 'meta' }, new Date(post.at).toLocaleString('zh-CN')),
        post.body ? el('p', {}, post.body) : null,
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
              const link = el('a', { href: await photoUrl(post.id), download: 'Wechef微厨照片.jpg' });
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
let lastViewportMobile = isMobileViewport();
window.addEventListener('resize', () => {
  const nowMobile = isMobileViewport();
  if (get('immersive-kitchen').open) {
    if (nowMobile !== lastViewportMobile) {
      lastViewportMobile = nowMobile;
      drawExecution();
    } else {
      cookingScene?.resize();
    }
  } else {
    lastViewportMobile = nowMobile;
    if (page === 'home') homeKitchen?.scene?.resize();
  }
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
  lastKitchenSavedSignature = JSON.stringify(settings);
  for (const name of ['cooks', 'burners']) controls[name].value = settings[name];
  for (const name of checkFields) controls[name].checked = settings[name];
  planToolQuantities = settings.toolQuantities;
  renderKitchenSummary();
  updateKitchenPreview();
  syncHomeKitchen();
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
  syncHomeKitchen();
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
  const postForm = event.currentTarget;
  const submit = postForm.querySelector('[type=submit]');
  const title = postForm.elements.title.value.trim();
  if (!title) return notify('请写下这顿饭的标题。');
  const file = postForm.elements.photo.files[0];
  const id = crypto.randomUUID();
  submit.disabled = true;
  try {
    if (file) await storePhoto(file, id);
    state.posts.unshift({
      id, title, body: postForm.elements.body.value.trim(),
      photo: Boolean(file), meal: postForm.dataset.meal || null, at: Date.now(),
    });
    postForm.reset();
    delete postForm.dataset.meal;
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
