"""Build the app's recipe asset from local, licensed source snapshots."""
import argparse
from collections import Counter
import hashlib
import html
import json
from pathlib import Path
import re
import subprocess
from urllib.parse import quote

if __package__:
    from .recipe_timing import annotate
else:
    from recipe_timing import annotate


KIND = {'aquatic': '荤菜', 'breakfast': '早餐', 'condiment': '调味', 'dessert': '甜点',
        'drink': '饮品', 'meat_dish': '荤菜', 'semi-finished': '备料', 'soup': '汤',
        'staple': '主食', 'vegetable_dish': '蔬菜'}
LEGACY = '米饭 葱油拌面 清蒸鲈鱼 香煎鲈鱼 香菇鸡腿 糖醋排骨 青椒牛肉 番茄炒蛋 西红柿炒鸡蛋 香菇豆腐 蒜蓉生菜 清炒西兰花 蒸西兰花 蒸玉米 拍黄瓜 盐水花生 小葱拌豆腐 蒜香虾 番茄蛋汤 蒸水蛋 荷兰豆炒鸡片 蒜香茄子 蒜炒菠菜 香煎豆腐 鸡茸玉米蛋花汤 醋香手撕包菜 胡萝卜炒土豆丝 胡萝卜米粥 蒜香杏鲍菇 宫保鸡丁 水煮牛肉'.split()
UNSUPPORTED = re.compile(r'空气炸锅|高压锅|破壁机|面包机|低温慢煮|发酵[数几一二三四五六七八九十0-9]+天|生腌|生食|sous.vide|pressure cooker|air fryer|canning jars|\bferment\w* .{0,25}\bdays\b|\boat bran starter\b', re.I)
SAFETY = re.compile(r'(?:(?:洗净|清洗)(?:鸡腿|鸡肉|鸡翅|整鸡)|(?:鸡腿|鸡肉|鸡翅|整鸡).{0,7}(?:冲洗|洗净|洗干净)|(?:wash|rinse) (?:the )?(?:raw )?(?:whole )?(?:chicken|turkey))', re.I)
COOKER_ACTIVITIES = [
    (r'电饭[锅煲]|rice cooker', ('cook', 'rice_cooker'), '电饭锅烹调', 24),
    (r'烤箱|烤盘|烘烤|\b(?:oven|preheat|bake|roast|broil)\b', ('cook', 'oven'), '烤箱烹调', 25),
    (r'微波炉|\bmicrowave\b', ('cook', 'microwave'), '微波加热', 4),
    (r'蒸锅|蒸笼|隔水蒸|上锅蒸|上汽|蒸\s*\d|\b(?:steamer|steam)\b', ('cook', 'burner', 'steamer'), '隔水蒸制', 12),
    (r'[锅煎炒煮炖焖炸焯]|小火|中火|大火|出锅|油热|煮沸|烧开|\b(?:pot|saucepan|skillet|wok|fry|fried|frying|simmer|boil|stir[- ]?fry|sauté|saute|heat|sear|stove|grill|barbecue|braise)\b', ('cook', 'burner', 'wok'), '用锅烹调', 7),
]
EN_KINDS = [('汤', r'\b(soup|stew|broth)\b'), ('甜点', r'\b(cookie|cake|pie|dessert|brownie|muffin|pudding)s?\b'), ('主食', r'\b(pasta|noodles?|bread|rice|pancakes?|pizza)\b'), ('凉菜', r'\bsalad\b'), ('荤菜', r'\b(chicken|beef|lamb|shrimp|salmon|fish|pork)\b')]


def clean(value):
    value = re.sub(r'!\[[^\]]*\]\([^\n]+?\)', '', value)
    value = re.sub(r'\[([^\]]+)\]\((?:https?://|[./])[^)]+\)', r'\1', value)
    for _ in range(3):
        value = re.sub(r'\[\[(?:Cookbook:)?(?:[^\[\]|]+\|)?([^\[\]]+)\]\]', r'\1', value)
    value = re.sub(r'<ref\b[^>]*>.*?</ref>|<ref\s[^>]*?/>|<!--.*?-->', '', value, flags=re.S | re.I)
    value = re.sub(r"<[^>]+>|\*\*|__|`|'{2,}", '', value)
    return re.sub(r'\s+', ' ', html.unescape(value)).strip(' :;；。')


def sections(text, wiki):
    header = r'^==\s*([^=\n]+?)\s*==\s*$' if wiki else r'^## (.+?)\s*$'
    matches = list(re.finditer(header, text, re.M))
    return {m.group(1).strip().lower(): text[m.end():matches[i+1].start() if i+1 < len(matches) else len(text)]
            for i, m in enumerate(matches)}


def lines(text, pattern):
    result = []
    for line in text.splitlines():
        match = re.match(pattern, line.strip())
        if match:
            entry = clean(match.group(1))
            if entry and '{{' not in entry and '[[' not in entry and len(entry) <= 750:
                result.append(entry)
    return result


def kitchen_steps(items):
    result = []
    heated = None
    for detail in items:
        found = next(((needs, title, fallback) for pattern, needs, title, fallback in COOKER_ACTIVITIES
                      if re.search(pattern, detail, re.I)), None)
        if found:
            heated = found
        elif heated and re.search(r'翻面|翻匀|继[续續]|收汁|搅拌至|\b(?:stir|continue|turn over|reduce|flip|until)\b', detail, re.I):
            found = heated
        needs, title, fallback = found or (('cook',), '备菜与处理', 4)
        if not found and re.search(r'装盘|上桌|\b(?:serve|plate|garnish)\b', detail, re.I):
            title, fallback = '装盘上桌', 2
        estimate = re.findall(r'(\d+(?:\.\d+)?)(?:\s*[~～–—-]\s*(\d+(?:\.\d+)?))?\s*(分钟|小时|秒|minutes?\b|hours?\b|mins?\b|seconds?\b)', detail, re.I)
        minutes = fallback
        if estimate:
            minutes = max(1, min(720, round(sum(float(last or first) * (60 if unit.lower() in ('小时','hour','hours') else 1/60 if unit.lower().startswith(('秒','sec')) else 1) for first,last,unit in estimate))))
        elif re.search(r'腌制|静置|\b(?:marinate|rest|chill)\b', detail, re.I):
            minutes = max(15, minutes)
        result.append({'title': title, 'detail': detail, 'minutes': minutes, 'needs': needs})
    if result and any('wok' in step['needs'] for step in result):
        result.append({'title':'清洗炒锅','detail':'关火后等锅稍降温，清洁锅具，给下一道菜腾出锅。','minutes':3,'needs':['cook','wok']})
    return result


def china(path, source_root, revision):
    kind = KIND.get(path.relative_to(source_root/'dishes').parts[0])
    raw = path.read_text(encoding='utf-8-sig')
    name = re.sub(r'的做法$', '', (re.search(r'^# (.+)', raw, re.M) or [None, path.stem])[1].strip())
    if kind is None or name in LEGACY:
        return None
    blocks = sections(raw, False)
    amounts_text = next((value for key,value in blocks.items() if key.startswith('计算')), '')
    ingredients = lines(amounts_text, r'^[-*+]\s+(.+)')
    if not ingredients:
        ingredients = lines(next((value for key,value in blocks.items() if '原料' in key or '食材' in key), ''), r'^[-*+]\s+(.+)')
    method = next((value for key,value in blocks.items() if key.startswith(('操作','做法','步骤'))), '')
    if re.search(r'^###\s', method, re.M):
        # Some pages have several complete variants. Retain one complete variant.
        variants = re.split(r'^###\s[^\n]+$', method, flags=re.M)
        method = next((part for part in variants if len(lines(part,r'^(?:[-*+]|\d+[.)、])\s*(.+)')) >= 2), method)
    steps = lines(method, r'^(?:[-*+]|\d+[.)、])\s+(.+)')
    if not steps:
        steps = [clean(i) for i in re.split(r'\n\s*\n', method) if len(clean(i)) >= 12 and not i.strip().startswith('![')]
    servings = re.search(r'(?:够|适合|供|可供)\s*(\d{1,2})\s*人', amounts_text)
    source_path = path.relative_to(source_root).as_posix()
    return record('htc_'+hashlib.sha256(source_path.encode()).hexdigest()[:18], name, kind, '中文家常菜', ingredients, steps,
                  int(servings[1]) if servings else None, 'https://github.com/Anduin2017/HowToCook/blob/'+revision+'/'+quote(source_path), 'Unlicense')


def international(page):
    raw = page['text']
    name = page['title'].removeprefix('Cookbook:')
    if re.search(r'{{\s*(?:PD|copyright|fair use|copyvio|no licence|cc-by-nc|GFDL)|\[\[Category:.*(?:nominated for deletion|unpatrolled)', raw, re.I):
        return None
    blocks = sections(raw, True)
    ingredients = [item for key, value in blocks.items() if key.startswith('ingredient') for item in lines(value, r'^\*+\s*(.+)')]
    steps = [item for key,value in blocks.items() if key.startswith(('procedure','direction','preparation','instruction','method','steps'))
             for item in lines(value, r'^(?:#+|\*+|\d+[.)])\s*(.+)')]
    method = ' '.join(steps)
    if re.search(r'\b(?:deep[- ]?fry|grill|barbecue|smok(?:e|er|ing)|open flame|tandoor)\b', method, re.I):
        return None
    counts = re.findall(
        r"(?im)\|[ \t]*servings[ \t]*=[ \t]*(\d{1,2})(?:[ \t]+(?:servings|people|portions))?[ \t]*(?=\||\n|}})|^[ \t]*(?:\*+|\'\'+|;+)?[ \t]*(?:serves|servings)[ \t]*:?[ \t]*(\d{1,2})(?:[ \t]+(?:people|servings|portions))?[ \t]*[.\':]?[ \t]*$",
        raw,
    )
    values = {int(a or b) for a, b in counts}
    servings = next(iter(values)) if len(values) == 1 else None
    kind = next((kind for kind,regex in EN_KINDS if re.search(regex, name,re.I)), '异国菜')
    return record('wb_'+str(page['id']), name, kind, '国际菜谱', ingredients, steps, servings,
                  'https://en.wikibooks.org/w/index.php?oldid='+str(page['rev']), 'CC BY-SA 4.0')


def record(key, name, kind, category, ingredients, steps, servings, source, license_name):
    if not (2 <= len(ingredients) <= 40 and 2 <= len(steps) <= 36 and 1 <= len(name) <= 100):
        return None
    full = ' '.join([name,*ingredients,*steps])
    if UNSUPPORTED.search(full) or SAFETY.search(full):
        return None
    mapped = kitchen_steps(steps)
    if any(re.search(r'{{|https?://|<script', text, re.I) for text in (*ingredients,*steps)):
        return None
    # Keep the original so mixed units and portion ranges cannot be mistranscribed.
    items = [measure(raw, category == '中文家常菜') for raw in ingredients]
    tags = [category]
    if re.search(r'辣椒|辣油|\b(chil+l?i|cayenne|hot sauce)\b', ' '.join(ingredients), re.I):
        tags.append('辣')
    if name.startswith(('清蒸', '清炒', '白灼')):
        tags.append('清淡')
    if re.search(r'豆瓣酱|花椒|川味|麻辣', name+' '+full[:400]):
        tags.append('川菜')
    return dict(id=key, name=name, kind=kind, collection=category, tags=tags,
                servings=servings if servings and 1 <= servings <= 40 else None,
                ingredients=items, steps=mapped, source=source, license=license_name)


def measure(raw, chinese):
    item = {'name': raw, 'raw': raw}
    units = {'g':'克','kg':'千克','ml':'mL','l':'L','克':'克','千克':'千克','毫升':'mL','升':'L',
             '个':'个','只':'只','瓣':'瓣','根':'根','片':'片','tbsp':'汤匙','tsp':'茶匙'}
    if chinese:
        match = re.fullmatch(r'([\u3400-\u9fffA-Za-z ]{1,20}?)\s*(?:约\s*)?(\d+(?:\.\d+)?)\s*(克|千克|毫升|升|kg|g|ml|l|个|只|瓣|根|片)(?:\s*[（(][^）)]*[）)])?\s*', raw, re.I)
        if match:
            name, quantity, unit = match.groups()
    else:
        match = re.fullmatch(r'(\d+(?:\.\d+)?)\s*(kg|g|ml|l|tbsp|tsp)\s+(.+)', raw, re.I)
        if match:
            quantity, unit, name = match.groups()
    if match and float(quantity) > 0:
        item.update(name=name.strip(), quantity=float(quantity), unit=units[unit.lower()])
    if chinese and re.search(r'盐|酱|生抽|老抽|香醋|料酒|糖|淀粉|食用油|胡椒|辣椒粉|味精|蚝油', item['name']):
        item['seasoning'] = True
    return item


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--howtocook', type=Path, required=True)
    parser.add_argument('--wikibooks', type=Path)
    parser.add_argument('--featured', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    revision = subprocess.check_output(['git','rev-parse','HEAD'], cwd=args.howtocook, text=True).strip()
    recipes = {entry['id']:entry for entry in json.loads(args.featured.read_text(encoding='utf-8'))}
    for path in sorted((args.howtocook/'dishes').rglob('*.md')):
        entry = china(path, args.howtocook, revision)
        if entry:
            recipes[entry['id']] = entry
    if args.wikibooks:
        with args.wikibooks.open(encoding='utf-8') as feed:
            for line in feed:
                entry = international(json.loads(line))
                if entry:
                    recipes[entry['id']] = entry
    data = {'version':1,'recipes':list(recipes.values())}
    for recipe in data['recipes']:
        annotate(recipe)
    args.output.write_text(json.dumps(data, ensure_ascii=False, separators=(',',':'))+'\n', encoding='utf-8')
    print(dict(Counter(recipe['collection'] for recipe in recipes.values())))


if __name__ == '__main__':
    main()
