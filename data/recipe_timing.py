"""Offline, conservative timing annotations. Never change a source frame index."""
import re

DANGER = re.compile(
    r'爆炒|翻炒|炒香|爆香|煸炒|热油|油热|滑油|煎|(?<!空气)炸|收汁|勾芡|搅拌|搅动|翻面|'
    r'烙|翻动|炒匀|开盖|换水|按压|间歇|中途|每隔|间隔|反复|不停|不断|分次|分批|多次|粘锅|糊锅|浓稠|糖色|'
    r'\b(?:stir\w*|deep[- ]?fr\w*|fr[yie]\w*|sear|flip|rotate|turn|baste|whisk|mix|toss|broil|grill|check|frequently|occasionally|every|halfway)\b',
    re.I)
TIME = re.compile(r'(?<![\d.])(\d+)(?:\s*[~～–—-]\s*(\d+))?\s*(分钟|小时|minutes?\b|mins?\b|hours?\b)', re.I)
REST = re.compile(r'腌制?|静置|冷藏|浸泡|泡发|醒面|发酵|放凉|\b(?:marinate|chill|rest|refrigerate|soak|let rise)\b', re.I)
SLOW = re.compile(r'小火.{0,9}[焖炖煲煨煮]|慢炖|慢煮|\bsimmer\b', re.I)
DEVICES = {
    ('oven',): (r'烘烤|烤(?:制|约|箱)?\s*\d|烤箱.{0,16}分钟|\b(?:bake|roast)\b', '烤箱烘烤'),
    ('rice_cooker',): (r'煮饭模式|开启.*档|启动.*程序|\brice cooker\b', '电饭锅运行'),
    ('microwave',): (r'微波(?:炉)?加热|\bmicrowave\b', '微波计时'),
    ('air_fryer',): (r'空气炸锅', '空气炸锅运行'),
    ('burner', 'steamer'): (r'蒸\s*(?:制|约)?\s*\d|\bsteam\b', '持续蒸制'),
    ('steamer',): (r'蒸\s*(?:制|约)?\s*\d|\bsteam\b', '持续蒸制'),
}
POTS = {('burner', 'stockpot'), ('burner', 'wok')}
RELEASE = re.compile(r'关火(?:虚蒸|焖)([2-5])分钟[。.]?$')


def source_step(step):
    """Remove only the generated overlay before comparing reviewed art hashes."""
    wait = step.get('waitAfter') or {}
    if 'sourceMinutes' not in wait:
        return step
    original = dict(step, minutes=wait['sourceMinutes'])
    del original['waitAfter']
    return original


def split_step(step, following=None):
    """A single explicit duration is required. Never use the importer's fallback."""
    if step.get('waitAfter') or step.get('handsFree') or step.get('dependsOn') is not None:
        return step
    text = step['detail'].strip()
    needs = list(step['needs'])
    if ('cook' not in needs or step['minutes'] < 5 or step['title'] == '清洗炒锅'
            or DANGER.search(step['title'] + ' ' + text)
            or re.search(r'如果|或者|可选|没有烤箱|也可以|/蒸锅|重复|小时以上|可省略|\b(?:if|alternatively|optional|or until golden then)\b', text, re.I)):
        return step
    devices = tuple(sorted(n for n in needs if n != 'cook'))
    release = RELEASE.search(text)
    times = list(TIME.finditer(text[:release.start()] if release else text))
    if len(times) != 1:
        return step
    match = times[0]
    duration = int(match[2] or match[1]) * (60 if match[3].lower() in ('小时', 'hour', 'hours') else 1)
    # Reject contradictory or composite estimates rather than guessing.
    if not 5 <= duration <= step['minutes'] <= duration + 5:
        return step
    prefix, suffix = text[:match.start()], text[match.end():]
    if re.search(r'翻|切|捞|刷|撕|倒扣|去皮|裹|淋|压泥|[再后]加|装盘|浸泡|煮沸|关火|取出|'
                 r'\b(?:then|remove|add|pour|reduce|increase|transfer|cut|spread|serve|return|uncover|cool)\b',
                 '' if release else suffix, re.I):
        return step
    # A trailing instruction after a timer needs its own reviewed boundary.
    if not release and re.search(r'[,，；;。]\s*[^，,。；;\s]|挤干|沥干|磨成|挂糊|后放|后捞|后拌|冲洗|涂上|倒出|擦干|再蒸|后蒸|舀出', suffix):
        return step
    if re.search(r'[A-Za-z]{4}', text):
        if not re.match(r'^(?:(?:cover|reduce heat to low)[ ,.]*(?:and )?)?(?:bake|roast|steam|simmer|let (?:rise|rest)|rest|chill|marinate|refrigerate|soak|microwave)\b', text, re.I):
            return step
        if len(text) > 124 or re.search(r'\b(?:and|then|once|after|before|until thick|while)\b|[,;:]', suffix, re.I):
            return step
    if devices and re.search(r'小火|慢炖|加热', prefix) and devices in POTS and int(match[1]) < 10:
        return step
    if int(match[1]) < 5 or (release and 'steamer' not in devices):
        return step
    level = 'handsFree'
    if not devices:
        if not REST.search(prefix[-32:]) or re.search(r'蒸|火|锅|沸|烤|加热|煮|炉|\b(?:heat|cook|boil|oven|bake|hot|pan)\b', text, re.I):
            return step
        title = '静置计时'
    elif devices in POTS:
        if duration < 10 or not SLOW.search(prefix) or re.search(r'熬|粥|牛奶|奶油|焗|焯|煮面|冒泡|滚油|糖浆', text):
            return step
        level, title = 'light', '小火慢煮，留意水量'
    elif devices in DEVICES:
        pattern, title = DEVICES[devices]
        if (not re.search(pattern, text, re.I)
                or re.search(r'浸泡|腌制|冷藏|发酵|静置|预热.{0,6}分钟$|\b(?:rest|chill|rise|soak|marinate|proof)\b', text, re.I)
                or re.search(r'(?:预热|preheat)', text, re.I) and not re.search(r'烘烤|烤(?:制)?\s*\d+\s*分钟|\b(?:bake|roast)\b', text, re.I)):
            return step
    else:
        return step
    wait = dict(title=title, minutes=duration, needs=list(devices),
                attendance=level, handsFree=True, sourceMinutes=step['minutes'])
    finish = 0
    if release:
        finish = int(release[1])
        wait['finish'] = dict(title='关火后焖蒸', minutes=finish,
                              detail=f'现在关火，保持合盖 {finish} 分钟，检查后再取出。')
    elif devices and not (following and 'cook' in following['needs'] and
                           following['title'] != '清洗炒锅' and
                           (set(devices).issubset(following['needs']) or
                            re.match(r'取出|出锅|装盘|盛出|出炉', following['detail']))):
        finish = 1
        wait['finish'] = dict(title='检查并结束加热', minutes=finish,
                              detail='检查状态，未达到要求时延长计时。确认关火或停止加热，安全取出后再交出厨具。')
    setup = max(1, step['minutes'] - duration - finish)
    if setup > 3:
        return step
    return dict(step, minutes=setup, waitAfter=wait)


def annotate(recipe):
    steps = recipe['steps']
    protected = set()
    for i, step in enumerate(steps):
        prep = step.get('waitAfter', {}).get('parallelPrep', 0)
        protected.update(range(i + 1, i + 1 + prep))
    if any('dependsOn' in s for s in steps):
        return
    for i, step in enumerate(steps):
        if i not in protected:
            steps[i] = split_step(step, steps[i + 1] if i + 1 < len(steps) else None)
