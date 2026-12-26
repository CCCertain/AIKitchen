import json
from pathlib import Path
import unittest

from data.recipe_timing import DANGER, split_step, source_step
from backend.desktop import published_catalog


class TimingTests(unittest.TestCase):
    def test_published_and_full_library(self):
        root = Path(__file__).resolve().parents[1] / 'mobile/assets'
        self.assertEqual(published_catalog() == (root/'desktop/recipe_library.json').read_bytes(), True)
        for path in (root/'desktop/recipe_library.json', root/'recipe_library.json'):
            for dish in json.loads(path.read_bytes())['recipes']:
                seen = set()
                for step in dish['steps']:
                    self.assertTrue(set(step.get('dependsOn', [])).issubset(seen))
                    wait = step.get('waitAfter', {})
                    for node in (step, wait, wait.get('finish', {})):
                        if 'id' in node:
                            self.assertNotIn(node['id'], seen)
                            seen.add(node['id'])
                    if not wait:
                        continue
                    self.assertGreaterEqual(wait['minutes'], 5)
                    self.assertNotIn('cook', wait.get('needs', []))
                    if 'sourceMinutes' in wait:
                        self.assertFalse(DANGER.search(step['title'] + ' ' + step['detail']))
                        total = step['minutes'] + wait['minutes'] + wait.get('finish', {}).get('minutes', 0)
                        self.assertIn(total - source_step(step)['minutes'], range(3))

    def test_danger_and_short_steps(self):
        for word in ['翻炒', '煎', '油炸', '爆炒', '大火收汁', '勾芡', '不断搅拌', 'deep-fry', 'stir-fry']:
            step = dict(title=word, detail='小火炖20分钟', needs=['cook','burner','wok'], minutes=20)
            self.assertNotIn('waitAfter', split_step(step))
        self.assertNotIn('waitAfter', split_step(dict(title='蒸制', detail='蒸4分钟',
                         needs=['cook','steamer'], minutes=4)))
