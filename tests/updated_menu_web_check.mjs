import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFile } from 'node:fs/promises';
// Run with the desktop server URL and compiled planner.js as arguments.
const origin = process.argv[2];
const context = vm.createContext({});
vm.runInContext(await readFile(process.argv[3], 'utf8'), context);
const assets = await Promise.all(['recipe_library.json','recipe_localizations.json','recipe_covers.json']
  .map(async name => (await fetch(origin+'/assets/'+name)).text()));
const call = (method, data) => JSON.parse(context.kitchenPlanner(method,JSON.stringify(data)));
const all = call('init',{recipes:assets[0],translation:assets[1],covers:assets[2]});
assert(Array.isArray(all));
const updated = new Set(Object.entries(JSON.parse(assets[2])).filter(([,v])=>v.team_updated).map(([id])=>id));
assert(updated.size >= 3);
assert.deepEqual(new Set(all.map(({ id }) => id)), updated);
assert.equal(all.length, updated.size);
assert(JSON.parse(assets[0]).recipes.every(({ id }) => updated.has(id)));
assert(Object.keys(JSON.parse(assets[1])).every(id => updated.has(id)));
assert(!call('named', { request: '番茄炒蛋' }).includes('egg'));

const now = Date.now();
const brief = {
  scene:'日常晚餐', people:3, count:3, budget:200, target:now+7200000, request:'推荐三道家常菜', avoid:'',
  cooks:2, burners:2, wok:true, steamer:true, rice:true, oven:true, microwave:true, inventory:'', locked:[],
};
const fresh = call('propose',{brief,now});
assert(fresh.ids, JSON.stringify(fresh));
const plan = call('plan',{brief,menu:fresh.ids,now,prepared:[],tableGuide:true});
assert(plan.status,JSON.stringify(plan));
assert((plan.feasibleSwap ?? []).every(id=>updated.has(id)));
assert(plan.adjustments.every(option=>option.ids.every(id=>updated.has(id))));
const priceFixture = JSON.parse(assets[0]);
for (const row of priceFixture.recipes) {
  if (updated.has(row.id)) row.priceForFour ??= 20;
}
call('init',{recipes:JSON.stringify(priceFixture),translation:assets[1],covers:assets[2]});
const priced = call('propose',{brief,now});
assert(priced.modelRequest, JSON.stringify(priced));
for (const ids of [fresh.ids, priced.ids, priced.modelRequest.eligible_ids, priced.modelRequest.ranked_ids]) {
  assert(ids.length > 0);
  assert(ids.every(id=>updated.has(id)),JSON.stringify(ids.filter(id=>!updated.has(id))));
}
if (fresh.modelRequest) assert(fresh.modelRequest.eligible_ids.every(id=>updated.has(id)));
const old = {brief:{...brief,count:1,locked:['egg']},menu:['egg'],now,prepared:[],tableGuide:true};
assert.match(call('propose',{...old,brief:{...old.brief,request:''}}).error,/已更新/);
assert.match(call('plan',old).error,/已更新/);
assert.match(call('balance',old).error,/已更新/);
assert.equal(call('plan',{...old,suggest:false}).error,undefined);
const bad = await fetch(origin+'/web/recommend-menu',{
  method:'POST', headers:{'Content-Type':'application/json'},
  body:JSON.stringify({...priced.modelRequest,eligible_ids:[...priced.modelRequest.eligible_ids,'egg'],fallback_ids:priced.ids}),
});
assert.equal(bad.status,422);
assert.match((await bad.json()).error,/已更新/);
console.log('Verified local recommendation, model candidates, manual selection, balance, plan, old execution, and desktop HTTP recommendation.');
