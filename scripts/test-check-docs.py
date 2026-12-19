#!/usr/bin/env python3
import io
import runpy
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

CHECK = runpy.run_path(str(Path(__file__).with_name("check-docs.py")))


def make_page(
    *,
    title="Ridu Station",
    canonical="https://kaushrajesh.com/ridu-station/",
    og_url=None,
    description="Ridu Station companion page.",
    twitter_card="summary",
    extra_head="",
    body_extra="",
    footer_notice=(
        "Ridu Station is an unofficial fan-made project and is not affiliated with, endorsed by, "
        "or sponsored by HoYoverse or COGNOSPHERE PTE. LTD. Zenless Zone Zero is a trademark of "
        "COGNOSPHERE PTE. LTD. / HoYoverse."
    ),
):
    og_url = canonical if og_url is None else og_url
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="description" content="{description}">
  <title>{title}</title>
  <link rel="canonical" href="{canonical}">
  <meta property="og:title" content="{title}">
  <meta property="og:description" content="{description}">
  <meta property="og:type" content="website">
  <meta property="og:url" content="{og_url}">
  <meta name="twitter:card" content="{twitter_card}">
  <link rel="stylesheet" href="style.css">
  {extra_head}
</head>
<body>
  <a href="#main">Skip</a>
  <main id="main">
    <section id="features">
      <h1>{title}</h1>
      {body_extra}
    </section>
  </main>
  <footer>
    <p>{footer_notice}</p>
  </footer>
</body>
</html>
"""


def write_valid_site(root):
    (root / "style.css").write_text("body { margin: 0; }\n", encoding="utf-8")
    assets = root / "assets"
    assets.mkdir(parents=True, exist_ok=True)
    (assets / "hero-light.svg").write_text("<svg></svg>\n", encoding="utf-8")
    (assets / "hero-dark.svg").write_text("<svg></svg>\n", encoding="utf-8")
    (root / "index.html").write_text(
        make_page(
            title="Ridu Station",
            canonical="https://kaushrajesh.com/ridu-station/",
            body_extra=(
                '<a href="privacy.html">Privacy</a>'
                '<a href="support.html">Support</a>'
                '<picture><source srcset="assets/hero-dark.svg">'
                '<img src="assets/hero-light.svg" alt="Hero"></picture>'
                '<p>Keep your Signal Search history locally.</p>'
            ),
        ),
        encoding="utf-8",
    )
    (root / "privacy.html").write_text(
        make_page(
            title="Privacy · Ridu Station",
            canonical="https://kaushrajesh.com/ridu-station/privacy.html",
            body_extra='<a href="./">Home</a><a href="./#features">Features</a>',
        ),
        encoding="utf-8",
    )
    (root / "support.html").write_text(
        make_page(
            title="Support · Ridu Station",
            canonical="https://kaushrajesh.com/ridu-station/support.html",
            body_extra='<a href="./">Home</a><a href="privacy.html">Privacy</a>',
        ),
        encoding="utf-8",
    )


class DocsHygieneTests(unittest.TestCase):
    def test_shipped_docs_pass(self):
        self.assertEqual(CHECK["check_docs"](), [])

    def test_minimal_valid_site_and_cli_pass(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            self.assertEqual(CHECK["check_docs"](site), [])
            buf = io.StringIO()
            with redirect_stdout(buf):
                code = CHECK["main"](["--docs-dir", str(site)])
            self.assertEqual(code, 0)
            self.assertIn("Docs hygiene passed (3 HTML pages verified).", buf.getvalue())

    def test_flags_missing_required_page(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "support.html").unlink()
            problems = CHECK["check_docs"](site)
            self.assertIn("support.html: missing required documentation page", problems)

    def test_flags_invalid_html_structure(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "index.html").write_text(
                make_page(body_extra='<div id="dup"><span id="dup">mismatch</div></span><img src="assets/hero-light.svg">').replace(
                    "<!doctype html>\n", ""
                ),
                encoding="utf-8",
            )
            problems = CHECK["check_docs"](site)
            self.assertTrue(any("missing <!doctype html>" in p for p in problems))
            self.assertTrue(any("mismatched closing </div>" in p for p in problems))
            self.assertTrue(any("duplicate id='dup'" in p for p in problems))
            self.assertTrue(any("<img> missing alt attribute" in p for p in problems))

    def test_flags_unclosed_tag(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "support.html").write_text(
                make_page(
                    title="Support · Ridu Station",
                    canonical="https://kaushrajesh.com/ridu-station/support.html",
                    body_extra="<p>unclosed paragraph",
                ),
                encoding="utf-8",
            )
            problems = CHECK["check_docs"](site)
            self.assertTrue(any("mismatched closing </section>" in p for p in problems))

    def test_flags_missing_or_mismatched_canonical_and_social_meta(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "privacy.html").write_text(
                make_page(
                    title="Privacy · Ridu Station",
                    canonical="https://kaushrajesh.com/wrong/privacy.html",
                    og_url="https://kaushrajesh.com/ridu-station/privacy.html",
                    twitter_card="invalid_card",
                ).replace('<meta property="og:description" content="Ridu Station companion page.">\n', ""),
                encoding="utf-8",
            )
            problems = CHECK["check_docs"](site)
            self.assertTrue(any("canonical URL" in p and "does not match expected" in p for p in problems))
            self.assertTrue(any("og:url" in p and "does not match canonical URL" in p for p in problems))
            self.assertTrue(any('missing non-empty <meta property="og:description">' in p for p in problems))
            self.assertTrue(any("twitter:card" in p for p in problems))

    def test_flags_broken_relative_href_src_srcset_and_fragments(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "index.html").write_text(
                make_page(
                    body_extra=(
                        '<a href="missing.html">Missing</a>'
                        '<a href="#no-such-anchor">Anchor</a>'
                        '<a href="/privacy.html">Root relative</a>'
                        '<a href="../README.md">Escape</a>'
                        '<picture><source srcset="assets/missing-dark.svg 1x">'
                        '<img src="assets/missing-light.svg" alt="Missing"></picture>'
                    )
                ),
                encoding="utf-8",
            )
            (site / "privacy.html").write_text(
                make_page(
                    title="Privacy · Ridu Station",
                    canonical="https://kaushrajesh.com/ridu-station/privacy.html",
                    body_extra='<a href="./#missing-cross-page">Bad Cross Fragment</a>',
                ),
                encoding="utf-8",
            )
            problems = CHECK["check_docs"](site)
            self.assertTrue(any("missing relative href target 'missing.html'" in p for p in problems))
            self.assertTrue(any("broken fragment reference '#no-such-anchor'" in p for p in problems))
            self.assertTrue(any("root-relative href='/privacy.html'" in p for p in problems))
            self.assertTrue(any("escapes docs directory" in p for p in problems))
            self.assertTrue(any("missing relative srcset target 'assets/missing-dark.svg'" in p for p in problems))
            self.assertTrue(any("missing relative src target 'assets/missing-light.svg'" in p for p in problems))
            self.assertTrue(any("missing fragment #missing-cross-page" in p for p in problems))

    def test_flags_missing_non_affiliation_notice(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "support.html").write_text(
                make_page(
                    title="Support · Ridu Station",
                    canonical="https://kaushrajesh.com/ridu-station/support.html",
                    footer_notice="Ridu Station support page.",
                ),
                encoding="utf-8",
            )
            problems = CHECK["check_docs"](site)
            self.assertTrue(any("missing non-affiliation notice terms" in p for p in problems))

    def test_flags_stale_cut_feature_phrases_across_body_and_metadata(self):
        for phrase in ("compare builds", "keep a\n  history", "Build History", "build comparison"):
            with self.subTest(phrase=phrase), tempfile.TemporaryDirectory() as temp:
                site = Path(temp)
                write_valid_site(site)
                (site / "index.html").write_text(
                    make_page(body_extra=f"<p>Grade Drive Discs and {phrase}.</p>"),
                    encoding="utf-8",
                )
                problems = CHECK["check_docs"](site)
                self.assertTrue(
                    any("stale cut-feature phrase" in p for p in problems),
                    f"expected stale phrase error for {phrase!r}, got {problems}",
                )

        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "index.html").write_text(
                make_page(description="Compare builds and keep a history on iPhone."),
                encoding="utf-8",
            )
            problems = CHECK["check_docs"](site)
            self.assertTrue(any("stale cut-feature phrase 'compare builds'" in p for p in problems))
            self.assertTrue(any("stale cut-feature phrase 'keep a history'" in p for p in problems))

    def test_cli_returns_nonzero_on_failure(self):
        with tempfile.TemporaryDirectory() as temp:
            site = Path(temp)
            write_valid_site(site)
            (site / "support.html").unlink()
            buf = io.StringIO()
            with redirect_stdout(buf):
                code = CHECK["main"](["--docs-dir", str(site)])
            self.assertEqual(code, 1)
            self.assertIn("support.html: missing required documentation page", buf.getvalue())


if __name__ == "__main__":
    unittest.main()
