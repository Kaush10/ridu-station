#!/usr/bin/env python3
"""Unit tests for scripts/audit-remote-assets.py."""

from __future__ import annotations

import importlib.util
import io
import ipaddress
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

SCRIPT_PATH = Path(__file__).with_name("audit-remote-assets.py")
SPEC = importlib.util.spec_from_file_location("audit_remote_assets", SCRIPT_PATH)
assert SPEC and SPEC.loader
AUDIT = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = AUDIT
SPEC.loader.exec_module(AUDIT)


class AuditRemoteAssetsTests(unittest.TestCase):
    def test_extracts_and_categorizes_bundled_and_ota_urls(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            codex_path = root / "codex-art-sources.json"
            catalog_path = root / "catalog.json"
            events_path = root / "events-zzz-en-US.json"
            banners_path = root / "banners-fandom.json"
            avatars_path = root / "avatars.json"
            ota_path = root / "catalog-v1.json"

            codex_path.write_text(
                json.dumps(
                    {
                        "attributes": {"Fire": "https://cdn.hoyoverse.com/fire.png"},
                        "factions": {"Hares": "https://cdn.hoyoverse.com/hares.png"},
                    }
                ),
                encoding="utf-8",
            )
            catalog_path.write_text(
                json.dumps(
                    {
                        "agents": [
                            {
                                "id": 1011,
                                "portrait": "https://enka.network/ui/zzz/IconRole01.png",
                                "circleIcon": "https://enka.network/ui/zzz/IconRoleCircle01.png",
                            }
                        ],
                        "bangboos": [
                            {
                                "id": 1,
                                "portrait": "https://zenless-zone-zero.fandom.com/wiki/Special:FilePath/Amillion.png",
                            }
                        ],
                        "codes": [
                            {
                                "code": "ZENLESSGIFT",
                                "source": "https://zenless-zone-zero.fandom.com/wiki/Redemption_Code",
                            }
                        ],
                    }
                ),
                encoding="utf-8",
            )
            events_path.write_text(
                json.dumps(
                    {
                        "cover": "https://fastcdn.hoyoverse.com/cover.jpg",
                        "activities": [
                            {"name": "A", "cover": "https://fastcdn.hoyoverse.com/event.png"},
                            {"name": "B", "cover": ""},
                        ],
                    }
                ),
                encoding="utf-8",
            )
            banners_path.write_text(json.dumps({"batchcomplete": True, "query": {"pages": []}}), encoding="utf-8")
            avatars_path.write_text(json.dumps({"1011": {"Name": "Avatar_Anby"}}), encoding="utf-8")
            ota_path.write_text(
                json.dumps(
                    {
                        "agents": [
                            {"portrait": "https://enka.network/ui/zzz/IconRole01.png"},
                            {"portrait": "https://enka.network/ui/zzz/IconRole99.png"},
                        ]
                    }
                ),
                encoding="utf-8",
            )

            refs, scanned = AUDIT.collect_assets(
                [codex_path, catalog_path, events_path, banners_path, avatars_path],
                ota_manifests=[ota_path],
                root=root,
            )
            self.assertEqual(len(scanned), 6)
            self.assertEqual(len(refs), 10)

            kinds = {ref.url: ref.asset_kind for ref in refs}
            self.assertEqual(kinds["https://enka.network/ui/zzz/IconRole01.png"], "image")
            self.assertEqual(kinds["https://zenless-zone-zero.fandom.com/wiki/Special:FilePath/Amillion.png"], "image")
            self.assertEqual(kinds["https://zenless-zone-zero.fandom.com/wiki/Redemption_Code"], "link")

            offline = AUDIT.audit_offline(refs, scanned)
            self.assertEqual(offline["total_references"], 10)
            self.assertEqual(offline["unique_urls"], 9)
            self.assertEqual(offline["unique_hosts"], 4)
            self.assertEqual(offline["issues"], [])

            categories = {entry["category"]: entry["unique_urls"] for entry in offline["categories"]}
            self.assertEqual(categories["codex:attributes"], 1)
            self.assertEqual(categories["catalog:agents"], 2)
            self.assertEqual(categories["ota:agents"], 2)
            self.assertEqual(categories["events:activities"], 1)

    def test_detects_bad_schemes_private_hosts_and_disallowed_domains(self):
        bad_cases = [
            ("http://enka.network/ui/zzz/IconRole01.png", "bad_scheme"),
            ("file:///Users/dev/portrait.png", "bad_scheme"),
            ("data:image/png;base64,AAAA", "bad_scheme"),
            ("//cdn.hoyoverse.com/icon.png", "bad_scheme"),
            ("https://app.paper.design/assets/mock.png", "disallowed_host"),
            ("https://cdn.paper.design/assets/mock.png", "disallowed_host"),
            ("https://localhost:8080/art.png", "disallowed_host"),
            ("https://127.0.0.1/art.png", "disallowed_host"),
            ("https://10.0.1.5/art.png", "disallowed_host"),
            ("https://192.168.1.42/art.png", "disallowed_host"),
            ("https://172.16.4.8/art.png", "disallowed_host"),
            (f"https://{ipaddress.IPv4Address(0x64400C03)}/art.png", "disallowed_host"),
            (f"https://[{ipaddress.IPv6Address((0xFFFF << 32) | 0x64400C03)}]/art.png", "disallowed_host"),
            ("https://[::1]/art.png", "disallowed_host"),
            ("https://[::1/art.png", "malformed_url"),
            ("https://dev.local/art.png", "disallowed_host"),
            ("https://user:secret@enka.network/ui/zzz/IconRole01.png", "embedded_credentials"),
        ]
        for url, expected_code in bad_cases:
            with self.subTest(url=url):
                issues = AUDIT.validate_url_offline(url)
                codes = [code for code, _ in issues]
                self.assertIn(expected_code, codes)

        for good_url in (
            "https://enka.network/ui/zzz/IconRole01.png",
            "https://act-webstatic.hoyoverse.com/event-static-hoyowiki-admin/icon.png",
            "https://static.wikia.nocookie.net/zenless-zone-zero/images/a/a1/Art.png/revision/latest",
            "https://fastcdn.hoyoverse.com/content-v2/nap/cover.jpg",
        ):
            with self.subTest(url=good_url):
                self.assertEqual(AUDIT.validate_url_offline(good_url), [])

    def test_live_audit_classifies_http_errors_mime_size_and_latency(self):
        refs = [
            AUDIT.AssetReference("https://cdn.ok.org/good.png", "catalog.json", "a", "catalog:agents", "image"),
            AUDIT.AssetReference("https://cdn.ok.org/missing.png", "catalog.json", "b", "catalog:agents", "image"),
            AUDIT.AssetReference("https://cdn.ok.org/html.png", "catalog.json", "c", "catalog:agents", "image"),
            AUDIT.AssetReference("https://cdn.ok.org/wiki", "catalog.json", "d", "catalog:codes", "link"),
            AUDIT.AssetReference("https://cdn.slow.org/huge.png", "catalog.json", "e", "catalog:endgame", "image"),
            AUDIT.AssetReference("https://cdn.slow.org/timeout.png", "catalog.json", "f", "catalog:endgame", "image"),
        ]
        responses = {
            "https://cdn.ok.org/good.png": AUDIT.ProbeResponse(
                status=200, content_type="image/png", content_length=120_000, elapsed_seconds=0.12, method="HEAD"
            ),
            "https://cdn.ok.org/missing.png": AUDIT.ProbeResponse(
                status=404, content_type="text/html", content_length=512, elapsed_seconds=0.09, method="HEAD", error="HTTP 404"
            ),
            "https://cdn.ok.org/html.png": AUDIT.ProbeResponse(
                status=200, content_type="text/html", content_length=2048, elapsed_seconds=0.15, method="HEAD"
            ),
            "https://cdn.ok.org/wiki": AUDIT.ProbeResponse(
                status=200, content_type="text/html", content_length=9000, elapsed_seconds=0.20, method="HEAD"
            ),
            "https://cdn.slow.org/huge.png": AUDIT.ProbeResponse(
                status=200, content_type="image/png", content_length=4 * 1024 * 1024, elapsed_seconds=3.45, method="HEAD"
            ),
            "https://cdn.slow.org/timeout.png": AUDIT.ProbeResponse(
                status=None, content_type=None, content_length=None, elapsed_seconds=10.0, method="HEAD", error="timed out"
            ),
        }

        live = AUDIT.audit_live(
            refs,
            concurrency=3,
            max_asset_bytes=3 * 1024 * 1024,
            slow_seconds=3.0,
            prober=lambda url, _timeout: responses[url],
        )

        self.assertEqual(live["probed_urls"], 6)
        self.assertEqual(live["ok_count"], 2)
        self.assertEqual(live["warning_count"], 1)
        self.assertEqual(live["error_count"], 3)

        by_url = {item["url"]: item for item in live["results"]}
        self.assertEqual(by_url["https://cdn.ok.org/good.png"]["severity"], "ok")
        self.assertEqual(by_url["https://cdn.ok.org/wiki"]["severity"], "ok")
        self.assertEqual(by_url["https://cdn.ok.org/missing.png"]["severity"], "error")
        self.assertTrue(any("http_status: 404" in i for i in by_url["https://cdn.ok.org/missing.png"]["issues"]))
        self.assertEqual(by_url["https://cdn.ok.org/html.png"]["severity"], "error")
        self.assertTrue(any("non_image_mime: text/html" in i for i in by_url["https://cdn.ok.org/html.png"]["issues"]))
        self.assertEqual(by_url["https://cdn.slow.org/huge.png"]["severity"], "warning")
        self.assertTrue(any("oversized:" in i for i in by_url["https://cdn.slow.org/huge.png"]["issues"]))
        self.assertTrue(any("slow_host:" in i for i in by_url["https://cdn.slow.org/huge.png"]["issues"]))
        self.assertEqual(by_url["https://cdn.slow.org/timeout.png"]["severity"], "error")
        self.assertTrue(any("network_error:" in i for i in by_url["https://cdn.slow.org/timeout.png"]["issues"]))

        hosts = {h["host"]: h for h in live["host_summary"]}
        self.assertFalse(hosts["cdn.ok.org"]["slow"])
        self.assertTrue(hosts["cdn.slow.org"]["slow"])

    def test_head_405_falls_back_to_range_get_and_parses_content_range(self):
        seen_methods: list[tuple[str, str | None]] = []

        class FakeResponse:
            def __init__(self, status: int, headers: dict[str, str], body: bytes, final_url: str):
                self.status = status
                self.headers = headers
                self._body = body
                self._url = final_url

            def read(self, n: int = -1) -> bytes:
                return self._body[:n] if n >= 0 else self._body

            def geturl(self) -> str:
                return self._url

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

        def fake_urlopen(req, timeout=10.0):
            seen_methods.append((req.get_method(), req.headers.get("Range")))
            if req.get_method() == "HEAD":
                raise AUDIT.urllib.error.HTTPError(req.full_url, 405, "Method Not Allowed", {}, io.BytesIO())
            return FakeResponse(
                206,
                {"Content-Type": "image/webp", "Content-Range": "bytes 0-65535/245760"},
                b"RIFF\x00\x00\x00\x00WEBP",
                req.full_url,
            )

        with patch.object(AUDIT.urllib.request, "urlopen", side_effect=fake_urlopen):
            probe = AUDIT.default_http_probe("https://cdn.example.org/art.webp", timeout=5.0)

        self.assertEqual(seen_methods, [("HEAD", None), ("GET", "bytes=0-65535")])
        self.assertEqual(probe.status, 206)
        self.assertEqual(probe.method, "GET")
        self.assertEqual(probe.content_type, "image/webp")
        self.assertEqual(probe.content_length, 245760)

    def test_round_robin_sampling_covers_all_hosts(self):
        refs = [
            AUDIT.AssetReference(f"https://host-a.org/{i}.png", "f.json", f"a[{i}]", "catalog:agents", "image")
            for i in range(10)
        ] + [
            AUDIT.AssetReference(f"https://host-b.org/{i}.png", "f.json", f"b[{i}]", "codex:factions", "image")
            for i in range(10)
        ]
        selected = AUDIT.select_live_targets(refs, max_urls=4)
        self.assertEqual(len(selected), 4)
        hosts = {AUDIT.urllib.parse.urlparse(u).hostname for u, *_ in selected}
        self.assertEqual(hosts, {"host-a.org", "host-b.org"})

    def test_repo_bundled_sources_pass_offline_cli_and_write_reports(self):
        with tempfile.TemporaryDirectory() as tmp:
            md_path = Path(tmp) / "audit.md"
            json_path = Path(tmp) / "audit.json"
            stdout = io.StringIO()
            with patch("sys.stdout", stdout):
                code = AUDIT.main(
                    ["--offline", "--report-md", str(md_path), "--report-json", str(json_path)]
                )
            self.assertEqual(code, 0)
            self.assertTrue(md_path.is_file())
            self.assertTrue(json_path.is_file())
            parsed = json.loads(json_path.read_text(encoding="utf-8"))
            self.assertEqual(parsed["mode"], "offline")
            self.assertEqual(parsed["offline"]["issues"], [])
            self.assertGreater(parsed["offline"]["unique_urls"], 400)
            self.assertIn("# Remote Asset Audit Report", md_path.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
