"""Apply reviewed desktop recipe illustrations without changing mobile assets."""
from functools import lru_cache
import hashlib
import json
import re

from backend.recipe_tags import apply_tags
from data.recipe_timing import source_step


def step_signature(steps):
    data = json.dumps(steps, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(data.encode()).hexdigest()


def apply_recipe_art(library, entries):
    recipes = []
    for recipe in library["recipes"]:
        entry = entries.get(recipe["id"])
        if not entry or entry["signature"] != step_signature(recipe["steps"]):
            recipes.append(recipe)
            continue
        frames = set(entry["frames"])
        directions = entry.get("steps", recipe["steps"])
        # Merged instructions keep the original artwork numbers, including gaps.
        mapping = entry.get("stepFrames", range(1, len(directions) + 1))
        steps = [
            {**step, "image": frame} if frame in frames and step["title"] != "清洗炒锅" else step
            for frame, step in zip(mapping, directions, strict=True)
        ]
        recipes.append({**recipe, "steps": steps})
    return {**library, "recipes": recipes}


def art_path(root, relative):
    cover = re.fullmatch(r"recipe_covers/([a-z0-9_]{1,40})\.jpg", relative)
    if not cover:
        cover = re.fullmatch(r"recipe-(egg|fish|noodle|cucumber)\.jpg", relative)
    step = re.fullmatch(r"recipe_steps/([a-z0-9_]{1,40}-(?:0|[1-9]\d{0,2}))\.jpg", relative)
    if not cover and not step:
        return None
    file = root / (f"{cover[1]}-0.jpg" if cover else f"{step[1]}.jpg")
    return file if file.is_file() else None


def additional_recipes(manifest):
    path = manifest.with_name("additional_recipes.json")
    if not path.is_file():
        return []
    return _load_additional(path, path.stat().st_mtime_ns)


@lru_cache(maxsize=3)
def _load_additional(path, modified):
    return json.loads(path.read_text(encoding="utf-8"))["recipes"]


def updated_ids(entries, additions=()):
    return {recipe_id for recipe_id, entry in entries.items() if 0 in entry["frames"]} | {
        recipe["id"] for recipe in additions
    }


@lru_cache(maxsize=9)
def _merged_bytes(base, base_modified, manifest, manifest_modified, additions_modified, tag_versions):
    document = json.loads(base.read_text(encoding="utf-8"))
    entries = json.loads(manifest.read_text(encoding="utf-8"))
    additions = additional_recipes(manifest)
    illustrated = updated_ids(entries)
    published = updated_ids(entries, additions)
    if base.name == "recipe_library.json":
        known = {recipe["id"] for recipe in document["recipes"]}
        document["recipes"] = [recipe for recipe in document["recipes"] if recipe["id"] in illustrated]
        document["recipes"].extend(recipe for recipe in additions if recipe["id"] not in known)
        # Art and reviewed edits are signed over unsplit source directions.
        for recipe in document["recipes"]:
            recipe["steps"] = [source_step(s) for s in recipe["steps"]]
        document = apply_recipe_art(document, entries)
        if tag_versions:
            apply_tags(document, base.parents[1])
    elif base.name == "recipe_covers.json":
        document = {
            recipe_id: {"generated": True, "team_updated": True} for recipe_id in sorted(illustrated)
        }
        for recipe in additions:
            document.setdefault(recipe["id"], {"team_updated": True, "text_only": True})
    else:
        document = {recipe_id: value for recipe_id, value in document.items() if recipe_id in published}
    return json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()


def merged_asset(base, manifest, *, enrich=True):
    if base.name not in {"recipe_library.json", "recipe_covers.json", "recipe_localizations.json"} or not manifest.is_file():
        return None
    additions = manifest.with_name("additional_recipes.json")
    versions = ()
    if enrich and base.name == "recipe_library.json":
        files = [base.parents[1] / name for name in ("recipe_tags.json", "recipe_cuisines.json")]
        if any(f.is_file() for f in files):
            versions = tuple(f.stat().st_mtime_ns for f in files)
    return _merged_bytes(base, base.stat().st_mtime_ns, manifest, manifest.stat().st_mtime_ns,
                         additions.stat().st_mtime_ns if additions.is_file() else None, versions)


def check_updated_menu(payload, manifest):
    from backend.demo_server import ServiceError

    entries = json.loads(manifest.read_text(encoding="utf-8")) if manifest.is_file() else {}
    updated = updated_ids(entries, additional_recipes(manifest))
    meal = payload.get("meal")
    if not isinstance(meal, dict):
        raise ServiceError(400, "请核对本餐设置。")
    for ids in (payload.get("eligible_ids"), payload.get("fallback_ids"),
                payload.get("ranked_ids", []), meal.get("locked_ids", [])):
        if not isinstance(ids, list) or not all(isinstance(item, str) for item in ids):
            raise ServiceError(400, "请核对本餐菜品。")
        if not updated.issuperset(ids):
            raise ServiceError(422, "网页版排程只使用已更新的菜谱。")


def refresh_index(index, library, manifest, catalog=None):
    if not manifest.is_file():
        return
    entries = json.loads(manifest.read_text(encoding="utf-8"))
    source = json.loads(library.read_text(encoding="utf-8"))
    steps_by_id = {}
    for recipe in source["recipes"]:
        entry = entries.get(recipe["id"], {})
        if "steps" in entry and entry["signature"] == step_signature([source_step(s) for s in recipe["steps"]]):
            steps_by_id[recipe["id"]] = entry["steps"]
    if catalog:
        steps_by_id.update({r['id']: r['steps'] for r in json.loads(catalog)['recipes']})
    published = updated_ids(entries, additional_recipes(manifest))
    rows = [row for row in json.loads(index.read_text(encoding="utf-8")) if row["id"] in published]
    for row in rows:
        steps = steps_by_id.get(row["id"])
        if steps:
            row["methods"] = list(dict.fromkeys(
                step["title"] for step in steps if step["title"] != "清洗炒锅"
            ))[:4]
            row["resources"] = sorted({need for step in steps for need in step["needs"]})
            row["minutes"] = sum(
                step['minutes'] + step.get('waitAfter', {}).get('minutes', 0)
                + step.get('waitAfter', {}).get('finish', {}).get('minutes', 0)
                for step in steps
            )
    index.write_text(json.dumps(rows, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
