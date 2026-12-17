"""Prepare the shared primary and the opt-in iPhone collection from the private 1024px artwork folder."""
import argparse
import json
from pathlib import Path
from shutil import copyfile

from PIL import Image

APP = Path(__file__).resolve().parents[1] / "Apps/RiduStation"
PRIMARY = APP / "Assets.xcassets/build"
ASSETS = APP / "AlternateIcons.xcassets/build"
CONFIG = APP / "build/PreparedIcons.xcconfig"
INFO = {"author": "xcode", "version": 1}


def save(folder, **fields):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps(dict(info=INFO, **fields), indent=2))


def prepare(folder):
    artwork = {row["id"]: row for row in json.loads((folder / "index.json").read_text())}
    selection = (APP / "Icons.txt").read_text().splitlines()
    records = []
    for line in selection:
        number, name = line.split(maxsplit=1)
        if not number.isdigit() or artwork[number]["name"] != name:
            raise ValueError(f"Unexpected artwork for {number}")
        records.append(dict(id="Station" + number, name=name))
    keys = [entry["id"] for entry in records]
    if len(set(keys)) != len(keys) or keys[0] != "Station01" or len(keys) < 2:
        raise ValueError("Expected Wake followed by distinct alternates")
    for record in records:
        key = record["id"]
        images = []
        previews = []
        group = (PRIMARY if key == keys[0] else ASSETS) / f"{key}.appiconset"
        sizes = {"Tile": 180, "Strip": 354, "Preview": 888}
        group.mkdir(exist_ok=True, parents=True)
        for suffix in sizes:
            (ASSETS / f"{key}{suffix}.imageset").mkdir(exist_ok=True, parents=True)
        for mode in ("light", "dark"):
            path = folder / f"{key[7:]}-{mode}.png"
            traits = {"idiom": "universal"}
            if mode == "dark":
                traits["appearances"] = [{"appearance": "luminosity", "value": "dark"}]
            with Image.open(path) as img:
                if img.mode != "RGB" or img.size != (1024, 1024) or img.format != "PNG":
                    raise ValueError(f"Expected an opaque 1024 px PNG at {path.name}")
                rgb = img.resize((1, 1), Image.Resampling.BOX).getpixel((0, 0))
                record[mode] = int.from_bytes(bytes((*rgb, 255)), "big")
                for suffix, size in sizes.items():
                    dest = ASSETS / f"{key}{suffix}.imageset" / f"{mode}.jpg"
                    img.resize((size, size), Image.Resampling.LANCZOS).save(dest, quality=91, subsampling=0)
            copyfile(path, group / path.name)
            images.append(dict(traits, platform="ios", size="1024x1024", filename=path.name))
            if key == keys[0] and mode == "light":
                images.append(dict(traits, platform="watchos", size="1024x1024", filename=path.name))
            previews.append(dict(traits, filename=f"{mode}.jpg"))
        save(group, images=images)
        for suffix in sizes:
            save(ASSETS / f"{key}{suffix}.imageset", images=previews)
    for expression in ("asleep", "doubt", "huh", "off"):
        source = folder / f"state-{expression}.jpg"
        group = ASSETS / f"IconState{expression.title()}.imageset"
        group.mkdir(exist_ok=True, parents=True)
        with Image.open(source) as img:
            if img.mode != "RGB" or img.width != img.height or img.format != "JPEG":
                raise ValueError(f"Expected a square RGB JPEG at {source.name}")
        copyfile(source, group / source.name)
        save(group, images=[dict(idiom="universal", filename=source.name)])
    catalog = ASSETS / "StationIcons.dataset"
    save(catalog, data=[dict(idiom="universal", filename="icons.json")])
    (catalog / "icons.json").write_text(json.dumps(records))
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    CONFIG.write_text(f"ASSETCATALOG_COMPILER_APPICON_NAME = {keys[0]}\n"
                      f"RIDU_ALTERNATES_YES = {' '.join(keys[1:])}\n")
    print(f"Prepared {len(keys)} icon pairs with {len(keys) - 1} alternates.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("art", type=Path)
    prepare(parser.parse_args().art)
