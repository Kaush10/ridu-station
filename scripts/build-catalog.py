#!/usr/bin/env python3

import argparse
from collections import Counter
from datetime import date, datetime, timedelta, timezone
import html
import json
from pathlib import Path
import re
import sys
import tempfile
from urllib.error import HTTPError
from urllib.parse import parse_qsl, quote, urlencode, urlsplit
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"
WIKI = "https://zenless-zone-zero.fandom.com"
CODE_SOURCE = f"{WIKI}/wiki/Redemption_Code"
UTC = timezone.utc
REGIONS = {"NA": "prod_gf_us", "EU": "prod_gf_eu", "SEA": "prod_gf_jp", "SAR": "prod_gf_sg"}
SERVER_OFFSETS = (-5, 1, 8)
CYCLE_PREFIX = "Deadly Assault/"
CODE_PATTERN = re.compile(r"[A-Za-z0-9]{3,64}")
DATE_PATTERN = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2})")
MARKUP_TOKEN = re.compile(r"\{\{|\}\}|\[\[|\]\]|\|")
WEAKNESSES = {name.casefold(): name for name in ("Physical", "Fire", "Ice", "Electric", "Ether", "Wind", "Lumiflux")}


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
    parts = urlsplit(value)
    return parts.scheme == "https" and bool(parts.hostname and parts.path.strip("/")) and parts.username is None


def validate(catalog, *, legacy_portraits=False):
    if type(catalog["schemaVersion"]) is not int or catalog["schemaVersion"] != 1:
        raise ValueError("unsupported schemaVersion")
    generated_at = iso_date(catalog["generatedAt"])
    agents = unique(catalog["agents"], "id", "agent ID", numeric=True)
    unique(catalog["wEngines"], "id", "W-Engine ID", numeric=True)
    unique(catalog["bangboos"], "id", "Bangboo ID", numeric=True, optional=True)
    unique(catalog["discSets"], "id", "disc set ID", numeric=True)
    for key in ("agents", "wEngines", "bangboos", "discSets"):
        unique(catalog[key], "name", f"{key} name")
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
        if not entry["regions"] or not set(entry["regions"]).issubset(REGIONS.values()):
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


class Wiki:
    def __init__(self, fixtures):
        self.fixtures = fixtures

    @staticmethod
    def request(**params):
        query = urlencode({"format": "json", **params}, quote_via=quote)
        req = Request(f"{WIKI}/api.php?{query}", headers={
            "Accept": "application/json",
            "User-Agent": "RiduStation/1.0 (github.com/Kaush10/ridu-station)",
        })
        with urlopen(req, timeout=15) as response:
            payload = json.load(response)
        if "error" in payload:
            raise ValueError(f"Wiki API returned {payload['error']['code']}")
        return payload

    def article(self, title, fixture):
        if self.fixtures is not None:
            return (self.fixtures / fixture).read_text(encoding="utf-8")
        return self.request(action="parse", page=title, prop="wikitext", redirects=1)["parse"]["wikitext"]["*"]

    def verify_portrait(self, url):
        if not portrait_url(url):
            raise ValueError(f"invalid portrait URL: {url!r}")
        if self.fixtures is None:
            with urlopen(Request(url, method="HEAD"), timeout=15) as response:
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
        pages = data["query"]["pages"].values()
        url = next((info["url"] for page in pages for info in page.get("imageinfo", [])), None)
        if url and urlsplit(url).hostname == "static.wikia.nocookie.net":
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


def code_snapshot(wiki, previous, now):
    article = clean_markup(wiki.article("Redemption Code", "redemption-code.wiki"))
    rows = templates(article, "Redemption Code Row")
    if not rows:
        raise ValueError("no redemption code rows")
    incomplete = len(rows) != len(re.findall(r"\{\{\s*Redemption[ _]Code[ _]Row\b", article, re.I))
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
            print(f"Redemption Code row {code or '(unknown)'}: {error}", file=sys.stderr)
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


def active_bosses(wiki, now):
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
                values = [WEAKNESSES[wiki_text(part).casefold()] for part in re.split(r"[,;/]", weakness)
                          if wiki_text(part).casefold() in WEAKNESSES]
                boss = bosses.setdefault(boss_key(name), {"name": name, "weaknesses": []})
                if display != name and display not in boss.get("aliases", []):
                    boss.setdefault("aliases", []).append(display)
                boss["weaknesses"] = list(dict.fromkeys(boss["weaknesses"] + values))
            if not bosses:
                raise ValueError("no usable Deadly Assault stages")
            return bosses
        except (OSError, ValueError, KeyError, TypeError) as error:
            print(f"{title}: {error}", file=sys.stderr)
    return None


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def content(catalog):
    return {key: value for key, value in catalog.items() if key != "generatedAt"}


def build(base, previous, wiki, now):
    base_date = validate(base)
    previous_date = validate(previous, legacy_portraits=True)
    codes = previous["codes"]
    try:
        codes = code_snapshot(wiki, codes, now)
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Redemption Code: {error}", file=sys.stderr)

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

    for boss in (previous.get("endgame") or {}).get("bosses", []):
        merge_boss(boss)
    try:
        active = active_bosses(wiki, now) or {}
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Deadly Assault: {error}", file=sys.stderr)
        active = {}
    for boss in active.values():
        merge_boss(boss)
    for boss in bosses.values():
        if portrait := boss.get("portraitURL"):
            try:
                wiki.verify_portrait(portrait)
                continue
            except HTTPError as error:
                error.close()
            except ValueError:
                pass
        boss["portraitURL"] = wiki.boss_portrait(boss["name"])
    endgame["bosses"] = sorted(bosses.values(), key=lambda row: row["name"].casefold())
    endgame.setdefault("assaultLineups", [])
    endgame.setdefault("shiyuWindows", [])

    catalog = {**base, "endgame": endgame,
               "codes": sorted((row for row in codes if not row.get("expires") or iso_date(row["expires"]) > now),
                               key=lambda row: row["code"].casefold())}
    floor = max(base_date, previous_date)
    if content(catalog) != content(previous):
        floor = max(floor, now)
    catalog["generatedAt"] = timestamp(floor)
    validate(catalog)
    return catalog


def main():
    parser = argparse.ArgumentParser(description="Build the StationCore OTA catalog.")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--base", type=Path, default=BASE)
    parser.add_argument("--previous", type=Path, help="Last published catalog, if present.")
    parser.add_argument("--at", type=iso_date, help="UTC reference time for reproducible fixture runs.")
    parser.add_argument("--offline-fixtures", type=Path,
                        help="Directory with redemption-code.wiki, deadly-assault-rotations.json, and deadly-assault-YYYY-MM-DD.wiki.")
    args = parser.parse_args()
    try:
        base = read_json(args.base)
        previous = read_json(args.previous) if args.previous else base
        catalog = build(base, previous, Wiki(args.offline_fixtures), args.at or datetime.now(UTC).replace(microsecond=0))
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=args.output.parent, delete=False) as output:
            json.dump(catalog, output, ensure_ascii=False, indent=2, sort_keys=True, allow_nan=False)
            output.write("\n")
        Path(output.name).replace(args.output)
    except (OSError, ValueError, TypeError, KeyError) as error:
        parser.exit(1, f"catalog: {error}\n")


if __name__ == "__main__":
    main()
