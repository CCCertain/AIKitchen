"""Copy the published desktop catalog and brand assets into the Android app."""

from pathlib import Path
import json
import shutil
import sys

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.recipe_art import merged_asset


def main():
    mobile = ROOT / "mobile"
    source = ROOT / "frontend"
    assets = mobile / "assets"
    manifest = ROOT / "web" / "recipe_art" / "manifest.json"
    art = json.loads(manifest.read_text(encoding="utf-8"))
    names = ("recipe_library.json", "recipe_localizations.json", "recipe_covers.json")
    published = {name: merged_asset(assets / name, manifest) for name in names}
    recipes = json.loads(published[names[0]])["recipes"]
    covers = json.loads(published[names[2]])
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
