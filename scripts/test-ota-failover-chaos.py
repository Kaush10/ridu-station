#!/usr/bin/env python3
"""Deterministic offline chaos and upstream-failover resilience tests for OTA scripts."""

from __future__ import annotations

import copy
import hashlib
import http.client
import importlib.util
import io
import ipaddress
import json
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError, URLError
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))


def _load_script_module(module_name: str, filename: str):
    existing = sys.modules.get(module_name)
    if existing is not None:
        return existing
    path = SCRIPTS_DIR / filename
    spec = importlib.util.spec_from_file_location(module_name, path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    spec.loader.exec_module(module)
    return module


CATALOG_MOD = _load_script_module("ota_chaos_build_catalog", "build-catalog.py")
OTA_MOD = _load_script_module("build_ota_artifacts", "build_ota_artifacts.py")
AUDIT_MOD = _load_script_module("ota_chaos_audit_remote_assets", "audit-remote-assets.py")
TEST_CATALOG_MOD = _load_script_module("ota_chaos_test_build_catalog", "test-build-catalog.py")

BUILD_CATALOG_SCRIPT = SCRIPTS_DIR / "build-catalog.py"
BUILD_OTA_SCRIPT = SCRIPTS_DIR / "build_ota_artifacts.py"

BUNDLED_CATALOG = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"
BUNDLED_EVENTS = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/events-zzz-en-US.json"
BUNDLED_BANNERS = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/banners-fandom.json"
BUNDLED_CODEX_ART = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/codex-art-sources.json"
BUNDLED_ENKA = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Enka"

AT = "2026-11-28T11:00:00Z"
AT_LATER = "2026-12-18T12:00:00Z"
AT_EARLIER = "2026-11-01T00:00:00Z"


class _FakeHeaders(dict):
    def __init__(self, initial=None, content_type="application/json"):
        super().__init__(initial or {})
        self._content_type = content_type

    def get_content_type(self):
        raw = self.get("Content-Type") or self.get("content-type")
        if raw:
            return raw.split(";", 1)[0].strip().lower()
        return self._content_type


class _FakeHTTPResponse:
    def __init__(
        self,
        body: bytes = b"",
        *,
        status: int = 200,
        headers: dict[str, str] | None = None,
        url: str = "https://example.test/",
        read_error: BaseException | None = None,
        content_type: str = "application/json",
    ):
        self._body = body
        self.status = status
        self.headers = _FakeHeaders(headers, content_type=content_type)
        self.url = url
        self._read_error = read_error

    def read(self, n: int = -1) -> bytes:
        if self._read_error is not None:
            raise self._read_error
        return self._body[:n] if n >= 0 else self._body

    def geturl(self) -> str:
        return self.url

    def getcode(self) -> int:
        return self.status

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


# ---------------------------------------------------------------------------
# 1. scripts/build-catalog.py chaos & failover tests
# ---------------------------------------------------------------------------


class BuildCatalogChaosFailoverTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.fixtures = self.root / "fixtures"
        self.fixtures.mkdir()
        self.output = self.root / "catalog-v1.json"
        self.base = json.loads(BUNDLED_CATALOG.read_text(encoding="utf-8"))
        self.portrait = "https://images.example.org/chaos-boss.png"
        self.write_fixture(
            "redemption-code.wiki",
            "{{Redemption Code Row|CHAOS123|A|{{Item List|Polychrome*60}}|2026-11-25|2026-12-10 12:00:00}}\n",
        )
        self.write_fixture(
            "deadly-assault-rotations.json",
            json.dumps({"query": {"categorymembers": [{"title": "Deadly Assault/2026-11-20"}]}}),
        )
        self.write_fixture(
            "deadly-assault-2026-11-20.wiki",
            (
                "{{Event Infobox|time_start=2026-11-20 04:00:00|time_end=2026-12-02 03:59:59|time_end_offset=UTC+8}}\n"
                "{{Deadly Assault Stage|enemy=[[Chaos Boss|Chaos Proxy]]|enemylv=70|weakness=Fire, Ice}}\n"
            ),
        )
        self.write_fixture("boss-Chaos%20Boss.wiki", "{{Enemy Infobox|image=[[File:Chaos Boss.png]]}}")
        self.write_fixture(
            "imageinfo-Chaos%20Boss.png.json",
            json.dumps({"query": {"pages": {"1": {"imageinfo": [{"url": self.portrait}]}}}}),
        )

    def write_fixture(self, name: str, text: str):
        (self.fixtures / name).write_text(text, encoding="utf-8")

    def test_retries_429_500_503_timeout_and_midstream_incomplete_read(self):
        sleeps: list[float] = []
        attempts = {"count": 0}

        def chaos_urlopen(request, timeout):
            attempts["count"] += 1
            if attempts["count"] == 1:
                raise HTTPError(request.full_url, 429, "Too Many Requests", {"Retry-After": "999"}, io.BytesIO())
            if attempts["count"] == 2:
                raise HTTPError(request.full_url, 500, "Internal Server Error", {"Retry-After": "Wed, 21 Oct 2026 07:28:00 GMT"}, io.BytesIO())
            if attempts["count"] == 3:
                return _FakeHTTPResponse(
                    b"",
                    url=request.full_url,
                    read_error=http.client.IncompleteRead(b'{"parse":', 128),
                )
            if attempts["count"] == 4:
                return _FakeHTTPResponse(
                    b"",
                    url=request.full_url,
                    read_error=TimeoutError("mid-body read timeout"),
                )
            return _FakeHTTPResponse(json.dumps({"parse": {"wikitext": {"*": "recovered"}}}).encode("utf-8"), url=request.full_url)

        with patch.object(CATALOG_MOD.urllib.request, "urlopen", side_effect=chaos_urlopen):
            wiki = CATALOG_MOD.Wiki(None, max_attempts=5, base_backoff=0.5, sleep=sleeps.append)
            payload = wiki.request(action="parse", page="Redemption Code")

        self.assertEqual(payload, {"parse": {"wikitext": {"*": "recovered"}}})
        self.assertEqual(attempts["count"], 5)
        # Attempt 1 capped Retry-After at MAX_RETRY_AFTER (10.0); attempt 2 non-numeric Retry-After -> 0.5 * 2^(2-1) = 1.0;
        # attempt 3 IncompleteRead -> 0.5 * 2^(3-1) = 2.0; attempt 4 read TimeoutError -> 0.5 * 2^(4-1) = 4.0.
        self.assertEqual(sleeps, [CATALOG_MOD.MAX_RETRY_AFTER, 1.0, 2.0, 4.0])

    def test_persistent_upstream_chaos_degrades_cleanly_without_crashing(self):
        cases = [
            ("http-429", lambda req, timeout: (_ for _ in ()).throw(HTTPError(req.full_url, 429, "Rate Limited", None, io.BytesIO()))),
            ("http-500", lambda req, timeout: (_ for _ in ()).throw(HTTPError(req.full_url, 500, "Internal Error", None, io.BytesIO()))),
            ("http-503", lambda req, timeout: (_ for _ in ()).throw(HTTPError(req.full_url, 503, "Unavailable", None, io.BytesIO()))),
            ("timeout", lambda req, timeout: (_ for _ in ()).throw(TimeoutError("timed out"))),
            ("url-error", lambda req, timeout: (_ for _ in ()).throw(URLError("dns error"))),
            ("incomplete-read", lambda req, timeout: _FakeHTTPResponse(b"", url=req.full_url, read_error=http.client.IncompleteRead(b"{", 50))),
            ("bad-status-line", lambda req, timeout: (_ for _ in ()).throw(http.client.BadStatusLine("garbage"))),
            ("truncated-html", lambda req, timeout: _FakeHTTPResponse(b"<html><body>503 Service", url=req.full_url)),
            ("truncated-json", lambda req, timeout: _FakeHTTPResponse(b'{"parse":{"wikitext":', url=req.full_url)),
            ("json-array", lambda req, timeout: _FakeHTTPResponse(b'["unexpected"]', url=req.full_url)),
            ("mediawiki-error", lambda req, timeout: _FakeHTTPResponse(b'{"error":{"code":"maxlag"}}', url=req.full_url)),
        ]
        now = CATALOG_MOD.iso_date(AT)
        for label, effect in cases:
            with self.subTest(case=label):
                def handler(request, timeout, fn=effect):
                    if request.get_method() == "HEAD":
                        return _FakeHTTPResponse(b"", url=request.full_url, content_type="image/png")
                    return fn(request, timeout)

                with patch.object(CATALOG_MOD.urllib.request, "urlopen", side_effect=handler):
                    wiki = CATALOG_MOD.Wiki(None, max_attempts=2, base_backoff=0.0, sleep=lambda _: None)
                    warnings: list[str] = []
                    health: dict = {}
                    result = CATALOG_MOD.build(self.base, self.base, wiki, now, warnings=warnings, health=health)

                self.assertEqual(result["codes"], sorted(
                    (row for row in self.base["codes"] if not row.get("expires") or CATALOG_MOD.iso_date(row["expires"]) > now),
                    key=lambda row: row["code"].casefold(),
                ))
                self.assertEqual(result["endgame"]["bosses"], self.base["endgame"]["bosses"])
                self.assertEqual(health["catalogCodes"]["status"], "degraded")
                self.assertTrue(health["catalogCodes"]["fallbackUsed"])
                self.assertEqual(health["catalogDeadlyAssault"]["status"], "degraded")
                self.assertTrue(health["catalogDeadlyAssault"]["fallbackUsed"])
                self.assertGreaterEqual(len(warnings), 2)

    def test_partial_boss_portrait_failures_fallback_and_skip_new_bosses(self):
        # 1. Existing boss HEAD returns 200 text/html (Cloudflare challenge) AND replacement Wiki lookup fails ->
        # must preserve existing valid portraitURL instead of crashing!
        existing_boss = self.base["endgame"]["bosses"][0]
        existing_name = existing_boss["name"]
        existing_url = existing_boss["portraitURL"]

        def challenge_on_existing_and_lookup_fails(request, timeout):
            if request.get_method() == "HEAD":
                if request.full_url == existing_url:
                    return _FakeHTTPResponse(b"<html>challenge</html>", url=request.full_url, content_type="text/html")
                return _FakeHTTPResponse(b"", url=request.full_url, content_type="image/png")
            raise HTTPError(request.full_url, 403, "Forbidden", None, io.BytesIO())

        with patch.object(CATALOG_MOD.urllib.request, "urlopen", side_effect=challenge_on_existing_and_lookup_fails):
            wiki = CATALOG_MOD.Wiki(self.fixtures, max_attempts=1, base_backoff=0.0, sleep=lambda _: None)
            live_wiki = CATALOG_MOD.Wiki(None, max_attempts=1, base_backoff=0.0, sleep=lambda _: None)
            wiki.verify_portrait = live_wiki.verify_portrait
            orig_article = wiki.article

            def article_with_lookup_failure(title, fixture):
                if title == existing_name:
                    return live_wiki.article(title, fixture)
                return orig_article(title, fixture)

            wiki.article = article_with_lookup_failure
            warnings: list[str] = []
            health: dict = {}
            result = CATALOG_MOD.build(self.base, self.base, wiki, CATALOG_MOD.iso_date(AT), warnings=warnings, health=health)

        bosses = {b["name"]: b for b in result["endgame"]["bosses"]}
        self.assertEqual(bosses[existing_name]["portraitURL"], existing_url)
        self.assertEqual(bosses["Chaos Boss"]["portraitURL"], self.portrait)
        self.assertEqual(health["catalogPortraits"]["status"], "degraded")
        self.assertTrue(any(existing_name in w for w in warnings))

    def test_malformed_imageinfo_degrades_gracefully_for_dead_link_and_new_boss(self):
        # Malformed imageinfo structures (non-dict page, null imageinfo, non-dict info) should raise WikiResponseError
        # so dead-link existing bosses preserve their previous URL and new active bosses are cleanly skipped.
        self.write_fixture(
            "deadly-assault-2026-11-20.wiki",
            (
                "{{Event Infobox|time_start=2026-11-20 04:00:00|time_end=2026-12-02 03:59:59|time_end_offset=UTC+8}}\n"
                "{{Deadly Assault Stage|enemy=[[Chaos Boss]]|enemylv=70|weakness=Fire}}\n"
                "{{Deadly Assault Stage|enemy=[[Broken Info Boss]]|enemylv=70|weakness=Ice}}\n"
            ),
        )
        self.write_fixture("boss-Broken%20Info%20Boss.wiki", "{{Enemy Infobox|image=[[File:Broken Info.png]]}}")
        dead_boss_name = self.base["endgame"]["bosses"][0]["name"]
        dead_boss_url = self.base["endgame"]["bosses"][0]["portraitURL"]
        self.write_fixture(f"boss-{CATALOG_MOD.quote(dead_boss_name, safe='')}.wiki", "{{Enemy Infobox|image=[[File:Broken Info.png]]}}")

        def head_404_on_dead_boss(request, timeout):
            if request.full_url == dead_boss_url:
                raise HTTPError(dead_boss_url, 404, "Not Found", None, io.BytesIO())
            return _FakeHTTPResponse(b"", url=request.full_url, content_type="image/png")

        for label, bad_payload in [
            ("null-imageinfo", {"query": {"pages": {"1": {"imageinfo": None}}}}),
            ("non-dict-page", {"query": {"pages": {"1": "not-an-object"}}}),
            ("non-dict-info-item", {"query": {"pages": {"1": {"imageinfo": ["bad"]}}}}),
            ("missing-url-key", {"query": {"pages": {"1": {"imageinfo": [{"size": 42}]}}}}),
        ]:
            with self.subTest(case=label):
                self.write_fixture("imageinfo-Broken%20Info.png.json", json.dumps(bad_payload))
                with patch.object(CATALOG_MOD.urllib.request, "urlopen", side_effect=head_404_on_dead_boss):
                    wiki = CATALOG_MOD.Wiki(self.fixtures)
                    wiki.verify_portrait = CATALOG_MOD.Wiki(None, max_attempts=1, base_backoff=0.0, sleep=lambda _: None).verify_portrait
                    warnings: list[str] = []
                    health: dict = {}
                    result = CATALOG_MOD.build(self.base, self.base, wiki, CATALOG_MOD.iso_date(AT), warnings=warnings, health=health)
                bosses = {b["name"]: b for b in result["endgame"]["bosses"]}
                self.assertIn("Chaos Boss", bosses)
                self.assertNotIn("Broken Info Boss", bosses)
                self.assertEqual(bosses[dead_boss_name]["portraitURL"], dead_boss_url)
                self.assertEqual(health["catalogPortraits"]["status"], "degraded")

    def test_portrait_url_rejects_malformed_ipv6_and_out_of_range_ports_without_crashing(self):
        for bad in (
            "https://[::1/boss.png",
            "https://example.org:99999/boss.png",
            "https://example.org:abc/boss.png",
            "http://example.org/boss.png",
            "https://user@example.org/boss.png",
            "https://example.org/",
            "https://example.org/boss with space.png",
            "",
            None,
        ):
            with self.subTest(url=bad):
                self.assertFalse(CATALOG_MOD.portrait_url(bad))
        self.assertTrue(CATALOG_MOD.portrait_url("https://images.example.org/boss.png"))

    def test_redemption_code_duplicate_case_expired_cn_future_and_partial_malformed_edges(self):
        previous = copy.deepcopy(self.base)
        previous["codes"] = [
            {
                "code": "KEEPME",
                "firstSeen": "2026-11-10T00:00:00Z",
                "expires": "2026-12-20T00:00:00Z",
                "regions": ["prod_gf_us"],
                "rewards": ["Denny ×10,000"],
                "source": CATALOG_MOD.CODE_SOURCE,
            },
            {
                "code": "EXPIREDPRIOR",
                "firstSeen": "2026-11-01T00:00:00Z",
                "expires": "2026-11-28T11:00:00Z",  # exact boundary == AT -> expired
                "regions": ["prod_gf_us"],
                "rewards": ["Denny ×5,000"],
                "source": CATALOG_MOD.CODE_SOURCE,
            },
            {
                "code": "RETIREDEXPLICIT",
                "firstSeen": "2026-11-01T00:00:00Z",
                "regions": ["prod_gf_us"],
                "rewards": ["Denny ×5,000"],
                "source": CATALOG_MOD.CODE_SOURCE,
            },
        ]
        self.write_fixture(
            "redemption-code.wiki",
            (
                # Duplicate case variants merging earliest firstSeen, earliest expires, union regions, deduped rewards
                "{{Redemption Code Row|mixCase99|NA|{{Item List|Polychrome*60;Denny*1,000}}|2026-11-27|2026-12-15 12:00:00}}\n"
                "{{Redemption Code Row|MIXCASE99|EU|{{Item List|Polychrome*60;Boopon*1}}|2026-11-25|2026-12-12 00:00:00}}\n"
                "{{Redemption Code Row|MixCase99|SAR|{{Item List|Polychrome*60}}|2026-11-26|indef}}\n"
                # Global 'G' server expands to all 4 regions
                "{{Redemption Code Row|GLOBALG1|G|{{Item List|Denny*999}}|2026-11-20|indef}}\n"
                # CN lowercase ignored without triggering incomplete
                "{{Redemption Code Row|CNONLY99|cn|{{Item List|Denny*1}}|2026-11-20|indef}}\n"
                # notacode ignored
                "{{Redemption Code Row|FAKECODE|notacode=1|A|{{Item List|Denny*1}}|2026-11-20|indef}}\n"
                # Future firstSeen skipped
                "{{Redemption Code Row|FUTURE99|A|{{Item List|Denny*1}}|2026-12-01|indef}}\n"
                # Exact expiry == now retired even with 'unknown' in wiki (inherits prior expires)
                "{{Redemption Code Row|expiredprior|NA|{{Item List|Denny*5,000}}|2026-11-01|unknown}}\n"
                # Explicit exp retires prior even when another row is malformed
                "{{Redemption Code Row|RETIREDEXPLICIT|NA|{{Item List|Denny*5,000}}|2026-11-01|exp}}\n"
                # Malformed row triggers incomplete -> preserves KEEPME but NOT EXPIREDPRIOR or RETIREDEXPLICIT
                "{{Redemption Code Row|BROKEN1|BADREGION|{{Item List|Denny*1}}|2026-11-20|indef}}\n"
                # Unclosed truncated template row
                "{{Redemption Code Row|TRUNCATED|A|{{Item List|Denny*1}}|2026-11-20|indef\n"
            ),
        )
        warnings: list[str] = []
        health: dict = {}
        result = CATALOG_MOD.build(
            self.base, previous, CATALOG_MOD.Wiki(self.fixtures), CATALOG_MOD.iso_date(AT),
            warnings=warnings, health=health,
        )
        by_code = {row["code"]: row for row in result["codes"]}
        self.assertEqual(set(by_code), {"GLOBALG1", "KEEPME", "MIXCASE99"})
        self.assertEqual(by_code["MIXCASE99"]["firstSeen"], "2026-11-25T00:00:00Z")
        self.assertEqual(by_code["MIXCASE99"]["expires"], "2026-12-12T00:00:00Z")
        self.assertEqual(by_code["MIXCASE99"]["regions"], ["prod_gf_eu", "prod_gf_sg", "prod_gf_us"])
        self.assertEqual(by_code["MIXCASE99"]["rewards"], ["Polychrome ×60", "Denny ×1,000", "Boopon ×1"])
        self.assertEqual(by_code["GLOBALG1"]["regions"], sorted(CATALOG_MOD.REGIONS.values()))
        self.assertEqual(health["catalogCodes"]["status"], "degraded")
        self.assertTrue(health["catalogCodes"]["fallbackUsed"])

    def test_broken_utc_offsets_and_cycle_failover(self):
        # Direct event_time broken offset rejection
        base_box = {"time_start": "2026-11-20 04:00:00"}
        for bad_offset in ("UTC+15", "UTC-15", "UTC+14:01", "UTC+8:60", "PST", "+08:00", "UTC+abc", "GMT 8"):
            with self.subTest(offset=bad_offset):
                with self.assertRaises(ValueError):
                    CATALOG_MOD.event_time({**base_box, "time_start_offset": bad_offset}, "time_start", 8)

        # Valid offsets including half-hour & extreme valid UTC+14:00
        self.assertEqual(
            CATALOG_MOD.timestamp(CATALOG_MOD.event_time({**base_box, "time_start_offset": "UTC+5:30"}, "time_start", 8)),
            "2026-11-19T22:30:00Z",
        )
        self.assertEqual(
            CATALOG_MOD.timestamp(CATALOG_MOD.event_time({**base_box, "time_start_offset": "GMT"}, "time_start", 8)),
            "2026-11-20T04:00:00Z",
        )

        # Broken wiki_date strings rejected
        for bad_date in ("2026-12-10 12:00:00 UTC+8", "2026-12-10 12:00:00+25:00", "2026-02-30", "not-a-date"):
            with self.subTest(wiki_date=bad_date):
                with self.assertRaises(ValueError):
                    CATALOG_MOD.wiki_date(bad_date)

        # Cycle 1 has broken UTC offset -> active_bosses logs warning and fails over cleanly to cycle 2!
        self.write_fixture(
            "deadly-assault-rotations.json",
            json.dumps({"query": {"categorymembers": [
                {"title": "Deadly Assault/2026-11-27"},
                {"title": "Deadly Assault/2026-11-20"},
            ]}}),
        )
        self.write_fixture(
            "deadly-assault-2026-11-27.wiki",
            "{{Event Infobox|time_start=2026-11-27 04:00:00|time_start_offset=UTC+99|time_end=2026-12-11 03:59:59}}\n",
        )
        warnings: list[str] = []
        health: dict = {}
        result = CATALOG_MOD.build(
            self.base, self.base, CATALOG_MOD.Wiki(self.fixtures), CATALOG_MOD.iso_date(AT),
            warnings=warnings, health=health,
        )
        self.assertIn("Chaos Boss", {b["name"] for b in result["endgame"]["bosses"]})
        self.assertEqual(health["catalogDeadlyAssault"]["status"], "degraded")
        self.assertFalse(health["catalogDeadlyAssault"]["fallbackUsed"])
        self.assertTrue(any("UTC+99" in w for w in warnings))

    def test_corrupt_previous_and_atomic_replace_error_preserve_existing_output(self):
        sentinel = '{"sentinel": "intact"}\n'
        self.output.write_text(sentinel, encoding="utf-8")

        # Corrupt/truncated previous catalog leaves output untouched and exits non-zero
        corrupt_prev = self.root / "corrupt-previous.json"
        for bad in ('{"schemaVersion": 1, "agents": [', "", "null", "[]"):
            with self.subTest(previous=bad[:20]):
                corrupt_prev.write_text(bad, encoding="utf-8")
                proc = subprocess.run(
                    [
                        sys.executable, str(BUILD_CATALOG_SCRIPT),
                        "--offline-fixtures", str(self.fixtures),
                        "--previous", str(corrupt_prev),
                        "--output", str(self.output),
                        "--at", AT,
                    ],
                    capture_output=True, text=True,
                )
                self.assertNotEqual(proc.returncode, 0)
                self.assertEqual(self.output.read_text(encoding="utf-8"), sentinel)

        # Simulated os/Path.replace failure cleans up temp file and keeps existing output intact
        atomic_dir = self.root / "atomic-replace-fail"
        atomic_dir.mkdir()
        target = atomic_dir / "catalog-v1.json"
        target.write_text(sentinel, encoding="utf-8")
        with patch.object(Path, "replace", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                CATALOG_MOD.write_json_atomic(target, {"updated": True})
        self.assertEqual(target.read_text(encoding="utf-8"), sentinel)
        self.assertEqual([p.name for p in atomic_dir.iterdir()], ["catalog-v1.json"])

        # Clock skew: --at earlier than previous generatedAt never regresses generatedAt
        result = CATALOG_MOD.build(
            self.base, self.base, CATALOG_MOD.Wiki(self.fixtures), CATALOG_MOD.iso_date(AT_EARLIER),
        )
        self.assertGreaterEqual(
            CATALOG_MOD.iso_date(result["generatedAt"]),
            CATALOG_MOD.iso_date(self.base["generatedAt"]),
        )


# ---------------------------------------------------------------------------
# 2. scripts/build_ota_artifacts.py chaos & failover tests
# ---------------------------------------------------------------------------


class BuildOTAArtifactsChaosFailoverTests(unittest.TestCase):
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
        self.bundled_enka = OTA_MOD.load_bundled_enka_tables(BUNDLED_ENKA)

    def _seed_previous(self):
        artifacts, _, _ = OTA_MOD.build_all(
            self.catalog,
            output_dir=self.previous_dir,
            offline_fixtures=self.fixtures,
            now=OTA_MOD.iso_date(AT),
        )
        return artifacts

    def test_fetcher_retries_incomplete_read_and_midbody_timeout(self):
        sleeps: list[float] = []
        calls = {"n": 0}

        def flaky(request, timeout):
            calls["n"] += 1
            if calls["n"] == 1:
                return _FakeHTTPResponse(
                    b"", url=request.full_url,
                    read_error=http.client.IncompleteRead(b'{"partial":', 64),
                )
            if calls["n"] == 2:
                return _FakeHTTPResponse(
                    b"", url=request.full_url,
                    read_error=TimeoutError("read stalled"),
                )
            return _FakeHTTPResponse(b'{"recovered": true}', url=request.full_url)

        with patch.object(OTA_MOD.urllib.request, "urlopen", side_effect=flaky):
            fetcher = OTA_MOD.Fetcher(None, max_attempts=3, base_backoff=0.25, sleep=sleeps.append)
            data = fetcher.fetch_json("https://example.org/feed.json", ("feed.json",))

        self.assertEqual(data, {"recovered": True})
        self.assertEqual(calls["n"], 3)
        self.assertEqual(sleeps, [0.25, 0.5])

    def test_multi_source_failover_primary_to_secondary_and_total_outage_fallback(self):
        # 1. Fixture secondary fallback (primary filename absent -> secondary filename succeeds)
        alt_fixtures = self.root / "alt-fixtures"
        alt_fixtures.mkdir()
        shutil.copy(BUNDLED_EVENTS, alt_fixtures / "events.json")
        shutil.copy(BUNDLED_BANNERS, alt_fixtures / "banners.json")
        for path in BUNDLED_ENKA.glob("*.json"):
            shutil.copy(path, alt_fixtures / path.name)

        artifacts, _, warnings = OTA_MOD.build_all(
            self.catalog,
            output_dir=self.output_dir,
            offline_fixtures=alt_fixtures,
            now=OTA_MOD.iso_date(AT),
        )
        self.assertEqual(warnings, [])
        self.assertEqual(artifacts["status-v1.json"]["upstreamHealth"]["events"]["status"], "ok")
        self.assertEqual(artifacts["status-v1.json"]["upstreamHealth"]["banners"]["status"], "ok")
        self.assertEqual(artifacts["status-v1.json"]["upstreamHealth"]["enka"]["status"], "ok")

        # 2. Enka dual-origin failover: API-docs host fails (IncompleteRead/503), py-assets host succeeds!
        prev = self._seed_previous()
        updated_weapon_level = copy.deepcopy(self.bundled_enka["weapon_level"])
        updated_weapon_level["Items"].append({"Rarity": 4, "Level": 99, "EnhanceRate": 12345})

        def partial_origin_urlopen(request, timeout):
            url = request.full_url
            if url.startswith(OTA_MOD.ENKA_API_DOCS_BASE):
                return _FakeHTTPResponse(b"", url=url, read_error=http.client.IncompleteRead(b"{", 10))
            if url.endswith("weapon_level.json"):
                return _FakeHTTPResponse(json.dumps(updated_weapon_level).encode("utf-8"), url=url)
            name = url.rsplit("/", 1)[-1]
            return _FakeHTTPResponse((BUNDLED_ENKA / name).read_bytes(), url=url)

        with patch.object(OTA_MOD.urllib.request, "urlopen", side_effect=partial_origin_urlopen):
            fetcher = OTA_MOD.Fetcher(None, max_attempts=2, base_backoff=0.0, sleep=lambda _: None)
            enka_doc, enka_health = OTA_MOD.build_enka(
                fetcher, self.bundled_enka, prev["enka-v1.json"], OTA_MOD.iso_date(AT_LATER),
            )
        self.assertEqual(enka_health["status"], "degraded")
        self.assertTrue(enka_health["fallbackUsed"])
        self.assertEqual(enka_doc["tables"]["avatars"], prev["enka-v1.json"]["tables"]["avatars"])
        self.assertTrue(any(row["Level"] == 99 for row in enka_doc["tables"]["weapon_level"]["Items"]))
        self.assertEqual(enka_doc["generatedAt"], AT_LATER)

        # 3. Total upstream blackout WITH previous -> preserves previous snapshots & monotonic timestamps/schemaVersion
        def total_blackout(request, timeout):
            if "starrailassistant" in request.full_url:
                raise HTTPError(request.full_url, 503, "Service Unavailable", None, io.BytesIO())
            if "fandom.com" in request.full_url:
                return _FakeHTTPResponse(b"", url=request.full_url, read_error=http.client.IncompleteRead(b"<!DOC", 99))
            raise TimeoutError("all upstream hosts timed out")

        with patch.object(OTA_MOD.urllib.request, "urlopen", side_effect=total_blackout):
            blackout_fetcher = OTA_MOD.Fetcher(None, max_attempts=2, base_backoff=0.0, sleep=lambda _: None)
            out_prev = self.root / "out-blackout-prev"
            arts_prev, _, warns_prev = OTA_MOD.build_all(
                self.catalog,
                output_dir=out_prev,
                previous_dir=self.previous_dir,
                fetcher=blackout_fetcher,
                now=OTA_MOD.iso_date(AT_LATER),
            )
        for key in ("events-v1.json", "banners-v1.json", "enka-v1.json", "art-manifest-v1.json"):
            self.assertEqual(arts_prev[key]["schemaVersion"], 1)
            self.assertEqual(arts_prev[key], prev[key])
        self.assertEqual(arts_prev["status-v1.json"]["upstreamHealth"]["events"]["status"], "degraded")
        self.assertEqual(arts_prev["status-v1.json"]["upstreamHealth"]["banners"]["status"], "degraded")
        self.assertEqual(arts_prev["status-v1.json"]["upstreamHealth"]["enka"]["status"], "degraded")
        self.assertGreaterEqual(len(warns_prev), 3)

        # 4. Total upstream blackout WITHOUT previous (cold start) -> falls back to bundled seeds cleanly!
        with patch.object(OTA_MOD.urllib.request, "urlopen", side_effect=total_blackout):
            cold_fetcher = OTA_MOD.Fetcher(None, max_attempts=2, base_backoff=0.0, sleep=lambda _: None)
            out_cold = self.root / "out-blackout-cold"
            arts_cold, _, _ = OTA_MOD.build_all(
                self.catalog,
                output_dir=out_cold,
                previous_dir=None,
                fetcher=cold_fetcher,
                now=OTA_MOD.iso_date(AT_LATER),
            )
        for name, doc in arts_cold.items():
            self.assertEqual(doc["schemaVersion"], 1)
            self.assertEqual(doc["generatedAt"], AT_LATER)
            self.assertTrue((out_cold / name).is_file())

        # 5. Clock skew monotonicity: now < previous["generatedAt"] never moves generatedAt backwards
        future_prev = copy.deepcopy(prev["events-v1.json"])
        future_prev["generatedAt"] = "2027-06-01T00:00:00Z"
        newer_events = {**self.bundled_events, "version": "3.5", "versionName": "Future Patch"}
        (self.fixtures / "events-zzz-en-US.json").write_text(json.dumps(newer_events), encoding="utf-8")
        skew_doc, skew_health = OTA_MOD.build_events(
            OTA_MOD.Fetcher(self.fixtures), self.bundled_events, future_prev, OTA_MOD.iso_date(AT),
        )
        self.assertEqual(skew_health["status"], "ok")
        self.assertEqual(skew_doc["generatedAt"], "2027-06-01T00:00:00Z")

    def test_valid_https_url_and_events_malformed_ipv6_cover_do_not_crash(self):
        for bad in (
            "https://[::1/cover.png",
            "https://example.org:99999/cover.png",
            "https://example.org:abc/cover.png",
            "https://example.org/../secret.png",
            "http://example.org/cover.png",
            "https://user@example.org/cover.png",
        ):
            with self.subTest(url=bad):
                self.assertFalse(OTA_MOD.valid_https_url(bad))

        # Malformed IPv6 cover URL on one activity should be stripped with warning, not abort events normalization!
        raw = copy.deepcopy(self.bundled_events)
        raw["cover"] = "https://[::1/broken-version-cover.png"
        raw["activities"][0]["cover"] = "https://[::1/broken-activity-cover.png"
        warnings: list[str] = []
        normalized = OTA_MOD.normalize_events_payload(raw, warnings=warnings)
        self.assertIsNone(normalized["cover"])
        self.assertIsNone(next(a for a in normalized["activities"] if a["name"] == raw["activities"][0]["name"].strip())["cover"])
        self.assertEqual(len(warnings), 2)

    def test_corrupt_or_truncated_previous_and_auxiliary_inputs_fail_closed_without_writing_output(self):
        self._seed_previous()
        # Seed pre-existing output files to ensure nothing is overwritten or half-written on failure
        self.output_dir.mkdir(parents=True, exist_ok=True)
        sentinel_files = ("events-v1.json", "banners-v1.json", "enka-v1.json", "art-manifest-v1.json", "status-v1.json")
        for name in sentinel_files:
            (self.output_dir / name).write_text(f'{{"sentinel": "{name}"}}\n', encoding="utf-8")

        for target_file in sentinel_files:
            for label, payload in [
                ("truncated", '{"schemaVersion": 1, "generatedAt":'),
                ("empty", ""),
                ("json-null", "null"),
                ("json-array", "[]"),
                ("wrong-schema", json.dumps({"schemaVersion": 99, "generatedAt": AT})),
            ]:
                with self.subTest(file=target_file, case=label):
                    out_case = self.root / f"out-{target_file}-{label}"
                    out_case.mkdir(parents=True, exist_ok=True)
                    for name in sentinel_files:
                        (out_case / name).write_text(f'{{"sentinel": "{name}"}}\n', encoding="utf-8")
                    bad_prev = self.root / f"bad-prev-{target_file}-{label}"
                    shutil.copytree(self.previous_dir, bad_prev)
                    (bad_prev / target_file).write_text(payload, encoding="utf-8")
                    proc = subprocess.run(
                        [
                            sys.executable, str(BUILD_OTA_SCRIPT),
                            "--catalog", str(BUNDLED_CATALOG),
                            "--output-dir", str(out_case),
                            "--previous-dir", str(bad_prev),
                            "--offline-fixtures", str(self.fixtures),
                            "--at", AT_LATER,
                        ],
                        capture_output=True, text=True,
                    )
                    self.assertNotEqual(proc.returncode, 0, f"expected failure for {target_file} ({label})")
                    for name in sentinel_files:
                        self.assertEqual(
                            (out_case / name).read_text(encoding="utf-8"),
                            f'{{"sentinel": "{name}"}}\n',
                        )

        # Non-object JSON in --catalog, --catalog-health, or --art-overrides must fail cleanly (exit 1, no AttributeError traceback)
        for flag, bad_json in [
            ("--catalog", "[]"),
            ("--catalog", "null"),
            ("--catalog-health", "[]"),
            ("--catalog-health", '{"health": ["bad"]}'),
            ("--art-overrides", "[]"),
            ("--art-overrides", "false"),
        ]:
            with self.subTest(flag=flag, bad_json=bad_json):
                bad_path = self.root / "bad-aux.json"
                bad_path.write_text(bad_json, encoding="utf-8")
                args = [
                    sys.executable, str(BUILD_OTA_SCRIPT),
                    "--output-dir", str(self.output_dir),
                    "--offline-fixtures", str(self.fixtures),
                    "--at", AT,
                ]
                if flag != "--catalog":
                    args.extend(["--catalog", str(BUNDLED_CATALOG)])
                args.extend([flag, str(bad_path)])
                proc = subprocess.run(args, capture_output=True, text=True)
                self.assertEqual(proc.returncode, 1)
                self.assertNotIn("Traceback", proc.stderr)
                self.assertIn("ota-artifacts:", proc.stderr)

    def test_malformed_enka_tables_missing_keys_and_unexpected_types_degrade_safely(self):
        prev = self._seed_previous()
        sample_avatar = copy.deepcopy(next(iter(self.bundled_enka["avatars"].values())))
        sample_weapon = copy.deepcopy(next(iter(self.bundled_enka["weapons"].values())))

        invalid_tables = [
            ("avatars", []),
            ("avatars", {}),
            ("avatars", {"not-numeric": sample_avatar}),
            ("avatars", {"1011": {**sample_avatar, "BaseProps": {"11101": True}}}),  # bool is not valid int
            ("avatars", {"1011": {**sample_avatar, "GrowthProps": {"11101": OTA_MOD.ENKA_LARGEST_GROWTH + 1}}}),
            ("avatars", {"1011": {**sample_avatar, "PromotionProps": []}}),
            ("avatars", {"1011": {**sample_avatar, "ElementTypes": [123]}}),
            ("weapons", {"12001": {**sample_weapon, "Rarity": True}}),
            ("weapons", {"12001": {**sample_weapon, "MainStat": {"PropertyId": "101", "PropertyValue": 50}}}),
            ("weapons", {"12001": {**sample_weapon, "Rarity": 99}}),
            ("equipments", {"Items": {}, "Suits": {"1": {"Name": "X", "SetBonusProps": {}}}}),
            ("equipments", {"Items": {"1": {"Rarity": 4, "SuitId": 1}}, "Suits": {"1": {"Name": "X", "SetBonusProps": {}, "Icon": 123}}}),
            ("locs", {"en": {}}),
            ("locs", {"ja": {"HpMax": "HP"}}),
            ("property", {"101": {"Name": 123}}),
            ("weapon_level", {"Items": [{"Rarity": 4, "Level": True, "EnhanceRate": 100}]}),
            ("equipment_level", {"Items": [{"Rarity": 99, "Level": 1, "EnhanceRate": 100}]}),
            ("weapon_star", {"Items": [{"Rarity": 4, "BreakLevel": 1, "StarRate": "100", "RandRate": 0}]}),
        ]
        for table_name, bad_payload in invalid_tables:
            with self.subTest(table=table_name, payload=str(bad_payload)[:60]):
                if table_name == "locs":
                    with self.assertRaises(ValueError):
                        norm = OTA_MOD.normalize_enka_table(table_name, bad_payload)
                        OTA_MOD.validate_enka_table(table_name, norm)
                else:
                    with self.assertRaises(ValueError):
                        OTA_MOD.validate_enka_table(table_name, bad_payload)

        # In build_enka, corrupting weapons.json + weapon_star.json degrades only those two tables
        (self.fixtures / "enka/weapons.json").write_text('{"12001": {"Rarity": true}}', encoding="utf-8")
        (self.fixtures / "enka/weapon_star.json").write_text('{"Items": "wrong-type"}', encoding="utf-8")
        doc, health = OTA_MOD.build_enka(
            OTA_MOD.Fetcher(self.fixtures), self.bundled_enka, prev["enka-v1.json"], OTA_MOD.iso_date(AT_LATER),
        )
        self.assertEqual(health["status"], "degraded")
        self.assertIn("weapons", health["detail"])
        self.assertIn("weapon_star", health["detail"])
        self.assertEqual(doc["tables"]["weapons"], prev["enka-v1.json"]["tables"]["weapons"])
        self.assertEqual(doc["tables"]["weapon_star"], prev["enka-v1.json"]["tables"]["weapon_star"])

        # Path traversal in Enka UI icon path is blocked in art manifest generation
        self.assertIsNone(OTA_MOD._enka_ui_url("/ui/zzz/../../../etc/passwd"))
        self.assertIsNone(OTA_MOD._enka_ui_url("https://evil.org/ui/zzz/Icon.png"))

    def test_art_manifest_deterministic_hashing_and_end_to_end_sha256_integrity(self):
        # Reverse order of every input collection -> art-manifest-v1.json bytes and SHA-256 must match!
        now = OTA_MOD.iso_date(AT)
        enka_doc = {
            "schemaVersion": 1,
            "generatedAt": AT,
            "sources": {"enkaApiDocs": OTA_MOD.ENKA_API_DOCS_BASE, "enkaPyAssets": OTA_MOD.ENKA_PY_ASSETS_BASE},
            "tables": self.bundled_enka,
        }
        art_a = OTA_MOD.build_art_manifest(self.catalog, self.bundled_codex_art, enka_doc, None, now)

        shuffled_catalog = copy.deepcopy(self.catalog)
        for key in ("agents", "wEngines", "bangboos", "discSets"):
            shuffled_catalog[key] = list(reversed(shuffled_catalog[key]))
        shuffled_catalog["endgame"]["bosses"] = list(reversed(shuffled_catalog["endgame"]["bosses"]))
        for boss in shuffled_catalog["endgame"]["bosses"]:
            if "aliases" in boss:
                boss["aliases"] = list(reversed(boss["aliases"]))
        shuffled_codex = {
            section: dict(reversed(list(entries.items())))
            for section, entries in reversed(list(self.bundled_codex_art.items()))
        }
        shuffled_enka = copy.deepcopy(enka_doc)
        shuffled_enka["tables"]["avatars"] = dict(reversed(list(shuffled_enka["tables"]["avatars"].items())))
        shuffled_enka["tables"]["weapons"] = dict(reversed(list(shuffled_enka["tables"]["weapons"].items())))
        shuffled_enka["tables"]["equipments"]["Suits"] = dict(
            reversed(list(shuffled_enka["tables"]["equipments"]["Suits"].items()))
        )

        art_b = OTA_MOD.build_art_manifest(shuffled_catalog, shuffled_codex, shuffled_enka, None, now)
        self.assertEqual(OTA_MOD.canonical_json(art_a), OTA_MOD.canonical_json(art_b))
        self.assertEqual(OTA_MOD.sha256_payload(art_a), OTA_MOD.sha256_payload(art_b))

        # End-to-end SHA-256 verification including catalog-v1.json written by build-catalog.py
        catalog_path = self.root / "catalog-v1.json"
        CATALOG_MOD.write_json_atomic(catalog_path, self.catalog)
        catalog_loaded = OTA_MOD.read_json(catalog_path)
        artifacts, _, _ = OTA_MOD.build_all(
            catalog_loaded,
            output_dir=self.output_dir,
            offline_fixtures=self.fixtures,
            now=now,
        )
        status = artifacts["status-v1.json"]
        self.assertEqual(
            status["artifacts"]["catalog"]["sha256"],
            hashlib.sha256(catalog_path.read_bytes()).hexdigest(),
        )
        for key, filename in (
            ("events", "events-v1.json"),
            ("banners", "banners-v1.json"),
            ("enka", "enka-v1.json"),
            ("artManifest", "art-manifest-v1.json"),
        ):
            raw_bytes = (self.output_dir / filename).read_bytes()
            self.assertNotIn(b"\r\n", raw_bytes)
            self.assertEqual(status["artifacts"][key]["sha256"], hashlib.sha256(raw_bytes).hexdigest())

    def test_atomic_writes_leave_no_half_written_banners_or_enka_on_replace_error(self):
        for filename in ("banners-v1.json", "enka-v1.json", "art-manifest-v1.json"):
            with self.subTest(artifact=filename):
                box = self.root / f"atomic-{filename}"
                box.mkdir()
                target = box / filename
                sentinel = f'{{"prior": "{filename}"}}\n'
                target.write_text(sentinel, encoding="utf-8")
                with patch.object(Path, "replace", side_effect=OSError("simulated I/O failure")):
                    with self.assertRaises(OSError):
                        OTA_MOD.write_json_atomic(target, {"schemaVersion": 1, "partial": True})
                self.assertEqual(target.read_text(encoding="utf-8"), sentinel)
                self.assertEqual([p.name for p in box.iterdir()], [filename])

    def test_skip_build_contract_preservation(self):
        for truthy in ("1", "true", "TRUE", "yes", " Yes "):
            with self.subTest(skip_build=truthy):
                cmd = TEST_CATALOG_MOD.swift_catalog_validation_command({"RIDU_SWIFT_TEST_SKIP_BUILD": truthy})
                self.assertIn("--skip-build", cmd)
                self.assertNotIn("-warnings-as-errors", cmd)
                self.assertEqual(cmd[:4], ["swift", "test", "--package-path", "Packages/StationCore"])
                self.assertEqual(cmd[-2:], ["--filter", "publishedCatalogDecodes"])

        for falsy in ("", "0", "false", "no", "off"):
            with self.subTest(skip_build=falsy):
                cmd = TEST_CATALOG_MOD.swift_catalog_validation_command({"RIDU_SWIFT_TEST_SKIP_BUILD": falsy})
                self.assertNotIn("--skip-build", cmd)
                self.assertIn("-warnings-as-errors", cmd)
                self.assertEqual(cmd[-2:], ["--filter", "publishedCatalogDecodes"])


# ---------------------------------------------------------------------------
# 3. scripts/audit-remote-assets.py chaos, SSRF & deduplication tests
# ---------------------------------------------------------------------------


class AuditRemoteAssetsChaosTests(unittest.TestCase):
    def test_ssrf_private_cgnat_ipv6_mapped_6to4_obfuscated_and_non_https_rejection(self):
        rejected = [
            # Private, loopback, link-local/metadata, unspecified, CGNAT IPv4
            ("https://127.0.0.1/a.png", "disallowed_host"),
            ("https://127.255.255.254/a.png", "disallowed_host"),
            ("https://10.0.0.1/a.png", "disallowed_host"),
            ("https://172.16.0.1/a.png", "disallowed_host"),
            ("https://192.168.0.1/a.png", "disallowed_host"),
            ("https://169.254.169.254/latest/meta-data/", "disallowed_host"),
            ("https://0.0.0.0/a.png", "disallowed_host"),
            (f"https://{ipaddress.IPv4Address(0x64400001)}/a.png", "disallowed_host"),
            (f"https://{ipaddress.IPv4Address(0x647FFFFE)}/a.png", "disallowed_host"),
            # IPv6 private, loopback, link-local with zone, IPv4-mapped, 6to4, NAT64, Teredo
            ("https://[::1]/a.png", "disallowed_host"),
            ("https://[::]/a.png", "disallowed_host"),
            ("https://[fc00::1]/a.png", "disallowed_host"),
            ("https://[fd12:3456::1]/a.png", "disallowed_host"),
            ("https://[fe80::1]/a.png", "disallowed_host"),
            ("https://[fe80::1%25eth0]/a.png", "disallowed_host"),
            ("https://[::ffff:127.0.0.1]/a.png", "disallowed_host"),
            ("https://[::ffff:10.0.0.1]/a.png", "disallowed_host"),
            ("https://[::ffff:169.254.169.254]/a.png", "disallowed_host"),
            (f"https://[{ipaddress.IPv6Address((0xFFFF << 32) | 0x64400001)}]/a.png", "disallowed_host"),
            ("https://[2002:7f00:0001::1]/a.png", "disallowed_host"),
            ("https://[2002:a9fe:a9fe::1]/a.png", "disallowed_host"),
            ("https://[64:ff9b::127.0.0.1]/a.png", "disallowed_host"),
            ("https://[2001:0000:4136:e378:8000:63bf:3fff:fdd2]/a.png", "disallowed_host"),
            # Obfuscated IPv4 forms (decimal, hex, octal, shorthand)
            ("https://2130706433/a.png", "disallowed_host"),
            ("https://0x7f000001/a.png", "disallowed_host"),
            ("https://0177.0.0.1/a.png", "disallowed_host"),
            ("https://127.1/a.png", "disallowed_host"),
            ("https://0x7f.0.0.1/a.png", "disallowed_host"),
            ("https://167772161/a.png", "disallowed_host"),
            # Disallowed domain names & trailing dot bypasses
            ("https://LOCALHOST./a.png", "disallowed_host"),
            ("https://sub.localhost/a.png", "disallowed_host"),
            ("https://api.internal/a.png", "disallowed_host"),
            ("https://app.paper.design./a.png", "disallowed_host"),
            # Non-HTTPS schemes & embedded credentials
            ("http://enka.network/a.png", "bad_scheme"),
            ("ftp://enka.network/a.png", "bad_scheme"),
            ("file:///etc/passwd", "bad_scheme"),
            ("gopher://127.0.0.1:6379/_INFO", "bad_scheme"),
            ("//enka.network/a.png", "bad_scheme"),
            ("data:image/png;base64,AAAA", "bad_scheme"),
            ("DATA:image/png;base64,AAAA", "bad_scheme"),
            ("https://user:pass@enka.network/a.png", "embedded_credentials"),
        ]
        for url, expected_code in rejected:
            with self.subTest(url=url):
                issues = AUDIT_MOD.validate_url_offline(url)
                codes = [code for code, _ in issues]
                self.assertIn(expected_code, codes, f"got issues={issues}")

        # Uppercase DATA: must also be extracted by extract_urls_from_json
        refs = AUDIT_MOD.extract_urls_from_json({"icon": "DATA:image/png;base64,AAAA"}, "t.json", "catalog")
        self.assertEqual(len(refs), 1)

    def test_malformed_urls_rejected_cleanly(self):
        malformed = [
            "https://[::1/a.png",
            "https://enka.network:99999/a.png",
            "https://enka.network:abc/a.png",
            "https://enka.network/a b.png",
            "https://enka.network/a\r\nb.png",
            "https://127.0.0.1\\foo.com/a.png",
            "https://127.0.0.1\\@enka.network/a.png",
        ]
        for url in malformed:
            with self.subTest(url=url):
                issues = AUDIT_MOD.validate_url_offline(url)
                codes = [code for code, _ in issues]
                self.assertIn("malformed_url", codes, f"got issues={issues}")

        # Missing host must also fail validation
        issues = AUDIT_MOD.validate_url_offline("https:///only-path.png")
        self.assertIn("disallowed_host", [code for code, _ in issues])

    def test_redirect_to_private_ip_and_unsafe_live_targets_are_rejected(self):
        # 1. default_http_probe must reject unsafe initial URLs WITHOUT ever calling urlopen
        for unsafe_url in (
            "https://127.0.0.1/secret.png",
            "https://169.254.169.254/latest/meta-data/",
            f"https://{ipaddress.IPv4Address(0x64400001)}/secret.png",
            "https://[::ffff:127.0.0.1]/secret.png",
            "http://enka.network/insecure.png",
        ):
            with self.subTest(initial_url=unsafe_url):
                with patch.object(AUDIT_MOD.urllib.request, "urlopen", side_effect=AssertionError("must not call network")):
                    probe = AUDIT_MOD.default_http_probe(unsafe_url, timeout=2.0)
                self.assertIsNone(probe.status)
                self.assertTrue(probe.error)

        # 2. SafeRedirectHandler blocks 301/302/307/308 redirects to private IPs, HTTP downgrade, or DNS-to-private-IP
        handler = AUDIT_MOD._SafeRedirectHandler()
        base_req = urllib.request.Request("https://cdn.ok.org/start.png", method="HEAD")
        for target in (
            "http://127.0.0.1/internal.png",
            "https://169.254.169.254/latest/meta-data/",
            "https://10.0.0.5/internal.png",
            f"https://{ipaddress.IPv4Address(0x64400001)}/cgnat.png",
            "https://[::1]/loopback.png",
            "https://[::ffff:127.0.0.1]/mapped.png",
            "http://cdn.ok.org/downgraded.png",
            "file:///etc/passwd",
        ):
            with self.subTest(redirect_target=target):
                with self.assertRaises(URLError):
                    handler.redirect_request(base_req, None, 302, "Found", {}, target)

        # DNS resolution to private IP on redirect target AND direct default_http_probe is blocked (100% mocked DNS)
        fake_dns = [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("169.254.169.254", 443))]
        with patch.object(AUDIT_MOD.socket, "getaddrinfo", return_value=fake_dns):
            with self.assertRaises(URLError):
                handler.redirect_request(base_req, None, 302, "Found", {}, "https://rebind.ok.org/art.png")
            with patch.object(AUDIT_MOD.urllib.request, "build_opener", side_effect=AssertionError("must not open socket")):
                dns_probe = AUDIT_MOD.default_http_probe("https://rebind.ok.org/art.png", timeout=2.0)
        self.assertIsNone(dns_probe.status)
        self.assertIn("disallowed_resolved_ip", dns_probe.error or "")

        # 3. default_http_probe rejects response whose final_url redirected to a private IP or HTTP
        def fake_redirected_urlopen(req, timeout=5.0):
            return _FakeHTTPResponse(
                b"\x89PNG\r\n\x1a\n",
                status=200,
                headers={"Content-Type": "image/png", "Content-Length": "8"},
                url="http://127.0.0.1/secret.png",
            )

        with patch.object(AUDIT_MOD.urllib.request, "urlopen", side_effect=fake_redirected_urlopen):
            probe = AUDIT_MOD.default_http_probe("https://cdn.ok.org/redirect.png", timeout=2.0)
        self.assertIsNone(probe.status)
        self.assertIn("unsafe", (probe.error or "").lower())

        # 3b. HEAD 200 (no Content-Length) followed by Range GET redirecting to private IP must NOT be masked by HEAD 200
        def head_ok_then_get_redirects_private(req, timeout=5.0):
            if req.get_method() == "HEAD":
                return _FakeHTTPResponse(b"", status=200, headers={"Content-Type": "image/png"}, url=req.full_url)
            return _FakeHTTPResponse(
                b"\x89PNG\r\n\x1a\n",
                status=206,
                headers={"Content-Type": "image/png", "Content-Range": "bytes 0-7/8"},
                url="http://127.0.0.1/secret.png",
            )

        with patch.object(AUDIT_MOD.urllib.request, "urlopen", side_effect=head_ok_then_get_redirects_private):
            probe = AUDIT_MOD.default_http_probe("https://cdn.ok.org/get-redirect.png", timeout=2.0)
        self.assertIsNone(probe.status)
        self.assertIn("unsafe_redirect", (probe.error or "").lower())

        # 4. classify_live_probe rejects a 200 image response if final_url is private or non-HTTPS
        for bad_final in (
            "http://127.0.0.1/pwn.png",
            "https://169.254.169.254/latest/meta-data/",
            "https://[::ffff:10.0.0.1]/pwn.png",
            "http://cdn.ok.org/downgraded.png",
        ):
            with self.subTest(final_url=bad_final):
                res = AUDIT_MOD.classify_live_probe(
                    "https://cdn.ok.org/redirect.png",
                    "image",
                    ["catalog:agents"],
                    ["catalog.json:a"],
                    AUDIT_MOD.ProbeResponse(
                        status=200,
                        content_type="image/png",
                        content_length=1024,
                        elapsed_seconds=0.1,
                        method="HEAD",
                        final_url=bad_final,
                    ),
                )
                self.assertEqual(res.severity, "error")
                self.assertTrue(any("unsafe_redirect" in i for i in res.issues), f"issues={res.issues}")

        # 5. default_http_probe catches http.client.BadStatusLine and IncompleteRead cleanly instead of crashing
        with patch.object(AUDIT_MOD.urllib.request, "urlopen", side_effect=http.client.BadStatusLine("corrupt")):
            probe = AUDIT_MOD.default_http_probe("https://cdn.ok.org/bad-status.png", timeout=2.0)
        self.assertIsNone(probe.status)
        self.assertTrue(probe.error)

        def head_405_then_incomplete_read(req, timeout=5.0):
            if req.get_method() == "HEAD":
                raise HTTPError(req.full_url, 405, "Method Not Allowed", {}, io.BytesIO())
            return _FakeHTTPResponse(
                b"",
                status=206,
                headers={"Content-Type": "image/png"},
                url=req.full_url,
                read_error=http.client.IncompleteRead(b"\x89PNG", 100),
            )

        with patch.object(AUDIT_MOD.urllib.request, "urlopen", side_effect=head_405_then_incomplete_read):
            probe = AUDIT_MOD.default_http_probe("https://cdn.ok.org/truncated.png", timeout=2.0)
        self.assertEqual(probe.status, 405)
        self.assertTrue(probe.error)

        # 6. audit_live refuses to invoke custom prober on SSRF/unsafe URLs
        probed_urls: list[str] = []
        refs = [
            AUDIT_MOD.AssetReference("https://127.0.0.1/secret.png", "catalog.json", "a", "catalog:agents", "image"),
            AUDIT_MOD.AssetReference("https://cdn.ok.org/good.png", "catalog.json", "b", "catalog:agents", "image"),
        ]

        def tracking_prober(url, _timeout):
            probed_urls.append(url)
            return AUDIT_MOD.ProbeResponse(status=200, content_type="image/png", content_length=100, elapsed_seconds=0.05, method="HEAD")

        live = AUDIT_MOD.audit_live(refs, prober=tracking_prober)
        self.assertEqual(probed_urls, ["https://cdn.ok.org/good.png"])
        self.assertEqual(live["error_count"], 1)
        self.assertEqual(live["ok_count"], 1)

    def test_duplicate_and_normalized_url_deduplication(self):
        payload = {
            "agents": [
                {"portrait": "https://ENKA.NETWORK/ui/zzz/Icon.png"},
                {"portrait": "https://enka.network/ui/zzz/Icon.png"},
                {"portrait": "https://enka.network:443/ui/zzz/Icon.png"},
                {"portrait": "https://enka.network./ui/zzz/Icon.png"},
                {"portrait": "https://enka.network/ui/zzz/Icon.png#cache"},
                # Case-sensitive path & distinct query/port must NOT collapse
                {"portrait": "https://enka.network/ui/zzz/icon.png"},
                {"portrait": "https://enka.network/ui/zzz/Icon.png?v=2"},
                {"portrait": "https://enka.network:8443/ui/zzz/Icon.png"},
                # Different scheme must remain distinct so HTTP violation is reported
                {"portrait": "http://enka.network/ui/zzz/Icon.png"},
            ]
        }
        refs = AUDIT_MOD.extract_urls_from_json(payload, "catalog.json", "catalog")
        self.assertEqual(len(refs), 9)

        offline = AUDIT_MOD.audit_offline(refs, [{"path": "catalog.json", "kind": "bundled", "url_references": 9}])
        self.assertEqual(offline["total_references"], 9)
        self.assertEqual(offline["unique_urls"], 5)
        self.assertEqual(offline["unique_hosts"], 1)
        self.assertEqual(len(offline["issues"]), 1)
        self.assertEqual(offline["issues"][0]["code"], "bad_scheme")

        # select_live_targets deduplicates normalized variants too
        valid_refs = [r for r in refs if r.url.startswith("https://")]
        targets = AUDIT_MOD.select_live_targets(valid_refs)
        self.assertEqual(len(targets), 4)
        self.assertIn("https://enka.network/ui/zzz/Icon.png", [t[0] for t in targets])

    def test_empty_and_corrupt_catalog_or_manifest_inputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            empty_obj = root / "empty-obj.json"
            empty_arr = root / "empty-arr.json"
            empty_obj.write_text("{}\n", encoding="utf-8")
            empty_arr.write_text("[]\n", encoding="utf-8")

            # Empty object & empty array succeed cleanly with 0 references and exit 0
            stdout = io.StringIO()
            with patch("sys.stdout", stdout):
                code = AUDIT_MOD.main(["--offline", "--input", str(empty_obj), "--ota-manifest", str(empty_arr), "--format", "json"])
            self.assertEqual(code, 0)
            parsed = json.loads(stdout.getvalue())
            self.assertEqual(parsed["offline"]["total_references"], 0)
            self.assertEqual(parsed["offline"]["unique_urls"], 0)
            self.assertEqual(parsed["offline"]["issues"], [])

            # Empty live audit also succeeds cleanly
            live = AUDIT_MOD.audit_live([])
            self.assertEqual(live["probed_urls"], 0)
            self.assertEqual(live["error_count"], 0)

            # Corrupt/truncated JSON, 0-byte file, invalid UTF-8, and missing file return exit 1 cleanly (no raw traceback)
            corrupt_json = root / "corrupt.json"
            corrupt_json.write_text('{"agents": [{"portrait": "https://enka.network/a.png"', encoding="utf-8")
            zero_bytes = root / "empty.json"
            zero_bytes.write_text("", encoding="utf-8")
            bad_utf8 = root / "binary.json"
            bad_utf8.write_bytes(b"\xff\xfe\x00\x01")
            missing = root / "does-not-exist.json"

            for bad_path in (corrupt_json, zero_bytes, bad_utf8, missing):
                with self.subTest(path=bad_path.name):
                    stderr = io.StringIO()
                    with patch("sys.stderr", stderr):
                        code = AUDIT_MOD.main(["--offline", "--input", str(bad_path)])
                    self.assertEqual(code, 1)
                    self.assertTrue(stderr.getvalue().strip())


if __name__ == "__main__":
    unittest.main()
