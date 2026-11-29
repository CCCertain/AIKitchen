"""Cache public wikitext revisions for the catalogue conversion."""
import argparse
import json
from pathlib import Path
import time
from urllib.parse import urlencode
from urllib.request import Request, urlopen

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--output', type=Path, required=True)
target = parser.parse_args().output
resume = target.with_suffix('.cursor.json')
cursor = json.loads(resume.read_text(encoding='utf-8')) if resume.exists() else {}
if cursor.get('finished'):
    raise SystemExit('Wikibooks source already downloaded.')
base = dict(action='query', format='json', formatversion=2, generator='categorymembers',
            gcmtitle='Category:Recipes', gcmlimit=50, gcmtype='page',
            prop='revisions', rvprop='ids|content', rvslots='main', maxlag=5)
batches = cursor.pop('count', 0)
while True:
    endpoint = 'https://en.wikibooks.org/w/api.php?' + urlencode({**base, **cursor})
    for attempt in range(4):
        try:
            request = Request(endpoint, headers={'User-Agent': 'ZhiweiKitchen/1.0 licensed cookbook import (https://github.com/CCCertain/AIKitchen)'})
            with urlopen(request, timeout=35) as result:
                response = json.load(result)
            if 'error' in response:
                raise ValueError(response['error'].get('code','api error'))
            break
        except (OSError, ValueError):
            if attempt == 3:
                raise
            time.sleep(6 * (attempt + 1))
    with target.open('a', encoding='utf-8', newline='\n') as out:
        for page in response['query']['pages']:
            revision = page.get('revisions', [{}])[0]
            text = revision.get('slots', {}).get('main', {}).get('content')
            if text and page['title'].startswith('Cookbook:'):
                out.write(json.dumps({'id': page['pageid'], 'rev': revision['revid'], 'title': page['title'], 'text': text}, ensure_ascii=False)+'\n')
    batches += 1
    cursor = response.get('continue', {})
    resume.write_text(json.dumps({**cursor, 'count': batches, 'finished': not cursor}), encoding='utf-8')
    if batches % 10 == 0 or not cursor:
        print(f'Wikibooks: read {batches} search pages.', flush=True)
    if not cursor:
        break
    time.sleep(.35)
