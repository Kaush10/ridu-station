#!/usr/bin/env python3
"""Unit tests for scripts/prepare-icons.py."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

try:
    from PIL import Image
except ImportError:
    Image = None


def load_module():
    script = Path(__file__).with_name("prepare-icons.py")
    spec = importlib.util.spec_from_file_location("prepare_icons", script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


PREPARE = load_module()


def write_artwork_fixture(art_dir, entries, *, include_images=True):
    art_dir.mkdir(parents=True, exist_ok=True)
    index_rows = [{"id": number, "name": name} for number, name in entries]
    (art_dir / "index.json").write_text(json.dumps(index_rows, ensure_ascii=False), encoding="utf-8", newline="\n")
    if include_images and Image is not None:
        for idx, (number, _) in enumerate(entries):
            light_rgb = (10 + idx * 20, 40, 80)
            dark_rgb = (20 + idx * 20, 60, 120)
            Image.new("RGB", (1024, 1024), light_rgb).save(art_dir / f"{number}-light.png", format="PNG")
            Image.new("RGB", (1024, 1024), dark_rgb).save(art_dir / f"{number}-dark.png", format="PNG")
        for expression in ("asleep", "doubt", "huh", "off"):
            Image.new("RGB", (256, 256), (90, 90, 90)).save(art_dir / f"state-{expression}.jpg", format="JPEG")


class PrepareIconsTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.art_dir = self.root / "artwork"
        self.app_dir = self.root / "App"
        self.app_dir.mkdir(parents=True, exist_ok=True)
        self.primary_dir = self.app_dir / "Assets.xcassets/build"
        self.assets_dir = self.app_dir / "AlternateIcons.xcassets/build"
        self.config_path = self.app_dir / "build/PreparedIcons.xcconfig"

    def test_save_writes_utf8_lf_json(self):
        folder = self.root / "sample.imageset"
        PREPARE.save(folder, label="Ridu Café — 01")
        raw = (folder / "Contents.json").read_bytes()
        self.assertNotIn(b"\r\n", raw)
        parsed = json.loads(raw.decode("utf-8"))
        self.assertEqual(parsed["info"], PREPARE.INFO)
        self.assertEqual(parsed["label"], "Ridu Café — 01")

    def test_load_selection_ignores_blank_and_whitespace_lines_and_handles_utf8(self):
        entries = [("01", "Wake"), ("04", "Alley Café — Night")]
        write_artwork_fixture(self.art_dir, entries, include_images=False)
        (self.app_dir / "Icons.txt").write_text(
            "\n  \n01 Wake\r\n\t\n04 Alley Café — Night  \n\n",
            encoding="utf-8",
            newline="\n",
        )
        records = PREPARE.load_selection(self.art_dir, app_dir=self.app_dir)
        self.assertEqual(
            records,
            [
                {"id": "Station01", "name": "Wake"},
                {"id": "Station04", "name": "Alley Café — Night"},
            ],
        )

    def test_load_selection_raises_value_error_on_missing_id_instead_of_key_error(self):
        write_artwork_fixture(self.art_dir, [("01", "Wake")], include_images=False)
        (self.app_dir / "Icons.txt").write_text("01 Wake\n99 Ghost\n", encoding="utf-8")
        with self.assertRaises(ValueError) as ctx:
            PREPARE.load_selection(self.art_dir, app_dir=self.app_dir)
        self.assertIn("99", str(ctx.exception))

    def test_load_selection_raises_value_error_on_empty_file_instead_of_index_error(self):
        write_artwork_fixture(self.art_dir, [("01", "Wake"), ("04", "Alley Cat")], include_images=False)
        (self.app_dir / "Icons.txt").write_text("   \n\t\n", encoding="utf-8")
        with self.assertRaises(ValueError) as ctx:
            PREPARE.load_selection(self.art_dir, app_dir=self.app_dir)
        self.assertIn("Wake", str(ctx.exception))

    def test_load_selection_rejects_malformed_lines_duplicates_and_bad_primary(self):
        write_artwork_fixture(self.art_dir, [("01", "Wake"), ("04", "Alley Cat")], include_images=False)
        cases = [
            ("01\n04 Alley Cat\n", "Malformed"),
            ("01 Wake\n", "Wake"),
            ("01 Wake\n01 Wake\n", "Wake"),
            ("04 Alley Cat\n01 Wake\n", "Wake"),
            ("01 Wrong Name\n04 Alley Cat\n", "01"),
        ]
        for content, expected_fragment in cases:
            with self.subTest(content=content):
                (self.app_dir / "Icons.txt").write_text(content, encoding="utf-8")
                with self.assertRaises(ValueError) as ctx:
                    PREPARE.load_selection(self.art_dir, app_dir=self.app_dir)
                self.assertIn(expected_fragment, str(ctx.exception))

    def test_load_selection_rejects_corrupt_index_json(self):
        self.art_dir.mkdir(parents=True, exist_ok=True)
        (self.art_dir / "index.json").write_text("{broken", encoding="utf-8")
        (self.app_dir / "Icons.txt").write_text("01 Wake\n04 Alley Cat\n", encoding="utf-8")
        with self.assertRaises(ValueError):
            PREPARE.load_selection(self.art_dir, app_dir=self.app_dir)

    def test_prepare_reports_missing_pillow_cleanly(self):
        write_artwork_fixture(self.art_dir, [("01", "Wake"), ("04", "Alley Cat")], include_images=False)
        (self.app_dir / "Icons.txt").write_text("01 Wake\n04 Alley Cat\n", encoding="utf-8")
        with patch.object(PREPARE, "Image", None):
            with self.assertRaises(RuntimeError) as ctx:
                PREPARE.prepare(
                    self.art_dir,
                    app_dir=self.app_dir,
                    primary_dir=self.primary_dir,
                    assets_dir=self.assets_dir,
                    config_path=self.config_path,
                )
        self.assertIn("Pillow", str(ctx.exception))

    @unittest.skipIf(Image is None, "requires Pillow")
    def test_prepare_generates_expected_assets_and_xcconfig_in_temp_dir(self):
        entries = [("01", "Wake"), ("04", "Alley Café")]
        write_artwork_fixture(self.art_dir, entries, include_images=True)
        (self.app_dir / "Icons.txt").write_text("\n01 Wake\n\n04 Alley Café\n", encoding="utf-8")

        PREPARE.prepare(
            self.art_dir,
            app_dir=self.app_dir,
            primary_dir=self.primary_dir,
            assets_dir=self.assets_dir,
            config_path=self.config_path,
        )

        # Primary appiconset includes iOS light/dark and watchOS light.
        primary_contents = json.loads((self.primary_dir / "Station01.appiconset/Contents.json").read_text(encoding="utf-8"))
        self.assertEqual(len(primary_contents["images"]), 3)
        self.assertEqual([img["platform"] for img in primary_contents["images"]], ["ios", "watchos", "ios"])

        # Alternate appiconset includes iOS light/dark only.
        alt_contents = json.loads((self.assets_dir / "Station04.appiconset/Contents.json").read_text(encoding="utf-8"))
        self.assertEqual(len(alt_contents["images"]), 2)
        self.assertEqual([img["platform"] for img in alt_contents["images"]], ["ios", "ios"])

        # Preview sizes are generated at exact pixel dimensions.
        for suffix, size in (("Tile", 180), ("Strip", 354), ("Preview", 888)):
            with Image.open(self.assets_dir / f"Station04{suffix}.imageset/dark.jpg") as img:
                self.assertEqual(img.size, (size, size))

        # Expression states are copied.
        for expression in ("Asleep", "Doubt", "Huh", "Off"):
            self.assertTrue((self.assets_dir / f"IconState{expression}.imageset/Contents.json").is_file())

        # icons.json and PreparedIcons.xcconfig are UTF-8 LF with exact keys.
        icons_bytes = (self.assets_dir / "StationIcons.dataset/icons.json").read_bytes()
        self.assertNotIn(b"\r\n", icons_bytes)
        icons_data = json.loads(icons_bytes.decode("utf-8"))
        self.assertEqual([row["id"] for row in icons_data], ["Station01", "Station04"])
        self.assertEqual(icons_data[1]["name"], "Alley Café")
        self.assertEqual(icons_data[0]["light"], int.from_bytes(bytes((10, 40, 80, 255)), "big"))

        config_bytes = self.config_path.read_bytes()
        self.assertNotIn(b"\r\n", config_bytes)
        self.assertEqual(
            config_bytes.decode("utf-8"),
            "ASSETCATALOG_COMPILER_APPICON_NAME = Station01\n"
            "RIDU_ALTERNATES_YES = Station04\n",
        )

    @unittest.skipIf(Image is None, "requires Pillow")
    def test_prepare_rejects_invalid_png_dimensions_and_non_square_state_jpeg(self):
        entries = [("01", "Wake"), ("04", "Alley Cat")]
        write_artwork_fixture(self.art_dir, entries, include_images=True)
        (self.app_dir / "Icons.txt").write_text("01 Wake\n04 Alley Cat\n", encoding="utf-8")
        Image.new("RGB", (512, 512), (10, 20, 30)).save(self.art_dir / "01-light.png", format="PNG")
        with self.assertRaises(ValueError):
            PREPARE.prepare(
                self.art_dir,
                app_dir=self.app_dir,
                primary_dir=self.primary_dir,
                assets_dir=self.assets_dir,
                config_path=self.config_path,
            )

        # Fix PNG, break state JPEG to non-square.
        Image.new("RGB", (1024, 1024), (10, 20, 30)).save(self.art_dir / "01-light.png", format="PNG")
        Image.new("RGB", (256, 128), (10, 20, 30)).save(self.art_dir / "state-off.jpg", format="JPEG")
        with self.assertRaises(ValueError):
            PREPARE.prepare(
                self.art_dir,
                app_dir=self.app_dir,
                primary_dir=self.primary_dir,
                assets_dir=self.assets_dir,
                config_path=self.config_path,
            )


if __name__ == "__main__":
    unittest.main()
