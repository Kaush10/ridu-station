#!/usr/bin/env python3
"""Offline unit tests for scripts/build_ota_artifacts.py."""

import copy
import hashlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError, URLError

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import build_ota_artifacts as ota  # noqa: E402

SCRIPT = ROOT / "scripts/build_ota_artifacts.py"
BUNDLED_CATALOG = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"
BUNDLED_EVENTS = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/events-zzz-en-US.json"
BUNDLED_BANNERS = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/banners-fandom.json"
BUNDLED_CODEX_ART = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/codex-art-sources.json"
BUNDLED_ENKA = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Enka"
AT = "2026-12-17T18:00:00Z"
AT_LATER = "2026-12-18T00:00:00Z"


class BuildOTAArtifactsTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.fixtures = self.root / "fixtures"
        (self.fixtures / "enka").mkdir(parents=True)
        self.output_dir = self.root / "out"
        self.previous_dir = self.root / "previous"
        self.previous_dir.mkdir()

        shutil.copy(BUNDLED_EVENTS, self.fixtures / "events-zzz-en-US.json")
        shutil.copy(BUNDLED_BANNERS, self.fixtures / "banners-fandom.json")
        for path in BUNDLED_ENKA.glob("*.json"):
            shutil.copy(path, self.fixtures / "enka" / path.name)

        self.catalog = json.loads(BUNDLED_CATALOG.read_text(encoding="utf-8"))
        self.bundled_events = json.loads(BUNDLED_EVENTS.read_text(encoding="utf-8"))
        self.bundled_banners = json.loads(BUNDLED_BANNERS.read_text(encoding="utf-8"))
        self.bundled_codex_art = json.loads(BUNDLED_CODEX_ART.read_text(encoding="utf-8"))
        self.bundled_enka = ota.load_bundled_enka_tables(BUNDLED_ENKA)

    def run_cli(self, *extra_args, check=True):
        cmd = [
            sys.executable, str(SCRIPT),
            "--catalog", str(BUNDLED_CATALOG),
            "--output-dir", str(self.output_dir),
            "--offline-fixtures", str(self.fixtures),
            "--at", AT,
            *map(str, extra_args),
        ]
        result = subprocess.run(cmd, capture_output=True, text=True)
        if check:
            self.assertEqual(result.returncode, 0, result.stderr)
        return result

    def snapshot_output_to_previous(self):
        for path in self.output_dir.glob("*.json"):
            shutil.copy(path, self.previous_dir / path.name)

    def test_offline_dry_run_produces_all_five_deterministic_artifacts(self):
        summary = self.root / "summary.md"
        self.run_cli("--summary-report", summary)
        expected = ("events-v1.json", "banners-v1.json", "enka-v1.json", "art-manifest-v1.json", "status-v1.json")
        for name in expected:
            path = self.output_dir / name
            self.assertTrue(path.is_file(), f"missing {name}")
            raw = path.read_text(encoding="utf-8")
            parsed = json.loads(raw)
            self.assertEqual(raw, json.dumps(parsed, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
            self.assertEqual(parsed["schemaVersion"], 1)
            self.assertEqual(parsed["generatedAt"], AT)

        status = json.loads((self.output_dir / "status-v1.json").read_text(encoding="utf-8"))
        self.assertEqual(status["minSupportedVersion"], "1.0.0")
        self.assertEqual(status["latestCatalogVersion"], "3.4")
        for key, filename in (("events", "events-v1.json"), ("banners", "banners-v1.json"),
                              ("enka", "enka-v1.json"), ("artManifest", "art-manifest-v1.json")):
            digest = hashlib.sha256((self.output_dir / filename).read_bytes()).hexdigest()
            self.assertEqual(status["artifacts"][key]["sha256"], digest)
        self.assertIn("Companion OTA artifacts", summary.read_text(encoding="utf-8"))

        # Repeat run at a later time with unchanged data must be byte-for-byte identical.
        self.snapshot_output_to_previous()
        first_bytes = {name: (self.output_dir / name).read_bytes() for name in expected}
        self.run_cli("--previous-dir", self.previous_dir, "--at", AT_LATER)
        for name in expected:
            self.assertEqual((self.output_dir / name).read_bytes(), first_bytes[name], f"{name} drifted on noop")

    def test_fetcher_retries_transient_errors_and_fails_fast_on_403_and_html(self):
        sleeps = []
        attempts = {"n": 0}

        def flaky(request, timeout):
            attempts["n"] += 1
            if attempts["n"] == 1:
                raise HTTPError(request.full_url, 503, "Service Unavailable", None, io.BytesIO())
            if attempts["n"] == 2:
                raise HTTPError(request.full_url, 429, "Rate Limited", {"Retry-After": "2.5"}, io.BytesIO())
            resp = MagicMock()
            resp.__enter__.return_value = resp
            resp.read.return_value = b'{"ok": true}'
            return resp

        with patch("urllib.request.urlopen", side_effect=flaky):
            fetcher = ota.Fetcher(None, max_attempts=3, base_backoff=1.0, sleep=sleeps.append)
            self.assertEqual(fetcher.fetch_json("https://example.test/api.json", ("x.json",)), {"ok": True})
        self.assertEqual(attempts["n"], 3)
        self.assertEqual(sleeps, [1.0, 2.5])

        sleeps.clear()
        calls_403 = {"n": 0}

        def forbidden(request, timeout):
            calls_403["n"] += 1
            raise HTTPError(request.full_url, 403, "Forbidden", None, io.BytesIO())

        with patch("urllib.request.urlopen", side_effect=forbidden):
            fetcher = ota.Fetcher(None, max_attempts=3, base_backoff=1.0, sleep=sleeps.append)
            with self.assertRaises(HTTPError) as ctx:
                fetcher.fetch_json("https://example.test/api.json", ("x.json",))
            ctx.exception.close()
        self.assertEqual(calls_403["n"], 1)
        self.assertEqual(sleeps, [])

        def html_page(request, timeout):
            resp = MagicMock()
            resp.__enter__.return_value = resp
            resp.read.return_value = b"<!DOCTYPE html><html><title>Just a moment...</title></html>"
            return resp

        with patch("urllib.request.urlopen", side_effect=html_page):
            fetcher = ota.Fetcher(None, max_attempts=3, base_backoff=1.0, sleep=sleeps.append)
            with self.assertRaisesRegex(ValueError, "HTML response"):
                fetcher.fetch_json("https://example.test/api.json", ("x.json",))

    def test_events_fallback_on_cloudflare_403_html_timeout_and_corrupt_payload(self):
        self.run_cli()
        self.snapshot_output_to_previous()
        previous = json.loads((self.previous_dir / "events-v1.json").read_text(encoding="utf-8"))
        now = ota.iso_date(AT_LATER)

        for label, effect in [
            ("cloudflare-403", HTTPError(ota.EVENTS_URL, 403, "Forbidden", None, io.BytesIO())),
            ("timeout", TimeoutError("read timed out")),
            ("url-error", URLError("dns failure")),
        ]:
            with self.subTest(case=label):
                warnings = []
                with patch("urllib.request.urlopen", side_effect=effect):
                    fetcher = ota.Fetcher(None, max_attempts=2, base_backoff=0.0, sleep=lambda _: None)
                    doc, health = ota.build_events(fetcher, self.bundled_events, previous, now, warnings=warnings)
                self.assertEqual(doc, previous)
                self.assertEqual(health["status"], "degraded")
                self.assertTrue(health["fallbackUsed"])
                self.assertTrue(warnings)

        for label, bad_text in [
            ("html", "<html><body>Cloudflare</body></html>"),
            ("truncated-json", '{"version": "3.4", "activities": ['),
            ("empty-activities", json.dumps({**self.bundled_events, "activities": []})),
            ("mostly-malformed", json.dumps({
                **self.bundled_events,
                "activities": [
                    {"name": "", "startTime": "bad", "endTime": "bad"},
                    {"name": "Broken", "startTime": "2027-01-10T00:00:00", "endTime": "2027-01-01T00:00:00"},
                    self.bundled_events["activities"][0],
                ],
            })),
        ]:
            with self.subTest(case=label):
                (self.fixtures / "events-zzz-en-US.json").write_text(bad_text, encoding="utf-8")
                warnings = []
                doc, health = ota.build_events(ota.Fetcher(self.fixtures), self.bundled_events, previous, now, warnings=warnings)
                self.assertEqual(doc, previous)
                self.assertEqual(health["status"], "degraded")
                self.assertTrue(health["fallbackUsed"])

    def test_events_shrink_and_version_regression_guard(self):
        self.run_cli()
        self.snapshot_output_to_previous()
        previous = json.loads((self.previous_dir / "events-v1.json").read_text(encoding="utf-8"))
        now = ota.iso_date(AT_LATER)

        # Older version is rejected and preserves previous snapshot.
        older = {**self.bundled_events, "version": "3.3"}
        (self.fixtures / "events-zzz-en-US.json").write_text(json.dumps(older), encoding="utf-8")
        doc, health = ota.build_events(ota.Fetcher(self.fixtures), self.bundled_events, previous, now)
        self.assertEqual(doc, previous)
        self.assertEqual(health["status"], "degraded")
        self.assertIn("regressed", health["detail"])

        # Same version dropping >50% activities is rejected.
        truncated = {**self.bundled_events, "activities": self.bundled_events["activities"][:2]}
        (self.fixtures / "events-zzz-en-US.json").write_text(json.dumps(truncated), encoding="utf-8")
        doc, health = ota.build_events(ota.Fetcher(self.fixtures), self.bundled_events, previous, now)
        self.assertEqual(doc, previous)
        self.assertEqual(health["status"], "degraded")
        self.assertIn("shrank", health["detail"])

        # Advancing to a newer version (3.5) with fewer events is accepted.
        next_ver = {**self.bundled_events, "version": "3.5", "versionName": "Next Patch",
                    "activities": self.bundled_events["activities"][:2]}
        (self.fixtures / "events-zzz-en-US.json").write_text(json.dumps(next_ver), encoding="utf-8")
        doc, health = ota.build_events(ota.Fetcher(self.fixtures), self.bundled_events, previous, now)
        self.assertEqual(doc["version"], "3.5")
        self.assertEqual(doc["generatedAt"], AT_LATER)
        self.assertEqual(health["status"], "ok")

    def test_events_rejected_payload_does_not_leak_live_warnings(self):
        self.run_cli()
        self.snapshot_output_to_previous()
        previous = json.loads((self.previous_dir / "events-v1.json").read_text(encoding="utf-8"))
        now = ota.iso_date(AT_LATER)

        regressed_with_bad_cover = {
            **self.bundled_events,
            "version": "3.3",
            "cover": "http://insecure.example.test/cover.png",
        }
        (self.fixtures / "events-zzz-en-US.json").write_text(json.dumps(regressed_with_bad_cover), encoding="utf-8")
        warnings = []
        doc, health = ota.build_events(ota.Fetcher(self.fixtures), self.bundled_events, previous, now, warnings=warnings)
        self.assertEqual(doc, previous)
        self.assertEqual(health["status"], "degraded")
        self.assertEqual(len(warnings), 1)
        self.assertIn("regressed", warnings[0])

    def test_banners_malformed_nested_json_degrades_gracefully(self):
        self.run_cli()
        self.snapshot_output_to_previous()
        previous = json.loads((self.previous_dir / "banners-v1.json").read_text(encoding="utf-8"))
        now = ota.iso_date(AT_LATER)

        for label, payload in [
            ("list-query", {"query": ["bad"]}),
            ("string-revision", {"query": {"pages": [{"title": "X", "revisions": ["bad"]}]}}),
            ("list-slots", {"query": {"pages": [{"title": "X", "revisions": [{"slots": []}]}]}}),
            ("list-main", {"query": {"pages": [{"title": "X", "revisions": [{"slots": {"main": []}}]}]}}),
        ]:
            with self.subTest(case=label):
                (self.fixtures / "banners-fandom.json").write_text(json.dumps(payload), encoding="utf-8")
                doc, health = ota.build_banners(ota.Fetcher(self.fixtures), self.bundled_banners, previous, now)
                self.assertEqual(doc, previous)
                self.assertEqual(health["status"], "degraded")
                self.assertTrue(health["fallbackUsed"])

    def test_art_overrides_rejects_invalid_fallbacks_and_atomic_write_cleans_up(self):
        now = ota.iso_date(AT)
        enka_doc = {
            "schemaVersion": 1,
            "generatedAt": AT,
            "sources": {"enkaApiDocs": ota.ENKA_API_DOCS_BASE, "enkaPyAssets": ota.ENKA_PY_ASSETS_BASE},
            "tables": self.bundled_enka,
        }
        art = ota.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, None, now)
        for bad_fallbacks in (
            "https://mirror.example.test/anby.png",
            ["http://insecure.example.test/anby.png"],
        ):
            with self.subTest(fallbacks=bad_fallbacks):
                with self.assertRaises(ValueError):
                    ota.build_art_manifest(
                        self.catalog, self.bundled_codex_art, enka_doc, art, ota.iso_date(AT_LATER),
                        overrides={"agents": {"1011": {"fallbacks": bad_fallbacks}}},
                    )

        fail_dir = self.root / "atomic-fail"
        fail_dir.mkdir()
        with self.assertRaises(ValueError):
            ota.write_json_atomic(fail_dir / "bad.json", {"bad": float("nan")})
        self.assertEqual(list(fail_dir.iterdir()), [])

    def test_banners_fallback_and_history_retention_and_phase_numbering(self):
        self.run_cli()
        self.snapshot_output_to_previous()
        previous = json.loads((self.previous_dir / "banners-v1.json").read_text(encoding="utf-8"))
        now = ota.iso_date(AT_LATER)

        # Fandom 403 / HTML / MediaWiki error preserves previous snapshot.
        for label, payload in [
            ("html", "<html><body>Just a moment</body></html>"),
            ("api-error", json.dumps({"error": {"code": "ratelimited"}})),
            ("empty-pages", json.dumps({"query": {"pages": []}})),
        ]:
            with self.subTest(case=label):
                (self.fixtures / "banners-fandom.json").write_text(payload, encoding="utf-8")
                doc, health = ota.build_banners(ota.Fetcher(self.fixtures), self.bundled_banners, previous, now)
                self.assertEqual(doc, previous)
                self.assertEqual(health["status"], "degraded")
                self.assertTrue(health["fallbackUsed"])

        # Adding a brand-new 3.5 banner merges with retained previous banners and computes phases.
        new_page = {
            "title": "Crimson Dawn/2027-01-13",
            "revisions": [{
                "slots": {
                    "main": {
                        "content": (
                            "{{Signal Search Infobox\n"
                            "|type = Exclusive Channel\n"
                            "|time_start = 2027-01-13 11:00:00\n"
                            "|time_start_offset = GMT+8\n"
                            "|time_end = 2027-02-03 11:59:59\n"
                            "}}\n"
                            "{{Signal Search Pool\n"
                            "|agent_S_F = New Agent\n"
                            "|agent_A_F = Anby;Nicole\n"
                            "}}\n"
                            "{{Change History|3.5}}"
                        )
                    }
                }
            }],
        }
        (self.fixtures / "banners-fandom.json").write_text(json.dumps({"query": {"pages": [new_page]}}), encoding="utf-8")
        doc, health = ota.build_banners(ota.Fetcher(self.fixtures), self.bundled_banners, previous, now)
        self.assertEqual(health["status"], "ok")
        self.assertEqual(len(doc["banners"]), len(previous["banners"]) + 1)
        added = next(b for b in doc["banners"] if b["id"] == "Crimson Dawn/2027-01-13")
        self.assertEqual(added["version"], "3.5")
        self.assertEqual(added["phase"], 1)
        self.assertEqual(added["featuredS"], ["New Agent"])

        # Direct shrink guard rejects dropped banner ID unless allow_shrink=True.
        shrunk = {**doc, "banners": doc["banners"][:-1]}
        with self.assertRaisesRegex(ValueError, "removed previously known entries"):
            ota.validate_banners_artifact(shrunk, floor=doc)
        ota.validate_banners_artifact(shrunk, floor=doc, allow_shrink=True)

    def test_enka_partial_table_degradation_shrink_and_corruption_guards(self):
        self.run_cli()
        self.snapshot_output_to_previous()
        previous = json.loads((self.previous_dir / "enka-v1.json").read_text(encoding="utf-8"))
        now = ota.iso_date(AT_LATER)

        # Multi-language upstream locs.json is trimmed cleanly to English only.
        raw_locs = json.loads((BUNDLED_ENKA / "locs.json").read_text(encoding="utf-8"))
        raw_locs["ja"] = {"HpMax": "最大HP"}
        raw_locs["zh-cn"] = {"HpMax": "最大生命值"}
        raw_locs["en"]["Avatar_NewTest_Name"] = "Test Agent"
        (self.fixtures / "enka/locs.json").write_text(json.dumps(raw_locs), encoding="utf-8")

        # Add a brand new ZZZ version agent + weapon + disc suit.
        avatars = copy.deepcopy(self.bundled_enka["avatars"])
        sample_avatar = copy.deepcopy(next(iter(avatars.values())))
        sample_avatar["Name"] = "Avatar_NewTest_Name"
        sample_avatar["Image"] = "/ui/zzz/IconRole99.png"
        sample_avatar["CircleIcon"] = "/ui/zzz/IconRoleCircle99.png"
        avatars["9999"] = sample_avatar
        (self.fixtures / "enka/avatars.json").write_text(json.dumps(avatars), encoding="utf-8")

        weapons = copy.deepcopy(self.bundled_enka["weapons"])
        sample_weapon = copy.deepcopy(next(iter(weapons.values())))
        sample_weapon["ImagePath"] = "/ui/zzz/Weapon_S_9999.png"
        weapons["19999"] = sample_weapon
        (self.fixtures / "enka/weapons.json").write_text(json.dumps(weapons), encoding="utf-8")

        # Corrupt property.json with HTML while all other 7 tables are valid -> partial degradation!
        (self.fixtures / "enka/property.json").write_text("<html>502 Bad Gateway</html>", encoding="utf-8")

        doc, health = ota.build_enka(ota.Fetcher(self.fixtures), self.bundled_enka, previous, now)
        self.assertEqual(health["status"], "degraded")
        self.assertTrue(health["fallbackUsed"])
        self.assertIn("property", health["detail"])
        self.assertEqual(list(doc["tables"]["locs"].keys()), ["en"])
        self.assertIn("9999", doc["tables"]["avatars"])
        self.assertIn("19999", doc["tables"]["weapons"])
        self.assertEqual(doc["tables"]["property"], previous["tables"]["property"])

        # New Enka avatar & weapon art paths flow into art-manifest-v1.json automatically.
        art = ota.build_art_manifest(self.catalog, self.bundled_codex_art, doc, None, now)
        self.assertEqual(art["agents"]["9999"]["url"], "https://enka.network/ui/zzz/IconRole99.png")
        self.assertEqual(art["agents"]["9999"]["circleIcon"], "https://enka.network/ui/zzz/IconRoleCircle99.png")
        self.assertEqual(art["wEngines"]["19999"]["url"], "https://enka.network/ui/zzz/Weapon_S_9999.png")

        # Corruption guard: out-of-bounds integer stat value is rejected.
        corrupt_avatars = copy.deepcopy(avatars)
        first_key = next(iter(corrupt_avatars))
        corrupt_avatars[first_key]["BaseProps"]["11101"] = ota.ENKA_LARGEST_NUMBER + 1
        with self.assertRaises(ValueError):
            ota.validate_enka_table("avatars", corrupt_avatars)

        # Shrink guard: dropping an avatar ID is rejected during live fetch (preserves previous) and direct validate.
        shrunk_avatars = copy.deepcopy(self.bundled_enka["avatars"])
        dropped_id = next(iter(shrunk_avatars))
        del shrunk_avatars[dropped_id]
        with self.assertRaisesRegex(ValueError, "shrank"):
            ota.check_enka_table_floor("avatars", shrunk_avatars, previous["tables"]["avatars"])
        ota.check_enka_table_floor("avatars", shrunk_avatars, previous["tables"]["avatars"], allow_shrink=True)

        (self.fixtures / "enka/property.json").write_text((BUNDLED_ENKA / "property.json").read_text(), encoding="utf-8")
        (self.fixtures / "enka/avatars.json").write_text(json.dumps(shrunk_avatars), encoding="utf-8")
        doc_after_shrink, shrink_health = ota.build_enka(ota.Fetcher(self.fixtures), self.bundled_enka, previous, now)
        self.assertEqual(shrink_health["status"], "degraded")
        self.assertIn("avatars", shrink_health["detail"])
        self.assertIn(dropped_id, doc_after_shrink["tables"]["avatars"])

    def test_art_manifest_mirrors_overrides_bangboo_id_migration_and_shrink_guard(self):
        now = ota.iso_date(AT)
        enka_doc = {
            "schemaVersion": 1,
            "generatedAt": AT,
            "sources": {"enkaApiDocs": ota.ENKA_API_DOCS_BASE, "enkaPyAssets": ota.ENKA_PY_ASSETS_BASE},
            "tables": self.bundled_enka,
        }
        art = ota.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, None, now)
        for section in ota.ART_SECTIONS:
            self.assertTrue(art[section], f"expected non-empty {section}")

        # Bangboo gets HoYoWiki primary + Fandom icon + Fandom portrait fallback.
        penguin = art["bangboos"]["53001"]
        self.assertEqual(penguin["name"], "Penguinboo")
        self.assertIn("hoyoverse.com", penguin["url"])
        self.assertIn("static.wikia.nocookie.net", penguin["icon"])
        self.assertTrue(any("Special:FilePath/Penguinboo" in u for u in penguin["fallbacks"]))

        # Overrides can add mirror fallback URLs; non-HTTPS URLs are rejected.
        overrides = {
            "agents": {
                "1011": {
                    "fallbacks": ["https://mirror.example.test/anby.png"],
                }
            }
        }
        updated = ota.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, art, ota.iso_date(AT_LATER),
                                         overrides=overrides)
        self.assertEqual(updated["agents"]["1011"]["fallbacks"], ["https://mirror.example.test/anby.png"])

        bad_overrides = {"agents": {"1011": {"url": "http://insecure.example.test/anby.png"}}}
        with self.assertRaises(ValueError):
            ota.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, art, ota.iso_date(AT_LATER),
                                   overrides=bad_overrides)

        # Bangboo previously keyed by name ("Agent Gulliver") migrates cleanly when assigned an ID.
        self.assertIn("Agent Gulliver", art["bangboos"])
        migrated_catalog = copy.deepcopy(self.catalog)
        for row in migrated_catalog["bangboos"]:
            if row["name"] == "Agent Gulliver":
                row["id"] = 54099
        migrated = ota.build_art_manifest(migrated_catalog, self.bundled_codex_art, enka_doc, art, ota.iso_date(AT_LATER))
        self.assertNotIn("Agent Gulliver", migrated["bangboos"])
        self.assertIn("54099", migrated["bangboos"])
        self.assertEqual(migrated["bangboos"]["54099"]["name"], "Agent Gulliver")

        # Shrink guard blocks removing a key unless allow_shrink=True.
        remove_override = {"materials": {"Denny": None}}
        with self.assertRaisesRegex(ValueError, "removed"):
            ota.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, art, ota.iso_date(AT_LATER),
                                   overrides=remove_override)
        shrunk = ota.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, art, ota.iso_date(AT_LATER),
                                        overrides=remove_override, allow_shrink=True)
        self.assertNotIn("Denny", shrunk["materials"])

    def test_status_notices_expiry_catalog_health_and_scraper_kill_switches(self):
        self.run_cli()
        self.snapshot_output_to_previous()

        status_config = self.root / "status-config.json"
        status_config.write_text(json.dumps({
            "minSupportedVersion": "1.0.0",
            "notices": [
                {
                    "id": "expired-notice",
                    "severity": "info",
                    "title": "Old",
                    "message": "Already ended",
                    "endsAt": "2026-12-01T00:00:00Z",
                },
                {
                    "id": "active-notice",
                    "severity": "warning",
                    "title": "Wiki maintenance",
                    "message": "Banners paused during wiki outage.",
                    "startsAt": "2026-12-17T00:00:00Z",
                    "endsAt": "2026-12-20T00:00:00Z",
                },
            ],
            "featureFlags": {
                "bannersScraperEnabled": False,
                "directBannersScraperEnabled": False,
            },
        }), encoding="utf-8")

        catalog_health = self.root / "catalog-health.json"
        catalog_health.write_text(json.dumps({
            "health": {
                "catalogCodes": {
                    "status": "ok",
                    "source": "https://zenless-zone-zero.fandom.com/wiki/Redemption_Code",
                    "fallbackUsed": False,
                },
                "catalogDeadlyAssault": {
                    "status": "degraded",
                    "source": "https://zenless-zone-zero.fandom.com/wiki/Category:Deadly_Assault",
                    "fallbackUsed": True,
                    "detail": "HTTP 403: Forbidden",
                },
            },
            "warnings": ["Deadly Assault degraded"],
        }), encoding="utf-8")

        # Even if banners fixture is deleted/broken, kill-switch keeps previous banners without error!
        (self.fixtures / "banners-fandom.json").write_text("CORRUPT", encoding="utf-8")
        self.run_cli(
            "--previous-dir", self.previous_dir,
            "--status-config", status_config,
            "--catalog-health", catalog_health,
            "--at", AT_LATER,
        )
        status = json.loads((self.output_dir / "status-v1.json").read_text(encoding="utf-8"))
        self.assertEqual([n["id"] for n in status["notices"]], ["active-notice"])
        self.assertEqual(status["upstreamHealth"]["banners"]["status"], "disabled")
        self.assertTrue(status["upstreamHealth"]["banners"]["fallbackUsed"])
        self.assertEqual(status["upstreamHealth"]["catalogCodes"]["status"], "ok")
        self.assertEqual(status["upstreamHealth"]["catalogDeadlyAssault"]["status"], "degraded")
        self.assertFalse(status["featureFlags"]["bannersScraperEnabled"])
        self.assertEqual(
            (self.output_dir / "banners-v1.json").read_bytes(),
            (self.previous_dir / "banners-v1.json").read_bytes(),
        )

    def test_status_schema_validation_rejects_invalid_inputs(self):
        self.run_cli()
        base_status = json.loads((self.output_dir / "status-v1.json").read_text(encoding="utf-8"))
        invalid_cases = {
            "schemaVersion": lambda d: d.update(schemaVersion=2),
            "minSupportedVersion": lambda d: d.update(minSupportedVersion="v1"),
            "artifact sha256": lambda d: d["artifacts"]["events"].update(sha256="not-a-sha"),
            "health status": lambda d: d["upstreamHealth"]["events"].update(status="broken"),
            "featureFlag type": lambda d: d["featureFlags"].update(useOTAEvents="yes"),
            "duplicate notice id": lambda d: d.update(notices=[
                {"id": "dup", "severity": "info", "title": "A", "message": "B"},
                {"id": "dup", "severity": "warning", "title": "C", "message": "D"},
            ]),
            "notice window": lambda d: d.update(notices=[{
                "id": "bad-window", "severity": "info", "title": "A", "message": "B",
                "startsAt": "2026-12-20T00:00:00Z", "endsAt": "2026-12-19T00:00:00Z",
            }]),
            "notice severity": lambda d: d.update(notices=[
                {"id": "bad-sev", "severity": "urgent", "title": "A", "message": "B"},
            ]),
        }
        for label, mutate in invalid_cases.items():
            with self.subTest(case=label):
                doc = copy.deepcopy(base_status)
                mutate(doc)
                with self.assertRaises(ValueError):
                    ota.validate_status_artifact(doc)


if __name__ == "__main__":
    unittest.main()
