"""Build the Android catalog from desktop assets and reviewed timing changes."""

from pathlib import Path
import argparse
import hashlib
import json
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.recipe_art import merged_asset, step_signature
from data.recipe_timing import annotate


def apply_schedule_changes(payload, changes):
    """Apply one-based edits only to the exact recipe revision reviewed."""
    document = json.loads(payload)
    recipes = {recipe["id"]: recipe for recipe in document["recipes"]}
    for recipe_id, change in changes.items():
        recipe = recipes.get(recipe_id)
        if (not recipe or recipe["name"] != change["name"]
                or step_signature(recipe["steps"]) != change["signature"]):
            raise ValueError(f"Review Android schedule for changed recipe: {recipe_id}")
        steps = recipe["steps"]
        for number, fields in change["steps"].items():
            if (not 1 <= int(number) <= len(steps)
                    or not fields.keys() <= {"title", "detail", "needs", "minutes",
                                             "handsFree", "waitAfter", "attendance", "id", "dependsOn"}):
                raise ValueError(f"Invalid schedule change: {recipe_id} step {number}")
            steps[int(number) - 1].update(fields)
        # v8 split the first direction for the seaweed soup. Preserve its
        # published guide indices while keeping the same source frame numbers.
        if extra := change.get("insertAfter"):
            index = extra["step"]
            if not 1 <= index <= len(steps) or "image" in extra["timer"]:
                raise ValueError(f"Invalid added timer: {recipe_id}")
            steps.insert(index, extra["timer"])
    return json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()


def apply_cuisine_tags(payload):
    """Use stable IDs, and fail if the published list changes under review."""
    groups = json.loads((ROOT / "mobile" / "recipe_cuisines.json").read_text(encoding="utf-8"))
    reviewed = {}
    for cuisine, dishes in groups.items():
        for recipe_id, name in dishes.items():
            if recipe_id in reviewed:
                raise ValueError(f"Duplicate cuisine assignment: {recipe_id}")
            reviewed[recipe_id] = (name, cuisine)

    document = json.loads(payload)
    for recipe in document["recipes"]:
        recipe_id = recipe["id"]
        name, cuisine = reviewed.pop(recipe_id, (None, None))
        if name != recipe["name"]:
            raise ValueError(f"Review cuisine for new or renamed recipe: {recipe_id}")
        tags = recipe["tags"]
        # Keep taste, collection and occasion tags in their original order.
        if [tag for tag in tags if tag in groups] != [cuisine]:
            recipe["tags"] = [tag for tag in tags if tag not in groups] + [cuisine]
    if reviewed:
        raise ValueError(f"Unpublished recipe IDs in cuisine review: {sorted(reviewed)}")
    return json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()


def android_catalog():
    assets = ROOT / "mobile" / "assets"
    manifest = ROOT / "web" / "recipe_art" / "manifest.json"
    library = "recipe_library.json"
    names = (library, "recipe_localizations.json", "recipe_covers.json")
    published = {name: merged_asset(assets / name, manifest) for name in names}
    path = ROOT / "mobile" / "recipe_schedule_overrides.json"
    changes = json.loads(path.read_text(encoding="utf-8"))
    original = published[library]
    document = json.loads(apply_schedule_changes(original, changes))
    document['timingSource'] = hashlib.sha256(original).hexdigest()
    for recipe in document['recipes']:
        annotate(recipe)
    published[library] = json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()
    published[library] = apply_cuisine_tags(published[library])
    return published


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="Check the three Android catalogs without writing any assets")
    args = parser.parse_args()
    mobile = ROOT / "mobile"
    source = ROOT / "frontend"
    assets = mobile / "assets"
    manifest = ROOT / "web" / "recipe_art" / "manifest.json"
    art = json.loads(manifest.read_text(encoding="utf-8"))
    published = android_catalog()
    recipes = json.loads(published["recipe_library.json"])["recipes"]
    covers = json.loads(published["recipe_covers.json"])
    if len(recipes) != len(covers) or set(covers) != {r["id"] for r in recipes}:
        raise ValueError("Recipe and cover catalogs list different dishes")
    images = set()
    for recipe in recipes:
        recipe_id = recipe["id"]
        frames = {step["image"] for step in recipe["steps"] if step.get("image")}
        if covers[recipe_id].get("generated"):
            if not frames.issubset(art[recipe_id]["frames"]):
                raise ValueError(f"Step images disagree with the manifest: {recipe_id}")
            frames.add(0)
        images.update(f"{recipe_id}-{frame}.jpg" for frame in frames)
    for name in sorted(images):
        if not (manifest.parent / name).is_file():
            raise FileNotFoundError(manifest.parent / name)

    target = assets / "desktop"
    if args.check:
        for name, payload in published.items():
            if (target / name).read_bytes() != payload:
                raise SystemExit(f"Android catalog out of sync: {name}")
        print(f"Android catalogs match: {len(recipes)} recipes, {len(images)} source images")
        return

    from PIL import Image

    target.mkdir(exist_ok=True)
    for name, payload in published.items():
        (target / name).write_bytes(payload)
    for name in ("wechef-logo.png", "sunlit-cover.jpg"):
        shutil.copyfile(source / name, target / name)
    for name in sorted(images):
        shutil.copyfile(manifest.parent / name, target / name)
    for stale in target.glob("*-*.jpg"):
        if stale.name not in images and stale.name != "sunlit-cover.jpg":
            stale.unlink()

    with Image.open(source / "wechef-logo.png") as logo:
        for density, size in zip(
            ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (48, 72, 96, 144, 192)
        ):
            launcher = mobile / "android/app/src/main/res" / f"mipmap-{density}/ic_launcher.png"
            logo.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS).save(launcher)

    print(f"Android assets: {len(recipes)} recipes, {len(images)} images")


if __name__ == "__main__":
    main()
