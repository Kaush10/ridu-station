#!/usr/bin/env python3
"""Validate static website docs HTML structure, SEO/OG metadata, links, and copy hygiene."""
import argparse
from html.parser import HTMLParser
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parent.parent
DOCS_DIR = ROOT / "docs"
BASE_URL = "https://kaushrajesh.com/ridu-station/"

EXPECTED_CANONICAL_URLS = {
    "index.html": BASE_URL,
    "privacy.html": f"{BASE_URL}privacy.html",
    "support.html": f"{BASE_URL}support.html",
}

VOID_ELEMENTS = frozenset({
    "area",
    "base",
    "br",
    "col",
    "embed",
    "hr",
    "img",
    "input",
    "link",
    "meta",
    "param",
    "source",
    "track",
    "wbr",
})

REQUIRED_OG_PROPERTIES = ("og:title", "og:description", "og:type", "og:url")
VALID_TWITTER_CARDS = frozenset({"summary", "summary_large_image", "app", "player"})
EXTERNAL_SCHEMES = frozenset({"http", "https", "mailto", "tel", "data", "javascript"})

NON_AFFILIATION_MARKERS = (
    "unofficial",
    "not affiliated with",
    "hoyoverse",
    "cognosphere",
    "zenless zone zero",
)

FORBIDDEN_PHRASES = (
    "compare builds",
    "keep a history",
    "build history",
    "build comparison",
)

FORBIDDEN_PATTERNS = tuple(
    (
        phrase,
        re.compile(r"\b" + r"\s+".join(re.escape(word) for word in phrase.split()) + r"\b", re.IGNORECASE),
    )
    for phrase in FORBIDDEN_PHRASES
)


class DocsHTMLParser(HTMLParser):
    """Strict HTML5 structure and metadata collector using only the Python standard library."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.has_doctype = False
        self.seen_any_tag = False
        self.stack = []
        self.structure_errors = []
        self.html_lang = None
        self.has_head = False
        self.has_body = False
        self.has_main = False
        self.title_parts = []
        self.in_title = False
        self.metas = []
        self.links = []
        self.references = []
        self.ids = set()
        self.duplicate_ids = []
        self.images_missing_alt = []
        self.body_text_parts = []
        self.meta_text_parts = []

    def handle_decl(self, decl):
        if not self.seen_any_tag and decl.strip().lower() == "doctype html":
            self.has_doctype = True

    def _record_tag(self, tag, attrs, *, self_closing):
        self.seen_any_tag = True
        tag = tag.lower()
        line, _ = self.getpos()
        attr_map = {key.lower(): (value if value is not None else "") for key, value in attrs}

        element_id = attr_map.get("id", "").strip()
        if element_id:
            if element_id in self.ids:
                self.duplicate_ids.append((line, element_id))
            else:
                self.ids.add(element_id)

        if tag == "html":
            self.html_lang = attr_map.get("lang", "").strip()
        elif tag == "head":
            self.has_head = True
        elif tag == "body":
            self.has_body = True
        elif tag == "main":
            self.has_main = True
        elif tag == "title" and not self_closing:
            self.in_title = True
        elif tag == "meta":
            self.metas.append((line, attr_map))
            content = attr_map.get("content", "").strip()
            if content:
                self.meta_text_parts.append(content)
        elif tag == "link":
            self.links.append((line, attr_map))
        elif tag == "img":
            if "alt" not in attr_map:
                self.images_missing_alt.append(line)
            else:
                alt = attr_map["alt"].strip()
                if alt:
                    self.meta_text_parts.append(alt)

        for attr_name in ("href", "src"):
            if attr_name in attr_map:
                self.references.append((line, tag, attr_name, attr_map[attr_name]))
        if "srcset" in attr_map:
            for candidate in attr_map["srcset"].split(","):
                token = candidate.strip().split()
                if token:
                    self.references.append((line, tag, "srcset", token[0]))

        if not self_closing and tag not in VOID_ELEMENTS:
            self.stack.append((tag, line))

    def handle_starttag(self, tag, attrs):
        self._record_tag(tag, attrs, self_closing=False)

    def handle_startendtag(self, tag, attrs):
        self._record_tag(tag, attrs, self_closing=True)

    def handle_endtag(self, tag):
        tag = tag.lower()
        line, _ = self.getpos()
        if tag == "title":
            self.in_title = False
        if tag in VOID_ELEMENTS:
            self.structure_errors.append(f"line {line}: unexpected closing </{tag}> for void element")
            return
        if not self.stack:
            self.structure_errors.append(f"line {line}: unexpected closing </{tag}> with no open element")
            return
        if self.stack[-1][0] == tag:
            self.stack.pop()
            return
        open_tags = [name for name, _ in self.stack]
        if tag in open_tags:
            expected, opened_line = self.stack[-1]
            self.structure_errors.append(
                f"line {line}: mismatched closing </{tag}> (expected </{expected}> opened at line {opened_line})"
            )
            while self.stack and self.stack[-1][0] != tag:
                self.stack.pop()
            if self.stack:
                self.stack.pop()
        else:
            expected, opened_line = self.stack[-1]
            self.structure_errors.append(
                f"line {line}: unexpected closing </{tag}> while <{expected}> from line {opened_line} is open"
            )

    def handle_data(self, data):
        if self.in_title:
            self.title_parts.append(data)
        open_names = {name for name, _ in self.stack}
        if "body" in open_names and not (open_names & {"script", "style"}):
            self.body_text_parts.append(data)

    def finish(self):
        self.close()
        for tag, line in reversed(self.stack):
            self.structure_errors.append(f"line {line}: unclosed <{tag}>")


def parse_html(text):
    parser = DocsHTMLParser()
    parser.feed(text)
    parser.finish()
    return parser


def _normalize_whitespace(text):
    return re.sub(r"\s+", " ", text).strip()


def _check_metadata(label, page, expected_canonical):
    problems = []
    has_utf8_charset = any(attrs.get("charset", "").strip().lower() == "utf-8" for _, attrs in page.metas)
    if not has_utf8_charset:
        problems.append(f"{label}: missing <meta charset=\"utf-8\">")

    descriptions = [
        attrs.get("content", "").strip()
        for _, attrs in page.metas
        if attrs.get("name", "").strip().lower() == "description"
    ]
    if not descriptions or not descriptions[0]:
        problems.append(f"{label}: missing non-empty <meta name=\"description\">")

    canonicals = [
        attrs.get("href", "").strip()
        for _, attrs in page.links
        if "canonical" in attrs.get("rel", "").lower().split()
    ]
    canonical_href = None
    if len(canonicals) != 1 or not canonicals[0]:
        problems.append(f"{label}: expected exactly one non-empty <link rel=\"canonical\">")
    else:
        canonical_href = canonicals[0]
        parsed_canonical = urlsplit(canonical_href)
        if parsed_canonical.scheme != "https" or not parsed_canonical.netloc:
            problems.append(f"{label}: canonical URL must be absolute HTTPS ({canonical_href!r})")
        if expected_canonical is not None and canonical_href != expected_canonical:
            problems.append(
                f"{label}: canonical URL {canonical_href!r} does not match expected {expected_canonical!r}"
            )

    og_values = {}
    for _, attrs in page.metas:
        prop = attrs.get("property", "").strip().lower()
        if prop in REQUIRED_OG_PROPERTIES:
            content = attrs.get("content", "").strip()
            if prop in og_values:
                problems.append(f"{label}: duplicate Open Graph tag {prop}")
            og_values[prop] = content

    for prop in REQUIRED_OG_PROPERTIES:
        if not og_values.get(prop):
            problems.append(f"{label}: missing non-empty <meta property=\"{prop}\">")

    if canonical_href and og_values.get("og:url") and og_values["og:url"] != canonical_href:
        problems.append(
            f"{label}: og:url ({og_values['og:url']!r}) does not match canonical URL ({canonical_href!r})"
        )

    twitter_cards = [
        attrs.get("content", "").strip().lower()
        for _, attrs in page.metas
        if attrs.get("name", "").strip().lower() == "twitter:card"
    ]
    if len(twitter_cards) != 1 or twitter_cards[0] not in VALID_TWITTER_CARDS:
        problems.append(
            f"{label}: expected exactly one valid <meta name=\"twitter:card\"> "
            f"(one of {', '.join(sorted(VALID_TWITTER_CARDS))})"
        )

    return problems


def _check_references(label, path, docs_root, page, parsed_pages):
    problems = []
    for line, tag, attr_name, raw_value in page.references:
        value = raw_value.strip()
        if not value:
            problems.append(f"{label}:{line}: empty {attr_name} on <{tag}>")
            continue

        split = urlsplit(value)
        if split.scheme:
            if split.scheme.lower() not in EXTERNAL_SCHEMES:
                problems.append(f"{label}:{line}: unsupported URL scheme in {attr_name}={raw_value!r}")
            continue
        if split.netloc:
            continue

        if not split.path and split.fragment:
            if split.fragment not in page.ids:
                problems.append(f"{label}:{line}: broken fragment reference {raw_value!r}")
            continue

        decoded_path = unquote(split.path)
        if decoded_path.startswith("/"):
            problems.append(
                f"{label}:{line}: root-relative {attr_name}={raw_value!r} breaks under subdirectory hosting; "
                "use a relative path"
            )
            continue

        candidate = (path.parent / decoded_path).resolve()
        try:
            candidate.relative_to(docs_root)
        except ValueError:
            problems.append(f"{label}:{line}: relative {attr_name}={raw_value!r} escapes docs directory")
            continue

        target = candidate / "index.html" if candidate.is_dir() else candidate
        if not target.is_file():
            problems.append(f"{label}:{line}: missing relative {attr_name} target {raw_value!r}")
            continue

        if split.fragment and target in parsed_pages:
            if split.fragment not in parsed_pages[target].ids:
                problems.append(
                    f"{label}:{line}: missing fragment #{split.fragment} in {raw_value!r}"
                )

    return problems


def check_page(path, docs_root, page, parsed_pages):
    label = path.relative_to(docs_root).as_posix()
    problems = []

    if not page.has_doctype:
        problems.append(f"{label}: missing <!doctype html>")
    if not page.html_lang:
        problems.append(f"{label}: missing non-empty lang attribute on <html>")
    if not page.has_head:
        problems.append(f"{label}: missing <head>")
    if not page.has_body:
        problems.append(f"{label}: missing <body>")
    if not page.has_main:
        problems.append(f"{label}: missing <main>")
    if not _normalize_whitespace("".join(page.title_parts)):
        problems.append(f"{label}: missing non-empty <title>")

    for error in page.structure_errors:
        problems.append(f"{label}: invalid HTML ({error})")
    for line, dup_id in page.duplicate_ids:
        problems.append(f"{label}:{line}: duplicate id={dup_id!r}")
    for line in page.images_missing_alt:
        problems.append(f"{label}:{line}: <img> missing alt attribute")

    expected_canonical = EXPECTED_CANONICAL_URLS.get(label)
    problems.extend(_check_metadata(label, page, expected_canonical))
    problems.extend(_check_references(label, path, docs_root, page, parsed_pages))

    body_text = _normalize_whitespace("".join(page.body_text_parts)).lower()
    missing_markers = [marker for marker in NON_AFFILIATION_MARKERS if marker not in body_text]
    if missing_markers:
        problems.append(
            f"{label}: missing non-affiliation notice terms ({', '.join(missing_markers)})"
        )

    searchable_text = _normalize_whitespace(
        " ".join([*page.title_parts, *page.meta_text_parts, *page.body_text_parts])
    )
    for phrase, pattern in FORBIDDEN_PATTERNS:
        if pattern.search(searchable_text):
            problems.append(f"{label}: stale cut-feature phrase {phrase!r}")

    return problems


def check_docs(docs_dir=DOCS_DIR):
    docs_root = Path(docs_dir).resolve()
    if not docs_root.is_dir():
        return [f"{docs_root}: docs directory does not exist"]

    problems = []
    for required_name in sorted(EXPECTED_CANONICAL_URLS):
        if not (docs_root / required_name).is_file():
            problems.append(f"{required_name}: missing required documentation page")

    html_files = sorted(path.resolve() for path in docs_root.rglob("*.html"))
    if not html_files:
        problems.append(f"{docs_root}: no HTML files found")
        return problems

    parsed_pages = {}
    for html_file in html_files:
        try:
            text = html_file.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as error:
            label = html_file.relative_to(docs_root).as_posix()
            problems.append(f"{label}: could not read UTF-8 HTML ({error})")
            continue
        parsed_pages[html_file] = parse_html(text)

    for html_file in html_files:
        page = parsed_pages.get(html_file)
        if page is not None:
            problems.extend(check_page(html_file, docs_root, page, parsed_pages))

    return problems


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--docs-dir", type=Path, default=DOCS_DIR, help="path to static docs directory")
    args = parser.parse_args(argv)
    problems = check_docs(args.docs_dir)
    for problem in problems:
        print(problem)
    if problems:
        return 1
    html_count = len(list(Path(args.docs_dir).resolve().rglob("*.html")))
    print(f"Docs hygiene passed ({html_count} HTML pages verified).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
