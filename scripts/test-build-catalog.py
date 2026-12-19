#!/usr/bin/env python3

import io
import json
import os
import runpy
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "scripts/build-catalog.py"
BASE = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"
AT = "2026-11-28T11:00:00Z"
DEFAULT_SWIFT_TEST_TIMEOUT = 600
HAS_SWIFT = sys.platform == "darwin" or shutil.which("swift") is not None
HAS_BASH = sys.platform == "darwin" or shutil.which("bash") is not None


def swift_catalog_validation_command(env=None):
    source = os.environ if env is None else env
    skip_build = source.get("RIDU_SWIFT_TEST_SKIP_BUILD", "").strip().lower() in ("1", "true", "yes")
    command = ["swift", "test", "--package-path", "Packages/StationCore"]
    if skip_build:
        command.append("--skip-build")
    else:
        command.extend(["-Xswiftc", "-warnings-as-errors"])
    command.extend(["--filter", "publishedCatalogDecodes"])
    return command


def swift_catalog_validation_timeout(env=None):
    source = os.environ if env is None else env
    raw = source.get("RIDU_SWIFT_TEST_TIMEOUT", "").strip()
    if not raw:
        return DEFAULT_SWIFT_TEST_TIMEOUT
    value = int(raw)
    if value <= 0:
        raise ValueError("RIDU_SWIFT_TEST_TIMEOUT must be positive")
    return value
CODE_PAGE = """
==All Codes==
{{Redemption Code Container|1=
<!-- {{Redemption Code Row|COMMENT|A|{{Item List|Denny*1}}|2026-11-20|indef}} -->
{{Redemption Code Row|gold123|ref=<ref>[https://example.test/ Source]</ref>|NA|{{Item List|Polychrome*60;Denny*6,666|mode=br}}|2026-11-27|2026-12-10 12:00:00}}
{{Redemption Code Row|GOLD123|EU|{{Item List|Polychrome*60}}|2026-11-26|unknown}}
{{Redemption Code Row|ASIA123|SEA|{{Item List|Denny*123}}|2026-11-25|indef}}
{{Redemption Code Row|PAST123|A|{{Item List|Denny*1}}|2026-11-19|2026-11-20}}
{{Redemption Code Row|CLOSED123|A|{{Item List|Denny*1}}|2026-11-19|exp}}
{{Redemption Code Row|CHINA123|CN|{{Item List|Denny*1}}|2026-11-19|indef}}
{{Redemption Code Row|NOTACODE|notacode=yes|A|{{Item List|Denny*1}}|2026-11-20|indef}}
}}
"""
CYCLE_PAGE = """
{{Event Infobox|time_start=2026-11-20 04:00:00|time_end=2026-12-02 03:59:59|time_end_offset=UTC+8}}
==Challenges==
{{Deadly Assault Stage|enemy=[[Kusarikku]]|enemylv=70|weakness=Fire, Electric}}
{{Deadly Assault Stage|enemy=Kusarikku|enemylv=70|weakness=Fire}}
{{Deadly Assault Stage|enemy=[[Fixture Boss|Fixture Automaton]]|enemylv=70|weakness={{Attribute|Wind, Ice}}}}
"""


class BuildCatalogTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.fixtures = self.root / "fixtures"
        self.fixtures.mkdir()
        self.output = self.root / "catalog.json"
        self.base = json.loads(BASE.read_text())
        self.write_fixture("boss-Fixture%20Boss.wiki", "{{Enemy Infobox|image=[[File:Enemy Automaton.png|portrait]]}}")
        self.imageinfo = "imageinfo-Enemy%20Automaton.png.json"
        self.portrait = "https://images.example.test/automaton.png"
        self.write_fixture(self.imageinfo, json.dumps({"query": {"pages": {
            "42": {"imageinfo": [{"url": self.portrait}]},
        }}}))
        self.write_fixture("redemption-code.wiki", CODE_PAGE)
        self.write_fixture("deadly-assault-rotations.json", json.dumps({"query": {"categorymembers": [
            {"title": "Deadly Assault"}, {"title": "Deadly Assault/2026-12-04"},
            {"title": "Deadly Assault/2026-11-20"}, {"title": "Deadly Assault/2026-02-30"},
        ]}}))
        self.write_fixture("deadly-assault-2026-11-20.wiki", CYCLE_PAGE)

    def write_fixture(self, name, text):
        (self.fixtures / name).write_text(text, encoding="utf-8")

    def build(self, *options, check=True):
        result = subprocess.run(
            [sys.executable, str(BUILD), "--offline-fixtures", str(self.fixtures), "--output", str(self.output),
             "--at", AT, *map(str, options)],
            capture_output=True, text=True,
        )
        if check:
            self.assertEqual(result.returncode, 0, result.stderr)
        return result

    def catalog(self):
        return json.loads(self.output.read_text())

    def test_merges_active_wiki_data_and_retains_the_bundled_inventory(self):
        self.build()
        catalog = self.catalog()
        for key in ("agents", "wEngines", "bangboos", "discSets", "coming", "standardPool"):
            self.assertEqual(catalog[key], self.base[key])
        self.assertEqual(catalog["generatedAt"], self.base["generatedAt"])
        self.assertEqual([entry["code"] for entry in catalog["codes"]], ["ASIA123", "GOLD123"])
        self.assertEqual(catalog["codes"][1], {
            "code": "GOLD123", "firstSeen": "2026-11-26T00:00:00Z", "expires": "2026-12-10T12:00:00Z",
            "regions": ["prod_gf_eu", "prod_gf_us"], "rewards": ["Polychrome ×60", "Denny ×6,666"],
            "source": "https://zenless-zone-zero.fandom.com/wiki/Redemption_Code",
        })
        self.assertEqual(catalog["codes"][0]["regions"], ["prod_gf_jp"])
        bosses = {row["name"]: row for row in catalog["endgame"]["bosses"]}
        self.assertEqual(bosses.pop("Fixture Boss"), {"name": "Fixture Boss", "aliases": ["Fixture Automaton"],
                         "weaknesses": ["Wind", "Ice"], "portraitURL": self.portrait})
        self.assertEqual(list(bosses.values()), self.base["endgame"]["bosses"])
        self.assertEqual(self.output.read_text(), json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n")

    def test_bundled_boss_portraits_cover_the_reported_names(self):
        bosses = self.base["endgame"]["bosses"]
        missing = [boss["name"] for boss in bosses if not urlsplit(boss.get("portraitURL", "")).hostname]
        self.assertEqual(missing, [])
        self.assertTrue({"Integrated - Girtablullu", "Etheric Other - Truvia", "Unknown Corruption Complex",
                         "Autonomous Assault Unit - Typhon Destroyer", "Rewritten - Sanguine Sweeper",
                         "Discordant Solo - Vesper", "Newborn Chain - Nameless Kelim",
                         "Phaethon of the Scorched Horizon"}.issubset({boss["name"] for boss in bosses}))

    def test_migrates_legacy_ota_and_merges_masked_stages_without_losing_portraits(self):
        previous = self.root / "previous.json"
        previous.write_text(json.dumps({**self.base, "endgame": {"bosses": [
            {"name": "Kusarikku", "weaknesses": ["Wind"]},
        ]}}))
        self.write_fixture("deadly-assault-2026-11-20.wiki", CYCLE_PAGE.replace(
            "[[Fixture Boss|Fixture Automaton]]", "Newborn Chain - ???"))
        self.build("--previous", previous)
        bosses = self.catalog()["endgame"]["bosses"]
        self.assertEqual({boss["name"] for boss in bosses}, {boss["name"] for boss in self.base["endgame"]["bosses"]})
        kelim = next(boss for boss in bosses if boss["name"] == "Newborn Chain - Nameless Kelim")
        self.assertIn("Nameless_Kelim.png", kelim["portraitURL"])
        self.assertEqual(kelim["weaknesses"], ["Wind", "Ice"])

    def test_unusable_new_portrait_leaves_previous_output_intact(self):
        self.output.write_text("previous output")
        for url in [None, "", "/relative.png", "https:missing-host", "http://example.test/boss.png",
                    "https://name@example.test/boss.png"]:
            with self.subTest(url=url):
                info = [] if url is None else [{"url": url}]
                self.write_fixture(self.imageinfo, json.dumps({"query": {"pages": {"1": {"imageinfo": info}}}}))
                self.assertNotEqual(self.build(check=False).returncode, 0)
                self.assertEqual(self.output.read_text(), "previous output")

    def test_dead_cdn_link_is_replaced_from_imageinfo(self):
        old = "https://images.example.test/deleted.png"
        self.base["endgame"]["bosses"].append({"name": "Fixture Boss", "portraitURL": old, "weaknesses": []})

        def head(request, timeout):
            self.assertEqual(request.get_method(), "HEAD")
            if request.full_url == old:
                raise HTTPError(old, 404, "Not found", None, io.BytesIO())
            response = MagicMock()
            response.__enter__.return_value = response
            response.url = request.full_url
            response.headers.get_content_type.return_value = "image/png"
            return response

        with patch("urllib.request.urlopen", side_effect=head):
            script = runpy.run_path(str(BUILD))
            wiki = script["Wiki"](self.fixtures)
            wiki.verify_portrait = script["Wiki"](None).verify_portrait
            result = script["build"](self.base, self.base, wiki, script["iso_date"](AT))
        boss = next(row for row in result["endgame"]["bosses"] if row["name"] == "Fixture Boss")
        self.assertEqual(boss["portraitURL"], self.portrait)

    def test_source_failure_preserves_the_last_published_codes_and_bosses(self):
        self.build()
        previous = self.root / "previous.json"
        previous.write_bytes(self.output.read_bytes())
        self.write_fixture("redemption-code.wiki", "An unrelated article")
        self.write_fixture("deadly-assault-rotations.json", '{"query":{"unrelated":[]}}')
        result = self.build("--previous", previous)
        self.assertIn("Redemption Code", result.stderr)
        self.assertIn("Deadly Assault", result.stderr)
        self.assertEqual(self.output.read_bytes(), previous.read_bytes())

    def test_malformed_row_preserves_valid_entries_and_known_expiry(self):
        self.build()
        previous = self.root / "previous.json"
        previous.write_bytes(self.output.read_bytes())
        self.write_fixture("redemption-code.wiki", """
        {{Redemption Code Row|gold123|NA|{{Item List|Polychrome*60;Denny*6,666}}|2026-11-27|unknown}}
        {{Redemption Code Row|ASIA123|SEA|{{Item List|Denny*123}}|invalid-date|indef}}
        """)
        result = self.build("--previous", previous)
        self.assertIn("ASIA123", result.stderr)
        self.assertEqual(self.output.read_bytes(), previous.read_bytes())

    def test_retains_the_seed_between_rotations_and_expires_old_codes_on_failure(self):
        self.write_fixture("redemption-code.wiki", "")
        previous = self.root / "previous.json"
        self.base["codes"][0]["expires"] = "2026-12-04T10:00:00Z"
        previous.write_text(json.dumps(self.base))
        self.build("--previous", previous, "--at", "2026-12-04T12:00:00Z")
        catalog = self.catalog()
        self.assertEqual(catalog["endgame"]["bosses"], self.base["endgame"]["bosses"])
        self.assertEqual(catalog["generatedAt"], "2026-12-04T12:00:00Z")
        codes = {entry["code"] for entry in catalog["codes"]}
        self.assertIn("ZENLESSGIFT", codes)
        self.assertNotIn("AGENTVRELEASE34", codes)
        previous.write_bytes(self.output.read_bytes())
        self.build("--previous", previous, "--at", "2026-12-04T18:00:00Z")
        self.assertEqual(self.output.read_bytes(), previous.read_bytes())

    def test_rejects_invalid_schema_invariants_without_overwriting_output(self):
        def add_duplicate(catalog, key):
            catalog[key].append(catalog[key][0])

        invalid = {
            "schema version": lambda catalog: catalog.update(schemaVersion=2),
            "generatedAt": lambda catalog: catalog.update(generatedAt="2026-02-30T00:00:00Z"),
            "agent id": lambda catalog: add_duplicate(catalog, "agents"),
            "w-engine id": lambda catalog: add_duplicate(catalog, "wEngines"),
            "bangboo name": lambda catalog: catalog["bangboos"][1].update(name=catalog["bangboos"][0]["name"].lower()),
            "bangboo id": lambda catalog: catalog["bangboos"][1].update(id=catalog["bangboos"][0]["id"]),
            "disc id": lambda catalog: add_duplicate(catalog, "discSets"),
            "cleanup domain": lambda catalog: catalog["discSets"].pop(),
            "coming agent": lambda catalog: catalog["coming"][0].update(agentID=-42),
            "code": lambda catalog: catalog["codes"].append(dict(catalog["codes"][0], code=catalog["codes"][0]["code"].lower())),
        }
        path = self.root / "base.json"
        self.output.write_text("keep this")
        for name, corrupt in invalid.items():
            with self.subTest(name=name):
                catalog = json.loads(BASE.read_text())
                corrupt(catalog)
                path.write_text(json.dumps(catalog))
                self.assertNotEqual(self.build("--base", path, check=False).returncode, 0)
                self.assertEqual(self.output.read_text(), "keep this")

    def test_overlay_upserts_and_diff_are_repeatable_and_preserve_future_keys(self):
        overlay = self.root / "overrides.json"
        report = self.root / "report.md"
        original = self.base["agents"][0]
        new = {**original, "id": 99001, "name": "Pilot", "specialty": "Pilot", "attribute": "Plasma"}
        overlay.write_text(json.dumps({
            "patchVersion": "9.0", "future": {"enabled": True},
            "agents": {"upsert": [{"id": original["id"], "faction": "New faction", "futureTag": 42}, new]},
            "endgame": {"bosses": {"upsert": [
                {"name": "Kusarikku", "extraTags": ["Future"]},
                {"name": "A New Boss", "weaknesses": ["Plasma"], "portraitURL": self.portrait},
            ]}},
        }))
        self.write_fixture("deadly-assault-2026-11-20.wiki", CYCLE_PAGE.replace("Fire, Electric", "Plasma, Electric"))
        options = ["--overrides", overlay, "--diff-report", report]
        self.build(*options)
        catalog = self.catalog()
        self.assertEqual(catalog["agents"][0], {**original, "faction": "New faction", "futureTag": 42})
        self.assertEqual(catalog["agents"][-1], new)
        self.assertEqual(catalog["future"], {"enabled": True})
        boss = next(b for b in catalog["endgame"]["bosses"] if b["name"] == "Kusarikku")
        self.assertIn("Plasma", boss["weaknesses"])
        self.assertEqual(boss["extraTags"], ["Future"])
        self.assertIn("added 1 (Pilot)", report.read_text())
        self.assertIn(f"updated 1 ({original['name']})", report.read_text())
        self.assertIn("Inventory floors passed", report.read_text())
        previous = self.root / "previous.json"
        previous.write_bytes(self.output.read_bytes())
        self.build(*options, "--previous", previous)
        self.assertEqual(self.output.read_bytes(), previous.read_bytes())
        self.assertIn("agents: unchanged", report.read_text())

    def test_inventory_removals_require_permission_even_when_counts_do_not_drop(self):
        overlay = self.root / "overrides.json"
        report = self.root / "report.md"
        for section in ("agents", "wEngines", "bangboos", "discSets", "endgame.bosses"):
            with self.subTest(section=section):
                if section == "endgame.bosses":
                    rows = self.base["endgame"]["bosses"][1:]
                    patch = {"endgame": {"bosses": rows}}
                else:
                    rows = [dict(row) for row in self.base[section]]
                    key = "id" if rows[0].get("id") else "name"
                    rows[0][key] = 99001 if key == "id" else "Futureboo"
                    patch = {section: rows}
                overlay.write_text(json.dumps(patch))
                self.output.write_text("last good")
                result = self.build("--overrides", overlay, check=False)
                self.assertIn("--allow-shrink", result.stderr)
                self.assertEqual(self.output.read_text(), "last good")
                self.build("--overrides", overlay, "--allow-shrink", "--diff-report", report)
                self.assertIn("removed 1", report.read_text())
                self.assertIn("explicitly allowed", report.read_text())

    def test_assigning_a_bangboo_id_updates_the_existing_row(self):
        base = self.root / "base.json"
        row = self.base["bangboos"][0]
        real_id = row.pop("id")
        base.write_text(json.dumps(self.base))
        overlay = self.root / "overrides.json"
        overlay.write_text(json.dumps({"bangboos": {"upsert": [{"id": real_id, "name": row["name"]}]}}))
        report = self.root / "report.md"
        self.build("--base", base, "--overrides", overlay, "--diff-report", report)
        self.assertEqual(self.catalog()["bangboos"][0], {**row, "id": real_id})
        self.assertIn("bangboos: updated 1", report.read_text())

    def test_partial_base_cannot_erase_previously_published_ids(self):
        previous = self.root / "previous.json"
        old = json.loads(BASE.read_text())
        old["wEngines"].append({**old["wEngines"][0], "id": 99999, "name": "Past patch"})
        previous.write_text(json.dumps(old))
        report = self.root / "diff.md"
        result = self.build("--previous", previous, "--diff-report", report, check=False)
        self.assertIn("wEngines removed 99999", result.stderr)
        self.assertIn("wEngines removed 99999", report.read_text())
        self.assertFalse(self.output.exists())

    def test_overlay_preserves_strict_validation(self):
        overlay = self.root / "overrides.json"
        for contents in [
            '{"schemaVersion": 2}', '{"patchVersion":"a","patchVersion":"b"}',
            '{"agents":{"upsert":[{"id":1011},{"id":1011}]}}',
            json.dumps({"discSets": self.base["discSets"][1:]}),
        ]:
            with self.subTest(contents=contents[:40]):
                overlay.write_text(contents)
                self.assertNotEqual(self.build("--allow-shrink", "--overrides", overlay, check=False).returncode, 0)
                self.assertFalse(self.output.exists())

    def test_retries_transient_http_and_timeout_with_exponential_backoff(self):
        script = runpy.run_path(str(BUILD))
        sleeps = []
        attempts = {"count": 0}

        def flaky_urlopen(request, timeout):
            attempts["count"] += 1
            if attempts["count"] == 1:
                raise HTTPError(request.full_url, 503, "Service Unavailable", None, io.BytesIO())
            if attempts["count"] == 2:
                headers = {"Retry-After": "3"}
                raise HTTPError(request.full_url, 429, "Too Many Requests", headers, io.BytesIO())
            response = MagicMock()
            response.__enter__.return_value = response
            response.read.return_value = json.dumps({"parse": {"wikitext": {"*": "ok"}}}).encode("utf-8")
            return response

        with patch("urllib.request.urlopen", side_effect=flaky_urlopen):
            wiki = script["Wiki"](None, max_attempts=3, base_backoff=1.0, sleep=sleeps.append)
            payload = wiki.request(action="parse", page="Redemption Code")
        self.assertEqual(payload, {"parse": {"wikitext": {"*": "ok"}}})
        self.assertEqual(attempts["count"], 3)
        self.assertEqual(sleeps, [1.0, 3.0])

        sleeps.clear()
        timeout_attempts = {"count": 0}

        def timeout_then_ok(request, timeout):
            timeout_attempts["count"] += 1
            if timeout_attempts["count"] < 3:
                raise TimeoutError("timed out")
            response = MagicMock()
            response.__enter__.return_value = response
            response.read.return_value = json.dumps({"ok": True}).encode("utf-8")
            return response

        with patch("urllib.request.urlopen", side_effect=timeout_then_ok):
            wiki = script["Wiki"](None, max_attempts=3, base_backoff=0.5, sleep=sleeps.append)
            self.assertEqual(wiki.request(action="query"), {"ok": True})
        self.assertEqual(sleeps, [0.5, 1.0])

    def test_cloudflare_403_and_html_challenge_degrade_gracefully_with_warnings(self):
        script = runpy.run_path(str(BUILD))
        sleeps = []
        calls = {"count": 0}

        def blocked_urlopen(request, timeout):
            calls["count"] += 1
            if request.get_method() == "HEAD":
                raise HTTPError(request.full_url, 403, "Forbidden", None, io.BytesIO())
            if "Redemption" in request.full_url:
                raise HTTPError(request.full_url, 403, "Forbidden", None, io.BytesIO())
            response = MagicMock()
            response.__enter__.return_value = response
            response.read.return_value = b"<!DOCTYPE html><html><body>Just a moment...</body></html>"
            return response

        with patch("urllib.request.urlopen", side_effect=blocked_urlopen):
            wiki = script["Wiki"](None, max_attempts=3, base_backoff=1.0, sleep=sleeps.append)
            warnings = []
            health = {}
            result = script["build"](self.base, self.base, wiki, script["iso_date"](AT),
                                     warnings=warnings, health=health)

        self.assertEqual(sleeps, [])
        self.assertEqual(result["endgame"]["bosses"], self.base["endgame"]["bosses"])
        self.assertEqual(health["catalogCodes"]["status"], "degraded")
        self.assertTrue(health["catalogCodes"]["fallbackUsed"])
        self.assertEqual(health["catalogDeadlyAssault"]["status"], "degraded")
        self.assertEqual(health["catalogPortraits"]["status"], "degraded")
        report = script["diff_report"](self.base, result, False, warnings=warnings)
        self.assertIn("### Upstream warnings", report)
        self.assertIn("HTTP 403", report)
        self.assertIn("HTML instead of JSON", report)

    def test_new_active_boss_portrait_403_skips_new_boss_and_preserves_previous(self):
        script = runpy.run_path(str(BUILD))
        wiki = script["Wiki"](self.fixtures)
        original_article = wiki.article

        def flaky_article(title, fixture):
            if title == "Fixture Boss":
                raise HTTPError("https://zenless-zone-zero.fandom.com/api.php", 403, "Forbidden", None, io.BytesIO())
            return original_article(title, fixture)

        wiki.article = flaky_article
        warnings = []
        health = {}
        result = script["build"](self.base, self.base, wiki, script["iso_date"](AT),
                                 warnings=warnings, health=health)
        boss_names = {row["name"] for row in result["endgame"]["bosses"]}
        self.assertNotIn("Fixture Boss", boss_names)
        self.assertEqual(boss_names, {row["name"] for row in self.base["endgame"]["bosses"]})
        self.assertEqual(health["catalogPortraits"]["status"], "degraded")
        self.assertTrue(any("Fixture Boss" in w for w in warnings))

    def test_health_report_and_warnings_in_diff_report_cli(self):
        self.build()
        previous = self.root / "previous.json"
        previous.write_bytes(self.output.read_bytes())
        self.write_fixture("redemption-code.wiki", "An unrelated article")
        report = self.root / "diff.md"
        health = self.root / "health.json"
        self.build("--previous", previous, "--diff-report", report, "--health-report", health)
        self.assertIn("### Upstream warnings", report.read_text())
        self.assertIn("Redemption Code", report.read_text())
        health_payload = json.loads(health.read_text())
        self.assertEqual(health_payload["health"]["catalogCodes"]["status"], "degraded")
        self.assertEqual(health_payload["health"]["catalogDeadlyAssault"]["status"], "ok")
        self.assertTrue(health_payload["warnings"])

    @unittest.skipUnless(HAS_BASH, "requires bash")
    def test_workflow_publishes_all_feeds_in_one_fast_forward_and_skips_noops(self):
        self.build()
        workflow = (ROOT / ".github/workflows/update-catalog.yml").read_text()
        publish = textwrap.dedent(workflow.split("      - name: Publish changed catalog\n", 1)[1].split("        run: |\n", 1)[1])
        legacy = self.root / "legacy.json"
        legacy.write_bytes(self.output.read_bytes())
        ota_dir = self.root / "ota-artifacts"
        ota_dir.mkdir()
        companions = ("events-v1.json", "banners-v1.json", "enka-v1.json", "art-manifest-v1.json", "status-v1.json")
        for name in companions:
            (ota_dir / name).write_text(json.dumps({"artifact": name, "v": 1}) + "\n", encoding="utf-8")
        publish = (publish
                   .replace("/tmp/legacy-catalog.json", str(legacy))
                   .replace("/tmp/catalog.json", str(self.output))
                   .replace("/tmp/ota-artifacts", str(ota_dir)))
        repository = self.root / "checkout"
        remote = self.root / "remote.git"
        subprocess.run(["git", "init", "--quiet", "--bare", str(remote)], check=True)
        subprocess.run(["git", "init", "--quiet", str(repository)], check=True)

        def git(*args, cwd=repository):
            return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, text=True).stdout.strip()

        def publish_catalog(parent="", check=True):
            with tempfile.TemporaryDirectory() as runner:
                result = subprocess.run(["bash", "-euo", "pipefail", "-c", publish], cwd=repository,
                                        env={**os.environ, "RUNNER_TEMP": runner, "CATALOG_PARENT": parent},
                                        capture_output=True, text=True)
            if not check:
                return result
            self.assertEqual(result.returncode, 0, result.stderr)
            return git("rev-parse", "refs/heads/catalog-data", cwd=remote)

        git("remote", "add", "origin", str(remote))
        first = publish_catalog()
        self.assertEqual(git("rev-list", "--parents", "-1", first, cwd=remote), first)
        expected_files = sorted(["catalog-v1.json", "catalog.json", *companions])
        self.assertEqual(git("ls-tree", "--name-only", first, cwd=remote).splitlines(), expected_files)
        self.assertEqual(publish_catalog(first), first)
        catalog = self.catalog()
        catalog["patchVersion"] = "9.0"
        self.output.write_text(json.dumps(catalog))
        (ota_dir / "status-v1.json").write_text(json.dumps({"artifact": "status-v1.json", "v": 2}) + "\n", encoding="utf-8")
        second = publish_catalog(first)
        self.assertEqual(git("rev-list", "--parents", "-1", second, cwd=remote), f"{second} {first}")
        self.assertEqual(json.loads(git("show", f"{second}:catalog-v1.json", cwd=remote)), catalog)
        self.assertEqual(json.loads(git("show", f"{second}:catalog.json", cwd=remote)), json.loads(legacy.read_text()))
        self.assertEqual(json.loads(git("show", f"{second}:status-v1.json", cwd=remote)), {"artifact": "status-v1.json", "v": 2})
        catalog["patchVersion"] = "stale concurrent run"
        self.output.write_text(json.dumps(catalog))
        self.assertNotEqual(publish_catalog(first, check=False).returncode, 0)
        self.assertEqual(git("rev-parse", "refs/heads/catalog-data", cwd=remote), second)

    def test_dead_link_and_new_boss_html_challenge_degrade_without_crashing(self):
        old = "https://images.example.test/deleted.png"
        self.base["endgame"]["bosses"].append({"name": "Existing Broken Boss", "portraitURL": old, "weaknesses": []})

        def blocked_lookup(request, timeout):
            if request.get_method() == "HEAD":
                if request.full_url == old:
                    raise HTTPError(old, 404, "Not found", None, io.BytesIO())
                response = MagicMock()
                response.__enter__.return_value = response
                response.url = request.full_url
                response.headers.get_content_type.return_value = "image/png"
                return response
            response = MagicMock()
            response.__enter__.return_value = response
            response.read.return_value = b"<!DOCTYPE html><html><body>Just a moment...</body></html>"
            return response

        with patch("urllib.request.urlopen", side_effect=blocked_lookup):
            script = runpy.run_path(str(BUILD))
            wiki = script["Wiki"](self.fixtures)
            live_wiki = script["Wiki"](None, max_attempts=1, base_backoff=0.0, sleep=lambda _: None)
            wiki.verify_portrait = live_wiki.verify_portrait
            original_article = wiki.article

            def mixed_article(title, fixture):
                if title in ("Existing Broken Boss", "Fixture Boss"):
                    return live_wiki.article(title, fixture)
                return original_article(title, fixture)

            wiki.article = mixed_article
            warnings = []
            health = {}
            result = script["build"](self.base, self.base, wiki, script["iso_date"](AT),
                                     warnings=warnings, health=health)

        bosses = {row["name"]: row for row in result["endgame"]["bosses"]}
        self.assertEqual(bosses["Existing Broken Boss"]["portraitURL"], old)
        self.assertNotIn("Fixture Boss", bosses)
        self.assertEqual(health["catalogPortraits"]["status"], "degraded")
        self.assertTrue(any("Existing Broken Boss" in w for w in warnings))
        self.assertTrue(any("Fixture Boss" in w for w in warnings))

    def test_write_json_atomic_uses_lf_and_cleans_up_temp_file_on_error(self):
        script = runpy.run_path(str(BUILD))
        target = self.root / "atomic.json"
        script["write_json_atomic"](target, {"a": 1, "b": "line"})
        self.assertNotIn(b"\r\n", target.read_bytes())

        error_dir = self.root / "atomic-fail"
        error_dir.mkdir()
        with self.assertRaises(ValueError):
            script["write_json_atomic"](error_dir / "bad.json", {"bad": float("nan")})
        self.assertEqual(list(error_dir.iterdir()), [])

    def test_swift_validation_command_and_timeout_configuration(self):
        self.assertEqual(
            swift_catalog_validation_command({}),
            ["swift", "test", "--package-path", "Packages/StationCore", "-Xswiftc", "-warnings-as-errors",
             "--filter", "publishedCatalogDecodes"],
        )
        self.assertEqual(
            swift_catalog_validation_command({"RIDU_SWIFT_TEST_SKIP_BUILD": "1"}),
            ["swift", "test", "--package-path", "Packages/StationCore", "--skip-build",
             "--filter", "publishedCatalogDecodes"],
        )
        self.assertGreaterEqual(swift_catalog_validation_timeout({}), 600)
        self.assertEqual(swift_catalog_validation_timeout({"RIDU_SWIFT_TEST_TIMEOUT": "300"}), 300)
        with self.assertRaises(ValueError):
            swift_catalog_validation_timeout({"RIDU_SWIFT_TEST_TIMEOUT": "0"})

    @unittest.skipUnless(HAS_SWIFT, "requires swift toolchain")
    def test_swift_public_catalog_decodes_the_generated_file(self):
        self.build()
        result = subprocess.run(
            swift_catalog_validation_command(),
            cwd=ROOT, env={**os.environ, "RIDU_VALIDATE_CATALOG_PATH": str(self.output)},
            capture_output=True, text=True, timeout=swift_catalog_validation_timeout(),
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("1 test in 1 suite passed", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
