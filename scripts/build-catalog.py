#!/usr/bin/env python3

import argparse
from collections import Counter
from datetime import date, datetime, timedelta, timezone
import html
import http.client
import json
from pathlib import Path
import re
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qsl, quote, urlencode, urlsplit
import urllib.request
from urllib.request import Request

ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"
WIKI = "https://zenless-zone-zero.fandom.com"
CODE_SOURCE = f"{WIKI}/wiki/Redemption_Code"
ASSAULT_SOURCE = f"{WIKI}/wiki/Category:Deadly_Assault"
PORTRAIT_SOURCE = f"{WIKI}/wiki/Category:Enemies"
USER_AGENT = "RiduStation/1.0 (github.com/Kaush10/ridu-station)"
RETRYABLE_HTTP_CODES = frozenset({408, 429, 500, 502, 503, 504})
DEAD_LINK_HTTP_CODES = frozenset({404, 410})
DEFAULT_MAX_ATTEMPTS = 3
DEFAULT_BASE_BACKOFF = 1.0
MAX_RETRY_AFTER = 10.0
UTC = timezone.utc
REGIONS = {"NA": "prod_gf_us", "EU": "prod_gf_eu", "SEA": "prod_gf_jp", "SAR": "prod_gf_sg"}
SERVER_OFFSETS = (-5, 1, 8)
CYCLE_PREFIX = "Deadly Assault/"
CODE_PATTERN = re.compile(r"[A-Za-z0-9]{3,64}")
DATE_PATTERN = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2})")
MARKUP_TOKEN = re.compile(r"\{\{|\}\}|\[\[|\]\]|\|")
KNOWN_ATTRIBUTES = {name.casefold(): name for name in ("Physical", "Fire", "Ice", "Electric", "Ether", "Wind", "Lumiflux")}


def iso_date(text):
    if not isinstance(text, str) or not DATE_PATTERN.fullmatch(text):
        raise ValueError(f"invalid ISO-8601 date: {text!r}")
    return datetime.fromisoformat(text.replace("Z", "+00:00")).astimezone(UTC)


def timestamp(value):
    return value.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")


def wiki_date(text):
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}(?:[ T]\d{2}:\d{2}(?::\d{2})?(?:\s*(?:UTC|Z|[+-]\d{2}:\d{2}))?)?", text):
        raise ValueError(f"invalid Wiki date: {text!r}")
    value = datetime.fromisoformat(re.sub(r"\s*UTC$", "+00:00", text).replace("Z", "+00:00"))
    return value.astimezone(UTC) if value.tzinfo else value.replace(tzinfo=UTC)


def unique(rows, key, label, *, optional=False, numeric=False):
    seen = set()
    for row in rows:
        value = row.get(key)
        if value is None and optional:
            continue
        if numeric:
            if type(value) is not int:
                raise ValueError(f"invalid {label}")
        else:
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"invalid {label}")
            value = value.casefold()
        if value in seen:
            raise ValueError(f"duplicate {label}: {value}")
        seen.add(value)
    return seen


def boss_key(name):
    return " ".join(re.sub(r"\s*[-‐‑‒–—−]\s*", " - ", name.replace("_", " ").casefold()).split())


def portrait_url(value):
    if not isinstance(value, str) or not value or any(ch.isspace() for ch in value):
        return False
    try:
        parts = urlsplit(value)
        _ = parts.port
    except ValueError:
        return False
    return parts.scheme == "https" and bool(parts.hostname and parts.path.strip("/")) and parts.username is None


def validate(catalog, *, legacy_portraits=False):
    if not isinstance(catalog, dict):
        raise ValueError("catalog must be a JSON object")
    for field in ("agents", "wEngines", "bangboos", "discSets", "coming", "codes"):
        if not isinstance(catalog[field], list) or not all(isinstance(row, dict) for row in catalog[field]):
            raise ValueError(f"{field} must be an array of objects")
    if type(catalog["schemaVersion"]) is not int or catalog["schemaVersion"] != 1:
        raise ValueError("unsupported schemaVersion")
    generated_at = iso_date(catalog["generatedAt"])
    agents = unique(catalog["agents"], "id", "agent ID", numeric=True)
    unique(catalog["wEngines"], "id", "W-Engine ID", numeric=True)
    unique(catalog["bangboos"], "id", "Bangboo ID", numeric=True, optional=True)
    unique(catalog["discSets"], "id", "disc set ID", numeric=True)
    for key in ("agents", "wEngines", "bangboos", "discSets"):
        unique(catalog[key], "name", f"{key} name")
    if any(not isinstance(row["routineCleanup"], str) or not row["routineCleanup"].strip() for row in catalog["discSets"]):
        raise ValueError("invalid routineCleanup domain")
    if any(size != 2 for size in Counter(row["routineCleanup"] for row in catalog["discSets"]).values()):
        raise ValueError("each routineCleanup domain must have two disc sets")
    for row in catalog["coming"]:
        agent_id = row.get("agentID")
        if agent_id is not None and (type(agent_id) is not int or agent_id not in agents):
            raise ValueError(f"unknown coming agent ID: {agent_id}")

    unique(catalog["codes"], "code", "redemption code")
    for entry in catalog["codes"]:
        if not CODE_PATTERN.fullmatch(entry["code"]):
            raise ValueError(f"invalid redemption code: {entry['code']}")
        iso_date(entry["firstSeen"])
        if entry.get("expires") is not None:
            iso_date(entry["expires"])
        if not isinstance(entry["regions"], list) or not entry["regions"] or not all(
                isinstance(region, str) and region.strip() for region in entry["regions"]):
            raise ValueError(f"invalid redemption regions for {entry['code']}")
        if not entry["rewards"] or any(not isinstance(reward, str) or not reward for reward in entry["rewards"]):
            raise ValueError(f"invalid rewards for {entry['code']}")
        source = urlsplit(entry["source"])
        if source.scheme != "https" or not source.hostname or source.username is not None:
            raise ValueError(f"invalid redemption source for {entry['code']}")

    endgame = catalog.get("endgame") or {}
    unique(endgame.get("bosses", []), "name", "boss name")
    boss_names = {}
    for boss in endgame.get("bosses", []):
        if not (legacy_portraits and "portraitURL" not in boss) and not portrait_url(boss.get("portraitURL")):
            raise ValueError(f"invalid boss portrait for {boss['name']}")
        for name in [boss["name"], *boss.get("aliases", [])]:
            key = boss_key(name)
            if not key or boss_names.setdefault(key, boss["name"]) != boss["name"]:
                raise ValueError(f"ambiguous boss name: {name}")
    for window in endgame.get("assaultLineups", []) + endgame.get("shiyuWindows", []):
        if iso_date(window["opens"]) >= iso_date(window["closes"]):
            raise ValueError("invalid endgame window")
    return generated_at


class WikiResponseError(ValueError):
    """Raised when an upstream Wiki API HTTP response is unreadable or returns an API error."""


class Wiki:
    def __init__(self, fixtures, *, max_attempts=DEFAULT_MAX_ATTEMPTS, base_backoff=DEFAULT_BASE_BACKOFF,
                 timeout=15, sleep=time.sleep):
        if max_attempts < 1:
            raise ValueError("max_attempts must be at least 1")
        self.fixtures = fixtures
        self.max_attempts = max_attempts
        self.base_backoff = base_backoff
        self.timeout = timeout
        self.sleep = sleep

    def _retry_delay(self, attempt, headers):
        if headers is not None:
            retry_after = headers.get("Retry-After")
            if retry_after:
                try:
                    seconds = float(retry_after.strip())
                    if seconds >= 0:
                        return min(seconds, MAX_RETRY_AFTER)
                except ValueError:
                    pass
        return self.base_backoff * (2 ** (attempt - 1))

    def _open_with_retry(self, req):
        for attempt in range(1, self.max_attempts + 1):
            try:
                return urllib.request.urlopen(req, timeout=self.timeout)
            except HTTPError as error:
                retryable = error.code in RETRYABLE_HTTP_CODES
                if not retryable or attempt >= self.max_attempts:
                    raise
                delay = self._retry_delay(attempt, error.headers)
                error.close()
                self.sleep(delay)
            except (URLError, TimeoutError, OSError, http.client.HTTPException):
                if attempt >= self.max_attempts:
                    raise
                self.sleep(self._retry_delay(attempt, None))

    def _read_with_retry(self, req):
        for attempt in range(1, self.max_attempts + 1):
            try:
                with urllib.request.urlopen(req, timeout=self.timeout) as response:
                    return response.read()
            except HTTPError as error:
                retryable = error.code in RETRYABLE_HTTP_CODES
                if not retryable or attempt >= self.max_attempts:
                    raise
                delay = self._retry_delay(attempt, error.headers)
                error.close()
                self.sleep(delay)
            except (URLError, TimeoutError, OSError, http.client.HTTPException):
                if attempt >= self.max_attempts:
                    raise
                self.sleep(self._retry_delay(attempt, None))

    def request(self, **params):
        query = urlencode({"format": "json", **params}, quote_via=quote)
        req = Request(f"{WIKI}/api.php?{query}", headers={
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        })
        raw = self._read_with_retry(req).decode("utf-8", errors="replace")
        if raw.lstrip().startswith("<"):
            raise WikiResponseError("Wiki API returned HTML instead of JSON")
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError as error:
            raise WikiResponseError(f"Wiki API returned invalid JSON: {error}") from error
        if not isinstance(payload, dict):
            raise WikiResponseError("Wiki API returned non-object JSON")
        if "error" in payload:
            error_info = payload["error"]
            code = error_info.get("code", "unknown") if isinstance(error_info, dict) else error_info
            raise WikiResponseError(f"Wiki API returned {code}")
        return payload

    def article(self, title, fixture):
        if self.fixtures is not None:
            return (self.fixtures / fixture).read_text(encoding="utf-8")
        payload = self.request(action="parse", page=title, prop="wikitext", redirects=1)
        parse = payload.get("parse")
        wikitext = parse.get("wikitext") if isinstance(parse, dict) else None
        text = wikitext.get("*") if isinstance(wikitext, dict) else None
        if not isinstance(text, str):
            raise WikiResponseError(f"Wiki API missing wikitext for {title}")
        return text

    def verify_portrait(self, url):
        if not portrait_url(url):
            raise ValueError(f"invalid portrait URL: {url!r}")
        if self.fixtures is None:
            req = Request(url, method="HEAD", headers={"User-Agent": USER_AGENT})
            with self._open_with_retry(req) as response:
                if not portrait_url(response.url) or not response.headers.get_content_type().startswith("image/"):
                    raise ValueError(f"expected image at {url}")
        return url

    def boss_portrait(self, name):
        markup = self.article(name, f"boss-{quote(name, safe='')}.wiki")
        boxes = templates(clean_markup(markup), "Enemy Infobox")
        image = boxes[0].get("image", "") if boxes else ""
        if image.lower().startswith("<gallery"):
            image = next(iter(image.splitlines()[1:]), "")
        file = image.strip("[] ").split("|", 1)[0].removeprefix("File:").strip()
        if not file:
            raise ValueError(f"missing Enemy Infobox image for {name}")
        if self.fixtures is None:
            data = self.request(action="query", titles=f"File:{file}", prop="imageinfo", iiprop="url", redirects=1)
        else:
            data = read_json(self.fixtures / f"imageinfo-{quote(file, safe='')}.json")
        query = data.get("query") if isinstance(data, dict) else None
        pages_map = query.get("pages") if isinstance(query, dict) else None
        if not isinstance(pages_map, dict):
            raise WikiResponseError(f"Wiki API missing imageinfo pages for {name}")
        url = None
        for page in pages_map.values():
            if not isinstance(page, dict):
                raise WikiResponseError(f"Wiki API returned invalid imageinfo page for {name}")
            entries = page.get("imageinfo", [])
            if not isinstance(entries, list):
                raise WikiResponseError(f"Wiki API returned invalid imageinfo list for {name}")
            for info in entries:
                if not isinstance(info, dict) or "url" not in info:
                    raise WikiResponseError(f"Wiki API returned invalid imageinfo entry for {name}")
                url = info["url"]
                break
            if url is not None:
                break
        if isinstance(url, str) and portrait_url(url) and urlsplit(url).hostname == "static.wikia.nocookie.net":
            parts = urlsplit(url)
            query = {**dict(parse_qsl(parts.query)), "format": "original"}
            url = parts._replace(query=urlencode(query)).geturl()
        return self.verify_portrait(url)

    def assault_titles(self):
        if self.fixtures is not None:
            payload = read_json(self.fixtures / "deadly-assault-rotations.json")
        else:
            payload = self.request(action="query", list="categorymembers", cmtitle="Category:Deadly_Assault",
                                   cmsort="sortkey", cmdir="desc", cmlimit=20)
        titles = {row["title"] for row in payload["query"]["categorymembers"]}
        return sorted(titles, reverse=True)[:20]


def clean_markup(markup):
    return re.sub(r"<!--.*?(?:-->|$)|<ref\b[^>]*?(?:/>|>.*?</ref\s*>)", "", markup, flags=re.I | re.S)


def templates(markup, name):
    stack = []
    found = []
    for token in MARKUP_TOKEN.finditer(markup):
        value = token[0]
        if value in ("{{", "[["):
            stack.append((value, token.start(), token.end(), []))
        elif value == "|" and stack:
            stack[-1][3].append(token.start())
        elif stack and (stack[-1][0], value) in (("{{", "}}"), ("[[", "]]")):
            opener, start, body, pipes = stack.pop()
            fields = [markup[left:right].strip()
                      for left, right in zip([body, *(i + 1 for i in pipes)], [*pipes, token.start()])]
            if opener == "{{" and fields[0].replace("_", " ").casefold() == name.casefold():
                params = {}
                position = 1
                for field in fields[1:]:
                    named = re.match(r"^([\w -]+)\s*=\s*(.*)$", field, re.S)
                    if named:
                        key = named[1].strip().lower()
                        params[int(key) if key.isascii() and key.isdigit() else key] = named[2]
                    else:
                        params[position] = field
                        position += 1
                found.append((start, params))
    return [params for _, params in sorted(found, key=lambda item: item[0])]


def wiki_text(markup):
    markup = re.sub(r"\[\[(?:[^|\]]+\|)?([^\]]+)\]\]", r"\1", markup)
    markup = re.sub(r"<[^>]+>|'{2,}", "", markup)
    return " ".join(html.unescape(markup).split())


def wiki_rewards(markup):
    lists = templates(markup, "Item List")
    items = []
    for item_list in lists:
        for raw in item_list.get(1, "").split(";"):
            name, _, amount = raw.partition("*")
            name, amount = wiki_text(name), amount.strip()
            if not name or "{{" in name or (amount and not re.fullmatch(r"[0-9][0-9,]*", amount)):
                raise ValueError("unrecognized reward")
            items.append(f"{name} ×{amount or '1'}")
    if not items:
        raise ValueError("missing Item List rewards")
    return items


def code_snapshot(wiki, previous, now, *, warnings=None):
    article = clean_markup(wiki.article("Redemption Code", "redemption-code.wiki"))
    rows = templates(article, "Redemption Code Row")
    if not rows:
        raise ValueError("no redemption code rows")
    incomplete = len(rows) != len(re.findall(r"\{\{\s*Redemption[ _]Code[ _]Row\b", article, re.I))
    if incomplete and warnings is not None:
        warnings.append("Redemption Code page had unparsed rows; preserved previous active codes.")
    retained = {row["code"].upper(): row for row in previous}
    live = {}
    retired = set()
    for row in rows:
        code = row.get(1, "").upper()
        server = row.get(2, "").upper()
        if row.get("notacode") or server == "CN":
            continue
        try:
            if not CODE_PATTERN.fullmatch(code):
                raise ValueError("malformed code")
            regions = list(REGIONS.values()) if server in ("A", "G") else [REGIONS[server]]
            expiry = row.get(5, "").casefold()
            if expiry == "exp":
                retired.add(code)
                continue
            expires = wiki_date(expiry.upper()) if expiry not in ("unknown", "indef") else None
            if expiry == "unknown" and retained.get(code, {}).get("expires"):
                expires = iso_date(retained[code]["expires"])
            if expires and expires <= now:
                retired.add(code)
                continue
            seen = wiki_date(row.get(4, ""))
            if seen > now:
                continue
            first_seen = min(seen, iso_date(retained[code]["firstSeen"])) if code in retained else seen
            entry = {"code": code, "firstSeen": timestamp(first_seen), "regions": sorted(regions),
                     "rewards": wiki_rewards(row.get(3, "")), "source": CODE_SOURCE}
            if expires:
                entry["expires"] = timestamp(expires)
            live[code] = merge_code(live[code], entry) if code in live else entry
        except (ValueError, KeyError) as error:
            message = f"Redemption Code row {code or '(unknown)'}: {error}"
            print(message, file=sys.stderr)
            if warnings is not None:
                warnings.append(message)
            incomplete = True
    if not incomplete:
        return live.values()
    for code, entry in retained.items():
        if code in live:
            live[code] = merge_code(live[code], entry)
        elif code not in retired:
            live[code] = entry
    return live.values()


def merge_code(first, second):
    merged = {**first, "firstSeen": min((first["firstSeen"], second["firstSeen"]), key=iso_date),
              "regions": sorted(set(first["regions"]) | set(second["regions"])),
              "rewards": list(dict.fromkeys(first["rewards"] + second["rewards"]))}
    expiries = [entry["expires"] for entry in (first, second) if entry.get("expires")]
    if expiries:
        merged["expires"] = min(expiries, key=iso_date)
    return merged


def event_time(infobox, key, offset):
    wall = datetime.strptime(infobox[key], "%Y-%m-%d %H:%M:%S").replace(tzinfo=UTC)
    zone = infobox.get(f"{key}_offset", "").upper()
    if not zone:
        return wall - timedelta(hours=offset)
    if zone in ("UTC", "GMT"):
        return wall
    match = re.fullmatch(r"(?:UTC|GMT)([+-])(\d{1,2})(?::([0-5]\d))?", zone)
    if not match:
        raise ValueError(f"invalid Wiki time offset: {zone}")
    minutes = int(match[2]) * 60 + int(match[3] or 0)
    if minutes > 14 * 60:
        raise ValueError(f"out-of-range Wiki time offset: {zone}")
    return wall - timedelta(minutes=minutes if match[1] == "+" else -minutes)


def active_bosses(wiki, now, *, warnings=None):
    for title in wiki.assault_titles():
        if not title.startswith(CYCLE_PREFIX):
            continue
        cycle = title.removeprefix(CYCLE_PREFIX)
        try:
            day = date.fromisoformat(cycle)
        except ValueError:
            continue
        if day.isoformat() != cycle or day > (now + timedelta(hours=14)).date():
            continue
        try:
            markup = clean_markup(wiki.article(title, f"deadly-assault-{cycle}.wiki"))
            boxes = templates(markup, "Event Infobox")
            if not boxes:
                raise ValueError("missing Event Infobox")
            windows = [(event_time(boxes[0], "time_start", offset), event_time(boxes[0], "time_end", offset))
                       for offset in SERVER_OFFSETS]
            if any(opens >= closes for opens, closes in windows):
                raise ValueError("invalid rotation window")
            if now >= max(closes for _, closes in windows):
                return None
            if not any(opens <= now < closes for opens, closes in windows):
                continue
            bosses = {}
            stages = templates(markup, "Deadly Assault Stage")
            if len(stages) != len(re.findall(r"\{\{\s*Deadly[ _]Assault[ _]Stage\b", markup, re.I)):
                raise ValueError("incomplete Deadly Assault stage")
            for stage in stages:
                enemy = stage.get("enemy", "")
                display = wiki_text(enemy)
                link = re.fullmatch(r"\[\[([^|\]]+)\|[^\]]+\]\]", enemy)
                name = wiki_text(link[1]) if link else display
                if not name or "{{" in name or not re.fullmatch(r"[1-9]\d*", stage.get("enemylv", "")):
                    raise ValueError("malformed Deadly Assault stage")
                weakness = stage.get("weakness", "")
                attributes = templates(weakness, "Attribute")
                if attributes:
                    weakness = attributes[0].get(1, "")
                names = [wiki_text(part) for part in re.split(r"[,;/]", weakness)]
                values = [KNOWN_ATTRIBUTES.get(name.casefold(), name) for name in names
                          if re.fullmatch(r"[A-Za-z][A-Za-z -]*", name)]
                boss = bosses.setdefault(boss_key(name), {"name": name, "weaknesses": []})
                if display != name and display not in boss.get("aliases", []):
                    boss.setdefault("aliases", []).append(display)
                boss["weaknesses"] = list(dict.fromkeys(boss["weaknesses"] + values))
            if not bosses:
                raise ValueError("no usable Deadly Assault stages")
            return bosses
        except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
            message = f"{title}: {error}"
            print(message, file=sys.stderr)
            if warnings is not None:
                warnings.append(message)
    return None


def read_json(path):
    def fields(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"duplicate JSON key in {path.name}: {key}")
            result[key] = value
        return result

    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=fields)


def content(catalog):
    return {key: value for key, value in catalog.items() if key != "generatedAt"}


# An array replaces the section. {"upsert": [...]} updates rows by their catalog identity.
SECTIONS = {
    "agents": "id", "wEngines": "id", "bangboos": "id", "discSets": "id",
    "endgame.bosses": "name", "codes": "code",
}


def identity(section, row, bangboo_ids):
    if section == "bangboos" and row.get("id") is None:
        name = row["name"].casefold()
        return bangboo_ids.get(name, name)
    key = row[SECTIONS[section]]
    if section == "endgame.bosses":
        return boss_key(key)
    return key.casefold() if isinstance(key, str) else key


def index_rows(section, rows, *, updated=()):
    bangboo_ids = {row["name"].casefold(): row["id"] for row in updated
                   if section == "bangboos" and row.get("name") and row.get("id") is not None}
    indexed = {}
    for row in rows:
        key = identity(section, row, bangboo_ids)
        if key in indexed:
            raise ValueError(f"duplicate {section} identity: {key}")
        indexed[key] = row
    return indexed


def merge_patch(current, patch, path=""):
    if not isinstance(patch, dict):
        return patch
    if path in SECTIONS and "upsert" in patch:
        if set(patch) != {"upsert"} or not isinstance(patch["upsert"], list):
            raise ValueError(f"expected an upsert array for {path}")
        rows = index_rows(path, current or [], updated=patch["upsert"])
        for key, row in index_rows(path, patch["upsert"]).items():
            rows[key] = merge_patch(rows.get(key), row, f"{path}[]")
        return list(rows.values())
    result = dict(current) if isinstance(current, dict) else {}
    for key, value in patch.items():
        if value is None:
            result.pop(key, None)
        else:
            result[key] = merge_patch(result.get(key), value, f"{path}.{key}" if path else key)
    return result


def section_index(catalog, section, *, updated=()):
    rows = catalog.get("endgame", {}).get("bosses", []) if section == "endgame.bosses" else catalog[section]
    return index_rows(section, rows, updated=updated)


def check_floors(catalog, base, previous):
    for section in SECTIONS:
        if section == "codes":
            continue
        new = section_index(catalog, section)
        required = set()
        for source in (base, previous):
            required.update(section_index(source, section, updated=new.values()))
        missing = required - new.keys()
        if missing:
            raise ValueError(f"{section} removed {', '.join(sorted(map(str, missing)))}. "
                             "Review the removals and use --allow-shrink to publish them.")


def diff_report(previous, catalog, allow_shrink, *, warnings=()):
    lines = ["## OTA catalog changes", ""]
    for section in SECTIONS:
        new = section_index(catalog, section)
        old = section_index(previous, section, updated=new.values())
        groups = [("added", new.keys() - old.keys(), new),
                  ("updated", [key for key in old.keys() & new.keys() if old[key] != new[key]], new),
                  ("removed", old.keys() - new.keys(), old)]
        changes = []
        for action, keys, source in groups:
            if keys:
                names = sorted(str(source[key].get("name") or source[key].get("code") or key) for key in keys)
                preview = ", ".join(names[:6]) + (" …" if len(names) > 6 else "")
                changes.append(f"{action} {len(names)} ({preview})")
        lines.append(f"- {section}: " + ("; ".join(changes) if changes else "unchanged"))
    other = sorted(key for key in content(previous).keys() | content(catalog).keys() if key not in SECTIONS
                   and key != "endgame" and previous.get(key) != catalog.get(key))
    for key in sorted(previous.get("endgame", {}).keys() | catalog.get("endgame", {}).keys()):
        if key != "bosses" and previous.get("endgame", {}).get(key) != catalog.get("endgame", {}).get(key):
            other.append(f"endgame.{key}")
    if other:
        lines.append("- Other changes: " + ", ".join(other))
    if warnings:
        lines.extend(["", "### Upstream warnings", ""])
        for warning in warnings:
            lines.append(f"- {warning}")
    floors = "Inventory removals explicitly allowed." if allow_shrink else "Inventory floors passed against the base and previous catalog."
    return "\n".join([*lines, "", "Builder checks passed for schema, identities, references, cleanup pairs, codes, and boss portraits.",
                      floors, ""])


def _format_error(error):
    if isinstance(error, HTTPError):
        return f"HTTP {error.code}: {error.reason}"
    return str(error)


def build(base, previous, wiki, now, *, overrides=None, allow_shrink=False, warnings=None, health=None):
    base_date = validate(base)
    previous_date = validate(previous, legacy_portraits=True)
    collected_warnings = warnings if warnings is not None else []
    source_health = health if health is not None else {}
    source_health.update({
        "catalogCodes": {"status": "ok", "source": CODE_SOURCE, "fallbackUsed": False},
        "catalogDeadlyAssault": {"status": "ok", "source": ASSAULT_SOURCE, "fallbackUsed": False},
        "catalogPortraits": {"status": "ok", "source": PORTRAIT_SOURCE, "fallbackUsed": False},
    })

    def record_warning(message):
        collected_warnings.append(message)
        print(message, file=sys.stderr)

    codes = previous["codes"]
    code_warnings = []
    try:
        codes = code_snapshot(wiki, codes, now, warnings=code_warnings)
        if code_warnings:
            collected_warnings.extend(code_warnings)
            source_health["catalogCodes"] = {
                "status": "degraded", "source": CODE_SOURCE, "fallbackUsed": True,
                "detail": f"{len(code_warnings)} malformed redemption code row(s); preserved prior entries",
            }
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
        if isinstance(error, HTTPError):
            error.close()
        detail = _format_error(error)
        record_warning(f"Redemption Code: {detail} (preserved previous codes)")
        source_health["catalogCodes"] = {
            "status": "degraded", "source": CODE_SOURCE, "fallbackUsed": True, "detail": detail,
        }

    endgame = dict(base.get("endgame") or {})
    bosses = {boss_key(row["name"]): dict(row) for row in endgame.get("bosses", [])}
    aliases = {boss_key(alias): key for key, row in bosses.items() for alias in row.get("aliases", [])}

    def merge_boss(row):
        key = boss_key(row["name"])
        key = aliases.get(key, key)
        known = bosses.get(key, {})
        names = list(dict.fromkeys(known.get("aliases", []) + row.get("aliases", [])))
        bosses[key] = {**known, **row, "name": known.get("name", row["name"]),
                       "weaknesses": row["weaknesses"] or known.get("weaknesses", [])}
        if names:
            bosses[key]["aliases"] = names
            aliases.update((boss_key(alias), key) for alias in names)
        return key

    for boss in (previous.get("endgame") or {}).get("bosses", []):
        merge_boss(boss)
    known_boss_keys = set(bosses.keys())
    assault_warnings = []
    try:
        active = active_bosses(wiki, now, warnings=assault_warnings) or {}
        if assault_warnings:
            collected_warnings.extend(assault_warnings)
            source_health["catalogDeadlyAssault"] = {
                "status": "degraded", "source": ASSAULT_SOURCE, "fallbackUsed": not bool(active),
                "detail": "; ".join(assault_warnings[:3]),
            }
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
        if isinstance(error, HTTPError):
            error.close()
        detail = _format_error(error)
        record_warning(f"Deadly Assault: {detail} (preserved previous bosses)")
        source_health["catalogDeadlyAssault"] = {
            "status": "degraded", "source": ASSAULT_SOURCE, "fallbackUsed": True, "detail": detail,
        }
        active = {}
    new_active_boss_keys = set()
    for boss in active.values():
        merged_key = merge_boss(boss)
        if merged_key not in known_boss_keys:
            new_active_boss_keys.add(merged_key)
    endgame["bosses"] = list(bosses.values())
    endgame.setdefault("assaultLineups", [])
    endgame.setdefault("shiyuWindows", [])
    catalog = {**base, "endgame": endgame, "codes": list(codes)}
    if overrides is not None:
        if not isinstance(overrides, dict) or "generatedAt" in overrides:
            raise ValueError("overrides must be a JSON object without generatedAt")
        override_bosses = (overrides.get("endgame") or {}).get("bosses")
        if isinstance(override_bosses, dict) and isinstance(override_bosses.get("upsert"), list):
            for row in override_bosses["upsert"]:
                if isinstance(row, dict) and isinstance(row.get("name"), str):
                    new_active_boss_keys.discard(boss_key(row["name"]))
        elif isinstance(override_bosses, list):
            for row in override_bosses:
                if isinstance(row, dict) and isinstance(row.get("name"), str):
                    new_active_boss_keys.discard(boss_key(row["name"]))
        catalog = merge_patch(catalog, overrides)
    catalog["codes"] = sorted((row for row in catalog["codes"] if not row.get("expires") or iso_date(row["expires"]) > now),
                              key=lambda row: row["code"].casefold())
    catalog["endgame"]["bosses"].sort(key=lambda row: row["name"].casefold())
    verified_bosses = []
    portrait_degraded = []
    for boss in catalog["endgame"]["bosses"]:
        key = boss_key(boss["name"])
        if portrait := boss.get("portraitURL"):
            try:
                wiki.verify_portrait(portrait)
                verified_bosses.append(boss)
                continue
            except HTTPError as error:
                code = error.code
                detail = _format_error(error)
                error.close()
                if code not in DEAD_LINK_HTTP_CODES:
                    portrait_degraded.append(f"{boss['name']} ({detail})")
                    record_warning(f"Boss portrait check degraded for {boss['name']}: {detail} (preserved previous portraitURL)")
                    verified_bosses.append(boss)
                    continue
                try:
                    boss["portraitURL"] = wiki.boss_portrait(boss["name"])
                    verified_bosses.append(boss)
                    continue
                except (OSError, http.client.HTTPException, WikiResponseError) as lookup_error:
                    if isinstance(lookup_error, HTTPError):
                        lookup_error.close()
                    lookup_detail = _format_error(lookup_error)
                    portrait_degraded.append(f"{boss['name']} ({lookup_detail})")
                    record_warning(f"Boss portrait replacement failed for {boss['name']}: {lookup_detail} (preserved previous portraitURL)")
                    verified_bosses.append(boss)
                    continue
            except (OSError, http.client.HTTPException) as error:
                detail = _format_error(error)
                portrait_degraded.append(f"{boss['name']} ({detail})")
                record_warning(f"Boss portrait check degraded for {boss['name']}: {detail} (preserved previous portraitURL)")
                verified_bosses.append(boss)
                continue
            except ValueError:
                if portrait_url(portrait):
                    try:
                        boss["portraitURL"] = wiki.boss_portrait(boss["name"])
                        verified_bosses.append(boss)
                        continue
                    except (OSError, http.client.HTTPException, WikiResponseError) as lookup_error:
                        if isinstance(lookup_error, HTTPError):
                            lookup_error.close()
                        lookup_detail = _format_error(lookup_error)
                        portrait_degraded.append(f"{boss['name']} ({lookup_detail})")
                        record_warning(
                            f"Boss portrait replacement failed for {boss['name']}: {lookup_detail} (preserved previous portraitURL)"
                        )
                        verified_bosses.append(boss)
                        continue
        try:
            boss["portraitURL"] = wiki.boss_portrait(boss["name"])
            verified_bosses.append(boss)
        except (OSError, http.client.HTTPException, WikiResponseError) as error:
            if isinstance(error, HTTPError):
                error.close()
            if key in new_active_boss_keys:
                detail = _format_error(error)
                portrait_degraded.append(f"{boss['name']} ({detail})")
                record_warning(f"Skipped newly discovered boss {boss['name']} after portrait lookup error: {detail}")
                continue
            raise
    catalog["endgame"]["bosses"] = verified_bosses
    if portrait_degraded:
        source_health["catalogPortraits"] = {
            "status": "degraded", "source": PORTRAIT_SOURCE, "fallbackUsed": True,
            "detail": f"preserved previous portraits for {len(portrait_degraded)} boss(es)",
        }
    floor = max(base_date, previous_date)
    if content(catalog) != content(previous):
        floor = max(floor, now)
    catalog["generatedAt"] = timestamp(floor)
    validate(catalog)
    if not allow_shrink:
        check_floors(catalog, base, previous)
    return catalog


def write_json_atomic(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="\n", dir=path.parent, delete=False
        ) as output:
            tmp_path = Path(output.name)
            json.dump(payload, output, ensure_ascii=False, indent=2, sort_keys=True, allow_nan=False)
            output.write("\n")
        tmp_path.replace(path)
    except BaseException:
        if tmp_path is not None:
            tmp_path.unlink(missing_ok=True)
        raise


def main():
    parser = argparse.ArgumentParser(description="Build the StationCore OTA catalog.")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--base", type=Path, default=BASE)
    parser.add_argument("--previous", type=Path, help="Last published catalog, if present.")
    parser.add_argument("--overrides", type=Path, help="JSON merge patch. Inventory arrays also accept {\"upsert\": [rows]}.")
    parser.add_argument("--diff-report", type=Path, help="Write a Markdown summary against the previous catalog or base.")
    parser.add_argument("--health-report", type=Path, help="Write JSON upstream health and warnings summary.")
    parser.add_argument("--allow-shrink", action="store_true", help="Permit reviewed inventory removals.")
    parser.add_argument("--at", type=iso_date, help="UTC reference time for reproducible fixture runs.")
    parser.add_argument("--offline-fixtures", type=Path,
                        help="Directory with redemption-code.wiki, deadly-assault-rotations.json, and deadly-assault-YYYY-MM-DD.wiki.")
    args = parser.parse_args()
    reserved = {path.resolve() for path in (args.output, args.base, args.previous, args.overrides) if path}
    if args.diff_report and args.diff_report.resolve() in reserved:
        parser.error("--diff-report must have its own output path")
    if args.health_report and args.health_report.resolve() in reserved:
        parser.error("--health-report must have its own output path")
    try:
        base = read_json(args.base)
        previous = read_json(args.previous) if args.previous else base
        warnings = []
        health = {}
        catalog = build(base, previous, Wiki(args.offline_fixtures), args.at or datetime.now(UTC).replace(microsecond=0),
                        overrides=read_json(args.overrides) if args.overrides else None, allow_shrink=args.allow_shrink,
                        warnings=warnings, health=health)
        if args.diff_report:
            args.diff_report.parent.mkdir(parents=True, exist_ok=True)
            args.diff_report.write_text(
                diff_report(previous, catalog, args.allow_shrink, warnings=warnings),
                encoding="utf-8",
                newline="\n",
            )
        if args.health_report:
            write_json_atomic(args.health_report, {"health": health, "warnings": warnings})
        write_json_atomic(args.output, catalog)
    except (OSError, http.client.HTTPException, ValueError, TypeError, KeyError) as error:
        if args.diff_report:
            args.diff_report.parent.mkdir(parents=True, exist_ok=True)
            args.diff_report.write_text(
                f"## OTA catalog publication blocked\n\n{error}\n",
                encoding="utf-8",
                newline="\n",
            )
        parser.exit(1, f"catalog: {error}\n")


if __name__ == "__main__":
    main()
