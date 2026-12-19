"""Prepare the shared primary and the opt-in iPhone collection from the private 1024px artwork folder."""
import argparse
import json
import os
import tempfile
from pathlib import Path
from shutil import copyfile

try:
    from PIL import Image
except ImportError:
    Image = None

APP = Path(__file__).resolve().parents[1] / "Apps/RiduStation"
PRIMARY = APP / "Assets.xcassets/build"
ASSETS = APP / "AlternateIcons.xcassets/build"
CONFIG = APP / "build/PreparedIcons.xcconfig"
INFO = {"author": "xcode", "version": 1}


def _write_text_atomic(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            newline="\n",
            dir=path.parent,
            prefix=f".{path.name}.",
            suffix=".tmp",
            delete=False,
        ) as handle:
            tmp_path = Path(handle.name)
            handle.write(content)
        os.replace(tmp_path, path)
    except BaseException:
        if tmp_path is not None:
            try:
                tmp_path.unlink()
            except OSError:
                pass
        raise


def save(folder, **fields):
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    _write_text_atomic(folder / "Contents.json", json.dumps(dict(info=INFO, **fields), indent=2, ensure_ascii=False))


def load_selection(folder, app_dir=None):
    folder = Path(folder)
    app_path = Path(app_dir) if app_dir is not None else APP
    index_path = folder / "index.json"
    try:
        raw_index = json.loads(index_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"Invalid artwork index at {index_path.name}: {error}") from error
    if not isinstance(raw_index, list):
        raise ValueError(f"Expected a list in {index_path.name}")
    artwork = {}
    for row in raw_index:
        if not isinstance(row, dict) or not isinstance(row.get("id"), str) or not isinstance(row.get("name"), str):
            raise ValueError(f"Invalid artwork entry in {index_path.name}")
        artwork[row["id"]] = row

    selection = (app_path / "Icons.txt").read_text(encoding="utf-8").splitlines()
    records = []
    for raw_line in selection:
        line = raw_line.strip()
        if not line:
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            raise ValueError(f"Malformed icon entry: {line!r}")
        number, name = parts
        entry = artwork.get(number)
        if not number.isdigit() or entry is None or entry.get("name") != name:
            raise ValueError(f"Unexpected artwork for {number}")
        records.append(dict(id="Station" + number, name=name))

    keys = [entry["id"] for entry in records]
    if len(keys) < 2 or len(set(keys)) != len(keys) or keys[0] != "Station01":
        raise ValueError("Expected Wake followed by distinct alternates")
    return records


def prepare(folder, *, app_dir=None, primary_dir=None, assets_dir=None, config_path=None):
    folder = Path(folder)
    app_path = Path(app_dir) if app_dir is not None else APP
    primary_path = Path(primary_dir) if primary_dir is not None else (
        PRIMARY if app_dir is None else app_path / "Assets.xcassets/build"
    )
    assets_path = Path(assets_dir) if assets_dir is not None else (
        ASSETS if app_dir is None else app_path / "AlternateIcons.xcassets/build"
    )
    config_file = Path(config_path) if config_path is not None else (
        CONFIG if app_dir is None else app_path / "build/PreparedIcons.xcconfig"
    )
    records = load_selection(folder, app_dir=app_path)
    if Image is None:
        raise RuntimeError("Pillow is required to prepare icon artwork (pip install Pillow)")
    keys = [entry["id"] for entry in records]
    for record in records:
        key = record["id"]
        images = []
        previews = []
        group = (primary_path if key == keys[0] else assets_path) / f"{key}.appiconset"
        sizes = {"Tile": 180, "Strip": 354, "Preview": 888}
        group.mkdir(exist_ok=True, parents=True)
        for suffix in sizes:
            (assets_path / f"{key}{suffix}.imageset").mkdir(exist_ok=True, parents=True)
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
                    dest = assets_path / f"{key}{suffix}.imageset" / f"{mode}.jpg"
                    img.resize((size, size), Image.Resampling.LANCZOS).save(dest, quality=91, subsampling=0)
            copyfile(path, group / path.name)
            images.append(dict(traits, platform="ios", size="1024x1024", filename=path.name))
            if key == keys[0] and mode == "light":
                images.append(dict(traits, platform="watchos", size="1024x1024", filename=path.name))
            previews.append(dict(traits, filename=f"{mode}.jpg"))
        save(group, images=images)
        for suffix in sizes:
            save(assets_path / f"{key}{suffix}.imageset", images=previews)
    for expression in ("asleep", "doubt", "huh", "off"):
        source = folder / f"state-{expression}.jpg"
        group = assets_path / f"IconState{expression.title()}.imageset"
        group.mkdir(exist_ok=True, parents=True)
        with Image.open(source) as img:
            if img.mode != "RGB" or img.width != img.height or img.format != "JPEG":
                raise ValueError(f"Expected a square RGB JPEG at {source.name}")
        copyfile(source, group / source.name)
        save(group, images=[dict(idiom="universal", filename=source.name)])
    catalog = assets_path / "StationIcons.dataset"
    save(catalog, data=[dict(idiom="universal", filename="icons.json")])
    _write_text_atomic(catalog / "icons.json", json.dumps(records, ensure_ascii=False))
    _write_text_atomic(
        config_file,
        f"ASSETCATALOG_COMPILER_APPICON_NAME = {keys[0]}\n"
        f"RIDU_ALTERNATES_YES = {' '.join(keys[1:])}\n",
    )
    print(f"Prepared {len(keys)} icon pairs with {len(keys) - 1} alternates.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("art", type=Path)
    prepare(parser.parse_args().art)
