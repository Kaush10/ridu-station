#!/usr/bin/env python3
"""Build and validate Ridu Station's companion OTA artifacts."""

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import http.client
import json
from pathlib import Path
import re
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode, urlsplit
import urllib.request
from urllib.request import Request

ROOT = Path(__file__).resolve().parent.parent
BUNDLED_CATALOG = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"
BUNDLED_EVENTS = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/events-zzz-en-US.json"
BUNDLED_BANNERS = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/banners-fandom.json"
BUNDLED_CODEX_ART = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Catalog/codex-art-sources.json"
BUNDLED_ENKA_DIR = ROOT / "Packages/StationCore/Sources/StationCore/Bundled/Enka"
DEFAULT_STATUS_CONFIG = ROOT / "catalog/status.json"
DEFAULT_ART_OVERRIDES = ROOT / "catalog/art-overrides.json"

UTC = timezone.utc
USER_AGENT = "RiduStation/1.0 (github.com/Kaush10/ridu-station)"
RETRYABLE_HTTP_CODES = frozenset({408, 429, 500, 502, 503, 504})
DEFAULT_MAX_ATTEMPTS = 3
DEFAULT_BASE_BACKOFF = 1.0
MAX_RETRY_AFTER = 10.0

EVENTS_URL = "https://starrailassistant.top/api/v1/activity/zzz-en-US.json"
WIKI_API_URL = "https://zenless-zone-zero.fandom.com/api.php"
BANNERS_CATEGORY = "Category:Signal Searches by Date Descending"
BANNERS_SOURCE = "https://zenless-zone-zero.fandom.com/wiki/Category:Signal_Searches_by_Date_Descending"
BANNERS_PAGE_LIMIT = 16

ENKA_API_DOCS_BASE = "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/"
ENKA_PY_ASSETS_BASE = "https://raw.githubusercontent.com/seriaati/enka-py-assets/main/data/zzz/"
ENKA_ASSET_HOST = "https://enka.network"
ENKA_TABLES = (
    ("avatars", ENKA_API_DOCS_BASE),
    ("weapons", ENKA_API_DOCS_BASE),
    ("equipments", ENKA_API_DOCS_BASE),
    ("locs", ENKA_API_DOCS_BASE),
    ("property", ENKA_API_DOCS_BASE),
    ("weapon_level", ENKA_PY_ASSETS_BASE),
    ("weapon_star", ENKA_PY_ASSETS_BASE),
    ("equipment_level", ENKA_PY_ASSETS_BASE),
)
ENKA_TABLE_NAMES = tuple(name for name, _ in ENKA_TABLES)
ENKA_LARGEST_NUMBER = 1_000_000
ENKA_LARGEST_GROWTH = 10_000_000
ENKA_VALID_RARITIES = frozenset({2, 3, 4})
ENKA_PROMOTION_COUNT = 6
ENKA_CORE_ENHANCEMENT_COUNT = 7

DATE_PATTERN = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2})")
WALL_CLOCK_PATTERN = re.compile(r"^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})$")
OFFSET_PATTERN = re.compile(r"^(GMT|UTC)([+-])(\d{1,2})$")
SEMVER_PATTERN = re.compile(r"^\d+\.\d+(?:\.\d+)?$")
BANNER_VERSION_PATTERN = re.compile(r"^\d+\.\d+$")
SERVER_OFFSETS_HOURS = (-5, 1, 8)

DOUBLE_DROP_TARGETS = (
    ("doubleDrop:areaPatrol", "area patrol"),
    ("doubleDrop:combatSimulation", "combat simulation"),
    ("doubleDrop:routineCleanup", "routine cleanup"),
)
EVENT_KIND_KEYWORDS = (
    ("login", ("log in",)),
    ("shop", ("shop", "store", "exchange", "purchase", "discount")),
    ("combat", ("challenge", "combat", "battle", "leaderboard")),
    ("minigame", ("minigame", "mini-game", "tycoon")),
    ("story", ("missions", "commissions", "story")),
)
VALID_EVENT_KINDS = frozenset(
    {kind for kind, _ in DOUBLE_DROP_TARGETS}
    | {kind for kind, _ in EVENT_KIND_KEYWORDS}
    | {"other"}
)
REWARD_FILLER = frozenset({"more", "more rewards", "other rewards", "rewards"})
REWARD_VERB = re.compile(r"\b(?:obtain|earn|receive)\s+")
VALID_SEVERITIES = frozenset({"info", "warning", "critical"})
VALID_HEALTH_STATUSES = frozenset({"ok", "degraded", "disabled"})

ART_SECTIONS = (
    "agents",
    "wEngines",
    "bangboos",
    "discSets",
    "bosses",
    "attributes",
    "specialties",
    "factions",
    "materials",
)

DEFAULT_FEATURE_FLAGS = {
    "useOTACatalog": True,
    "useOTAEvents": True,
    "useOTABanners": True,
    "useOTAEnkaTables": True,
    "useOTAArtManifest": True,
    "directEventsScraperEnabled": False,
    "directBannersScraperEnabled": False,
    "directEnkaTablesEnabled": True,
    "eventsScraperEnabled": True,
    "bannersScraperEnabled": True,
    "enkaScraperEnabled": True,
}


def iso_date(text):
    if not isinstance(text, str) or not DATE_PATTERN.fullmatch(text):
        raise ValueError(f"invalid ISO-8601 date: {text!r}")
    return datetime.fromisoformat(text.replace("Z", "+00:00")).astimezone(UTC)


def timestamp(value):
    return value.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")


def parse_wall_clock(text):
    if not isinstance(text, str):
        raise ValueError(f"invalid wall-clock timestamp: {text!r}")
    match = WALL_CLOCK_PATTERN.fullmatch(text.strip())
    if not match:
        raise ValueError(f"invalid wall-clock timestamp: {text!r}")
    year, month, day, hour, minute, second = (int(part) for part in match.groups())
    dt = datetime(year, month, day, hour, minute, second, tzinfo=UTC)
    return dt, dt.strftime("%Y-%m-%dT%H:%M:%S")


def parse_offset_hours(text):
    if text is None:
        return None
    if not isinstance(text, str):
        raise ValueError(f"invalid time offset: {text!r}")
    cleaned = text.strip()
    if not cleaned:
        return None
    match = OFFSET_PATTERN.fullmatch(cleaned)
    if not match:
        raise ValueError(f"invalid time offset: {text!r}")
    hours = int(match[3])
    if hours > 14:
        raise ValueError(f"out-of-range time offset: {text!r}")
    return hours if match[2] == "+" else -hours


def valid_https_url(value, *, allow_root=False):
    if not isinstance(value, str) or not value or any(ch.isspace() for ch in value):
        return False
    try:
        parts = urlsplit(value)
        _ = parts.port
    except ValueError:
        return False
    if parts.scheme != "https" or not parts.hostname:
        return False
    if not allow_root and not parts.path.strip("/"):
        return False
    if parts.username is not None or parts.password is not None:
        return False
    if ".." in parts.path.split("/"):
        return False
    return True


def read_json(path):
    def no_duplicates(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"duplicate JSON key in {path.name}: {key}")
            result[key] = value
        return result

    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=no_duplicates)


def canonical_json(payload):
    return json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True, allow_nan=False) + "\n"


def write_json_atomic(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="\n", dir=path.parent, delete=False
        ) as handle:
            tmp_path = Path(handle.name)
            handle.write(canonical_json(payload))
        tmp_path.replace(path)
    except BaseException:
        if tmp_path is not None:
            tmp_path.unlink(missing_ok=True)
        raise


def content_without_generated_at(doc):
    return {key: value for key, value in doc.items() if key != "generatedAt"}


def resolve_generated_at(doc, previous, now, *, floor=None):
    baseline = floor
    if previous is not None and isinstance(previous.get("generatedAt"), str):
        prev_date = iso_date(previous["generatedAt"])
        baseline = prev_date if baseline is None else max(baseline, prev_date)
    if previous is not None and content_without_generated_at(doc) == content_without_generated_at(previous):
        return timestamp(baseline or now)
    chosen = now if baseline is None else max(baseline, now)
    return timestamp(chosen)


def sha256_payload(payload):
    return hashlib.sha256(canonical_json(payload).encode("utf-8")).hexdigest()


def _format_error(error):
    if isinstance(error, HTTPError):
        return f"HTTP {error.code}: {error.reason}"
    return str(error)


def _version_tuple(version_str):
    parts = []
    for piece in str(version_str).split("."):
        if piece.isdigit():
            parts.append(int(piece))
        else:
            return None
    return tuple(parts) if parts else None


class Fetcher:
    def __init__(self, fixtures=None, *, max_attempts=DEFAULT_MAX_ATTEMPTS,
                 base_backoff=DEFAULT_BASE_BACKOFF, timeout=20, sleep=time.sleep):
        if max_attempts < 1:
            raise ValueError("max_attempts must be at least 1")
        self.fixtures = Path(fixtures) if fixtures is not None else None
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

    def fetch_json(self, url, fixture_candidates):
        if self.fixtures is not None:
            for candidate in fixture_candidates:
                path = self.fixtures / candidate
                if path.is_file():
                    raw = path.read_text(encoding="utf-8")
                    return self._parse_json_text(raw, str(path))
            raise FileNotFoundError(f"missing offline fixture: {fixture_candidates[0]}")
        req = Request(url, headers={
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        })
        raw = self._read_with_retry(req).decode("utf-8", errors="replace")
        return self._parse_json_text(raw, url)

    @staticmethod
    def _parse_json_text(raw, label):
        stripped = raw.lstrip()
        if not stripped:
            raise ValueError(f"empty response from {label}")
        if stripped.startswith("<"):
            raise ValueError(f"HTML response instead of JSON from {label}")
        try:
            return json.loads(raw)
        except json.JSONDecodeError as error:
            raise ValueError(f"malformed JSON from {label}: {error}") from error


# ---------------------------------------------------------------------------
# Events (`events-v1.json`)
# ---------------------------------------------------------------------------

def classify_event_kind(name, summary):
    text = f"{name} {summary}".lower()
    if "doubled" in text or "bounty:" in name.lower():
        for kind, needle in DOUBLE_DROP_TARGETS:
            if needle in text:
                return kind
        return "other"
    for kind, keywords in EVENT_KIND_KEYWORDS:
        if any(word in text for word in keywords):
            return kind
    return "other"


def _starts_sentence(chars, index):
    if index >= len(chars) or not chars[index].isspace():
        return False
    while index < len(chars) and chars[index].isspace():
        index += 1
    if index >= len(chars):
        return True
    return chars[index].isupper() or chars[index] in "\"\u201c"


def _clause_items(clause):
    items = []
    current = []
    quoted = False
    for index, ch in enumerate(clause):
        nxt = clause[index + 1] if index + 1 < len(clause) else None
        if ch in "\"\u201c\u201d":
            quoted = not quoted
        if not quoted and ch in ".!" and (nxt is None or _starts_sentence(clause, index + 1)):
            break
        if not quoted and ch == "," and nxt is not None and nxt.isspace():
            items.append("".join(current))
            current = []
        else:
            current.append(ch)
    items.append("".join(current))
    return items


def extract_event_rewards(summary):
    match = REWARD_VERB.search(summary)
    if not match:
        return []
    clause = summary[match.end():].replace(',"', '",').replace(",\u201d", "\u201d,")
    rewards = []
    for item in _clause_items(clause):
        text = item.strip()
        for prefix in ("and ", "the ", "a ", "an "):
            if text.startswith(prefix):
                text = text[len(prefix):]
        if text.endswith(" as rewards"):
            text = text[:-len(" as rewards")]
        if text and text not in REWARD_FILLER:
            rewards.append(text)
    return rewards


def normalize_events_payload(raw, *, source=EVENTS_URL, warnings=None):
    if not isinstance(raw, dict):
        raise ValueError("events payload must be a JSON object")
    version = raw.get("version")
    version_name = raw.get("versionName")
    if not isinstance(version, str) or not version.strip():
        raise ValueError("events payload missing version")
    if not isinstance(version_name, str) or not version_name.strip():
        raise ValueError("events payload missing versionName")
    start_dt, start_str = parse_wall_clock(raw.get("startTime"))
    end_dt, end_str = parse_wall_clock(raw.get("endTime"))
    if start_dt >= end_dt:
        raise ValueError("events version window ends before it starts")
    cover = raw.get("cover")
    if isinstance(cover, str) and not cover.strip():
        cover = None
    if cover is not None and not valid_https_url(cover):
        if warnings is not None:
            warnings.append(f"Events: ignored non-HTTPS version cover URL {cover!r}")
        cover = None
    raw_activities = raw.get("activities")
    if not isinstance(raw_activities, list) or not raw_activities:
        raise ValueError("events payload has no activities")

    seen_ids = set()
    activities = []
    malformed = 0
    for item in raw_activities:
        if not isinstance(item, dict):
            malformed += 1
            continue
        name = item.get("name")
        if not isinstance(name, str) or not name.strip():
            malformed += 1
            continue
        name = name.strip()
        try:
            a_start_dt, a_start_str = parse_wall_clock(item.get("startTime"))
            a_end_dt, a_end_str = parse_wall_clock(item.get("endTime"))
        except ValueError:
            malformed += 1
            continue
        if a_start_dt >= a_end_dt:
            malformed += 1
            continue
        description = item.get("description")
        description = description.strip() if isinstance(description, str) else ""
        a_cover = item.get("cover")
        if isinstance(a_cover, str) and not a_cover.strip():
            a_cover = None
        if a_cover is not None and not valid_https_url(a_cover):
            if warnings is not None:
                warnings.append(f"Events: ignored invalid cover URL for {name!r}")
            a_cover = None
        event_id = f"{name}@{a_start_str.replace('T', ' ')}"
        if event_id in seen_ids:
            continue
        seen_ids.add(event_id)
        activities.append({
            "id": event_id,
            "name": name,
            "description": description,
            "startTime": a_start_str,
            "endTime": a_end_str,
            "cover": a_cover,
            "kind": classify_event_kind(name, description),
            "rewards": extract_event_rewards(description),
        })
    if not activities:
        raise ValueError("events payload contained zero valid activities")
    if malformed and malformed * 2 > len(raw_activities):
        raise ValueError(f"events payload had too many malformed activities ({malformed}/{len(raw_activities)})")
    if malformed and warnings is not None:
        warnings.append(f"Events: skipped {malformed} malformed activity row(s)")
    activities.sort(key=lambda row: (row["startTime"], row["endTime"], row["name"].casefold()))
    return {
        "schemaVersion": 1,
        "source": source,
        "version": version.strip(),
        "versionName": version_name.strip(),
        "startTime": start_str,
        "endTime": end_str,
        "cover": cover,
        "activities": activities,
    }


def validate_events_artifact(doc, *, floor=None, allow_shrink=False):
    if not isinstance(doc, dict):
        raise ValueError("events artifact must be a JSON object")
    if type(doc.get("schemaVersion")) is not int or doc["schemaVersion"] != 1:
        raise ValueError("unsupported events schemaVersion")
    iso_date(doc.get("generatedAt"))
    if not valid_https_url(doc.get("source")):
        raise ValueError("invalid events source URL")
    if not isinstance(doc.get("version"), str) or not doc["version"].strip():
        raise ValueError("invalid events version")
    if not isinstance(doc.get("versionName"), str) or not doc["versionName"].strip():
        raise ValueError("invalid events versionName")
    start_dt, _ = parse_wall_clock(doc.get("startTime"))
    end_dt, _ = parse_wall_clock(doc.get("endTime"))
    if start_dt >= end_dt:
        raise ValueError("events version window ends before it starts")
    if doc.get("cover") is not None and not valid_https_url(doc["cover"]):
        raise ValueError("invalid events version cover URL")
    activities = doc.get("activities")
    if not isinstance(activities, list) or not activities:
        raise ValueError("events activities must be a non-empty array")
    seen = set()
    for row in activities:
        if not isinstance(row, dict):
            raise ValueError("event activity must be an object")
        eid = row.get("id")
        if not isinstance(eid, str) or not eid.strip() or eid in seen:
            raise ValueError(f"invalid or duplicate event id: {eid!r}")
        seen.add(eid)
        if not isinstance(row.get("name"), str) or not row["name"].strip():
            raise ValueError(f"invalid event name for {eid}")
        if not isinstance(row.get("description"), str):
            raise ValueError(f"invalid event description for {eid}")
        a_start, _ = parse_wall_clock(row.get("startTime"))
        a_end, _ = parse_wall_clock(row.get("endTime"))
        if a_start >= a_end:
            raise ValueError(f"invalid event window for {eid}")
        if row.get("cover") is not None and not valid_https_url(row["cover"]):
            raise ValueError(f"invalid event cover URL for {eid}")
        if row.get("kind") not in VALID_EVENT_KINDS:
            raise ValueError(f"invalid event kind for {eid}: {row.get('kind')!r}")
        rewards = row.get("rewards")
        if not isinstance(rewards, list) or not all(isinstance(r, str) and r for r in rewards):
            raise ValueError(f"invalid event rewards for {eid}")
    if floor is not None and not allow_shrink:
        cur_ver = _version_tuple(doc["version"])
        prev_ver = _version_tuple(floor["version"])
        if cur_ver is not None and prev_ver is not None and cur_ver < prev_ver:
            raise ValueError(f"events version regressed from {floor['version']} to {doc['version']}")
        if doc["version"] == floor["version"]:
            min_allowed = max(1, len(floor["activities"]) // 2)
            if len(activities) < min_allowed:
                raise ValueError(
                    f"events activity count shrank abruptly for version {doc['version']} "
                    f"({len(activities)} < {min_allowed})"
                )


def build_events(fetcher, bundled_raw, previous, now, *, allow_shrink=False, enabled=True, warnings=None):
    collected = warnings if warnings is not None else []
    seed = normalize_events_payload(bundled_raw)
    seed["generatedAt"] = timestamp(now)
    if previous is not None:
        validate_events_artifact(previous)
        fallback = dict(previous)
    else:
        fallback = seed

    if not enabled:
        health = {"status": "disabled", "source": EVENTS_URL, "fallbackUsed": True,
                  "detail": "disabled via featureFlags.eventsScraperEnabled"}
        validate_events_artifact(fallback)
        return fallback, health

    try:
        live_warnings = []
        live_raw = fetcher.fetch_json(EVENTS_URL, ("events-zzz-en-US.json", "events.json"))
        normalized = normalize_events_payload(live_raw, warnings=live_warnings)
        candidate = {**normalized, "generatedAt": resolve_generated_at(normalized, previous, now)}
        validate_events_artifact(candidate, floor=previous, allow_shrink=allow_shrink)
        collected.extend(live_warnings)
        health = {"status": "ok", "source": EVENTS_URL, "fallbackUsed": False}
        return candidate, health
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
        if isinstance(error, HTTPError):
            error.close()
        detail = _format_error(error)
        message = f"Events: {detail} (preserved previous snapshot)"
        collected.append(message)
        print(message, file=sys.stderr)
        health = {"status": "degraded", "source": EVENTS_URL, "fallbackUsed": True, "detail": detail}
        validate_events_artifact(fallback)
        return fallback, health


# ---------------------------------------------------------------------------
# Banners (`banners-v1.json`)
# ---------------------------------------------------------------------------

def _extract_wiki_template_fields(template_name, wikitext):
    marker = "{{" + template_name
    start = wikitext.find(marker)
    if start == -1:
        return {}
    end = wikitext.find("\n}}", start + len(marker))
    if end == -1:
        end = wikitext.find("}}", start + len(marker))
    if end == -1:
        return {}
    body = re.sub(r"<!--.*?-->", "", wikitext[start + len(marker):end], flags=re.S)
    fields = {}
    for line in body.splitlines():
        stripped = line.strip()
        if not stripped.startswith("|"):
            continue
        key, sep, value = stripped[1:].partition("=")
        if not sep:
            continue
        fields[key.strip()] = value.strip()
    return fields


def _banner_window_valid(start_dt, start_offset, end_dt, end_offset):
    for region_offset in SERVER_OFFSETS_HOURS:
        s_off = start_offset if start_offset is not None else region_offset
        e_off = end_offset if end_offset is not None else region_offset
        s_instant = start_dt - timedelta(hours=s_off)
        e_instant = end_dt - timedelta(hours=e_off)
        if s_instant >= e_instant:
            return False
    return True


def _recompute_banner_phases(banners):
    days_by_version = {}
    for banner in banners:
        day = banner["startTime"][:10]
        days_by_version.setdefault(banner["version"], set()).add(day)
    sorted_days = {ver: sorted(days) for ver, days in days_by_version.items()}
    result = []
    for banner in banners:
        day = banner["startTime"][:10]
        phase = sorted_days[banner["version"]].index(day) + 1
        result.append({**banner, "phase": phase})
    result.sort(key=lambda row: (row["startTime"], row["channel"], row["id"].casefold()))
    return result


def parse_banners_mediawiki(payload, *, source=BANNERS_SOURCE):
    if not isinstance(payload, dict):
        raise ValueError("banners response must be a JSON object")
    if "error" in payload:
        err = payload["error"]
        code = err.get("code", "unknown") if isinstance(err, dict) else err
        raise ValueError(f"Wiki API returned {code}")
    query = payload.get("query")
    pages = query.get("pages") if isinstance(query, dict) else None
    if not isinstance(pages, list) or not pages:
        raise ValueError("banners response missing query.pages")

    drafts = {}
    for page in pages:
        if not isinstance(page, dict):
            continue
        title = page.get("title")
        revisions = page.get("revisions")
        if not isinstance(title, str) or not title.strip() or not isinstance(revisions, list) or not revisions:
            continue
        first_rev = revisions[0]
        slots = first_rev.get("slots") if isinstance(first_rev, dict) else None
        main_slot = slots.get("main") if isinstance(slots, dict) else None
        content = main_slot.get("content") if isinstance(main_slot, dict) else None
        if not isinstance(content, str) or not content:
            continue
        infobox = _extract_wiki_template_fields("Signal Search Infobox", content)
        pool = _extract_wiki_template_fields("Signal Search Pool", content)
        channel_type = infobox.get("type")
        if channel_type == "Exclusive Channel":
            channel = "exclusive"
            prefix = "agent"
        elif channel_type == "W-Engine Channel":
            channel = "wEngine"
            prefix = "w-engine"
        else:
            continue
        try:
            start_dt, start_str = parse_wall_clock(infobox.get("time_start"))
            end_dt, end_str = parse_wall_clock(infobox.get("time_end"))
        except ValueError:
            continue
        raw_start_off = infobox.get("time_start_offset")
        raw_end_off = infobox.get("time_end_offset")
        try:
            start_off_h = parse_offset_hours(raw_start_off) if raw_start_off else None
            start_off_str = raw_start_off.strip() if start_off_h is not None else None
        except ValueError:
            start_off_h, start_off_str = None, None
        try:
            end_off_h = parse_offset_hours(raw_end_off) if raw_end_off else None
            end_off_str = raw_end_off.strip() if end_off_h is not None else None
        except ValueError:
            end_off_h, end_off_str = None, None
        if not _banner_window_valid(start_dt, start_off_h, end_dt, end_off_h):
            continue
        history_match = re.search(r"\{\{Change History\|[^}]*\}\}", content)
        version_match = re.search(r"[0-9]+\.[0-9]+", history_match[0]) if history_match else None
        if not version_match:
            continue
        featured_s = [item.strip() for item in pool.get(f"{prefix}_S_F", "").split(";") if item.strip()]
        if not featured_s:
            continue
        featured_a = [item.strip() for item in pool.get(f"{prefix}_A_F", "").split(";") if item.strip()]
        banner_name = title.split("/", 1)[0].strip()
        drafts[title] = {
            "id": title,
            "name": banner_name,
            "channel": channel,
            "featuredS": featured_s,
            "featuredA": featured_a,
            "version": version_match[0],
            "phase": 1,
            "startTime": start_str,
            "startTimeOffset": start_off_str,
            "endTime": end_str,
            "endTimeOffset": end_off_str,
        }
    if not drafts:
        raise ValueError("no valid Signal Search banners found in MediaWiki response")
    return {
        "schemaVersion": 1,
        "source": source,
        "banners": _recompute_banner_phases(list(drafts.values())),
    }


def validate_banners_artifact(doc, *, floor=None, allow_shrink=False):
    if not isinstance(doc, dict):
        raise ValueError("banners artifact must be a JSON object")
    if type(doc.get("schemaVersion")) is not int or doc["schemaVersion"] != 1:
        raise ValueError("unsupported banners schemaVersion")
    iso_date(doc.get("generatedAt"))
    if not valid_https_url(doc.get("source")):
        raise ValueError("invalid banners source URL")
    banners = doc.get("banners")
    if not isinstance(banners, list) or not banners:
        raise ValueError("banners list must be non-empty")
    seen = set()
    for row in banners:
        if not isinstance(row, dict):
            raise ValueError("banner entry must be an object")
        bid = row.get("id")
        if not isinstance(bid, str) or not bid.strip() or bid in seen:
            raise ValueError(f"invalid or duplicate banner id: {bid!r}")
        seen.add(bid)
        if not isinstance(row.get("name"), str) or not row["name"].strip():
            raise ValueError(f"invalid banner name for {bid}")
        if row.get("channel") not in ("exclusive", "wEngine"):
            raise ValueError(f"invalid banner channel for {bid}: {row.get('channel')!r}")
        if not isinstance(row.get("featuredS"), list) or not row["featuredS"] or not all(
                isinstance(x, str) and x.strip() for x in row["featuredS"]):
            raise ValueError(f"invalid featuredS for {bid}")
        if not isinstance(row.get("featuredA"), list) or not all(
                isinstance(x, str) and x.strip() for x in row["featuredA"]):
            raise ValueError(f"invalid featuredA for {bid}")
        if not isinstance(row.get("version"), str) or not BANNER_VERSION_PATTERN.fullmatch(row["version"]):
            raise ValueError(f"invalid banner version for {bid}: {row.get('version')!r}")
        if type(row.get("phase")) is not int or row["phase"] < 1:
            raise ValueError(f"invalid banner phase for {bid}")
        start_dt, _ = parse_wall_clock(row.get("startTime"))
        end_dt, _ = parse_wall_clock(row.get("endTime"))
        start_off = parse_offset_hours(row.get("startTimeOffset"))
        end_off = parse_offset_hours(row.get("endTimeOffset"))
        if not _banner_window_valid(start_dt, start_off, end_dt, end_off):
            raise ValueError(f"invalid banner window for {bid}")
    if floor is not None and not allow_shrink:
        floor_ids = {row["id"] for row in floor["banners"]}
        missing = floor_ids - seen
        if missing:
            raise ValueError(f"banners removed previously known entries: {', '.join(sorted(missing))}")


def banners_api_url():
    query = urlencode({
        "action": "query",
        "format": "json",
        "formatversion": "2",
        "generator": "categorymembers",
        "gcmtitle": BANNERS_CATEGORY,
        "gcmlimit": str(BANNERS_PAGE_LIMIT),
        "prop": "revisions",
        "rvprop": "content",
        "rvslots": "main",
    }, quote_via=quote)
    return f"{WIKI_API_URL}?{query}"


def build_banners(fetcher, bundled_raw, previous, now, *, allow_shrink=False, enabled=True, warnings=None):
    collected = warnings if warnings is not None else []
    seed = parse_banners_mediawiki(bundled_raw)
    seed["generatedAt"] = timestamp(now)
    if previous is not None:
        validate_banners_artifact(previous)
        fallback = dict(previous)
    else:
        fallback = seed

    if not enabled:
        health = {"status": "disabled", "source": BANNERS_SOURCE, "fallbackUsed": True,
                  "detail": "disabled via featureFlags.bannersScraperEnabled"}
        validate_banners_artifact(fallback)
        return fallback, health

    try:
        live_raw = fetcher.fetch_json(banners_api_url(), ("banners-fandom.json", "banners.json"))
        parsed = parse_banners_mediawiki(live_raw)
        merged_by_id = {row["id"]: row for row in (previous["banners"] if previous else seed["banners"])}
        for row in parsed["banners"]:
            merged_by_id[row["id"]] = row
        merged = {
            "schemaVersion": 1,
            "source": BANNERS_SOURCE,
            "banners": _recompute_banner_phases(list(merged_by_id.values())),
        }
        candidate = {**merged, "generatedAt": resolve_generated_at(merged, previous, now)}
        validate_banners_artifact(candidate, floor=previous, allow_shrink=allow_shrink)
        health = {"status": "ok", "source": BANNERS_SOURCE, "fallbackUsed": False}
        return candidate, health
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
        if isinstance(error, HTTPError):
            error.close()
        detail = _format_error(error)
        message = f"Banners: {detail} (preserved previous snapshot)"
        collected.append(message)
        print(message, file=sys.stderr)
        health = {"status": "degraded", "source": BANNERS_SOURCE, "fallbackUsed": True, "detail": detail}
        validate_banners_artifact(fallback)
        return fallback, health


# ---------------------------------------------------------------------------
# Enka Tables (`enka-v1.json`)
# ---------------------------------------------------------------------------

def _is_int(value):
    return type(value) is int


def _fits_bound(value, limit=ENKA_LARGEST_NUMBER):
    return _is_int(value) and -limit <= value <= limit


def _is_numeric_key(key):
    return isinstance(key, str) and key.isascii() and key.isdigit()


def _validate_int_map(mapping, label, *, limit=ENKA_LARGEST_NUMBER):
    if not isinstance(mapping, dict):
        raise ValueError(f"{label} must be an object")
    for k, v in mapping.items():
        if not _is_numeric_key(k) or not _fits_bound(v, limit):
            raise ValueError(f"invalid entry in {label}: {k!r}={v!r}")


def normalize_enka_table(name, raw):
    if name == "locs":
        if not isinstance(raw, dict) or not isinstance(raw.get("en"), dict):
            raise ValueError("enka locs table missing 'en' dictionary")
        return {"en": {str(k): v for k, v in raw["en"].items() if isinstance(k, str) and isinstance(v, str)}}
    return raw


def validate_enka_table(name, data):
    if not isinstance(data, dict):
        raise ValueError(f"enka {name} must be a JSON object")
    if name == "avatars":
        if not data:
            raise ValueError("enka avatars table is empty")
        valid_count = 0
        for aid, row in data.items():
            if not _is_numeric_key(aid) or not isinstance(row, dict):
                raise ValueError(f"invalid avatar row key: {aid!r}")
            if not isinstance(row.get("Name"), str):
                raise ValueError(f"avatar {aid} missing Name")
            if not isinstance(row.get("ProfessionType"), str):
                raise ValueError(f"avatar {aid} missing ProfessionType")
            elements = row.get("ElementTypes")
            if not isinstance(elements, list) or not all(isinstance(e, str) for e in elements):
                raise ValueError(f"avatar {aid} invalid ElementTypes")
            _validate_int_map(row.get("BaseProps"), f"avatar {aid} BaseProps")
            _validate_int_map(row.get("GrowthProps"), f"avatar {aid} GrowthProps", limit=ENKA_LARGEST_GROWTH)
            promos = row.get("PromotionProps")
            cores = row.get("CoreEnhancementProps")
            if not isinstance(promos, list) or not isinstance(cores, list):
                raise ValueError(f"avatar {aid} missing progression tables")
            for idx, entry in enumerate(promos):
                _validate_int_map(entry, f"avatar {aid} PromotionProps[{idx}]")
            for idx, entry in enumerate(cores):
                _validate_int_map(entry, f"avatar {aid} CoreEnhancementProps[{idx}]")
            if (row["Name"] and row["ProfessionType"]
                    and len(promos) == ENKA_PROMOTION_COUNT
                    and len(cores) == ENKA_CORE_ENHANCEMENT_COUNT):
                valid_count += 1
        if valid_count == 0:
            raise ValueError("enka avatars table has zero agents matching progression counts")
    elif name == "weapons":
        if not data:
            raise ValueError("enka weapons table is empty")
        valid_count = 0
        for wid, row in data.items():
            if not _is_numeric_key(wid) or not isinstance(row, dict):
                raise ValueError(f"invalid weapon row key: {wid!r}")
            if not isinstance(row.get("ItemName"), str) or not row["ItemName"]:
                raise ValueError(f"weapon {wid} missing ItemName")
            rarity = row.get("Rarity")
            if not _is_int(rarity):
                raise ValueError(f"weapon {wid} invalid Rarity")
            for stat_key in ("MainStat", "SecondaryStat"):
                stat = row.get(stat_key)
                if not isinstance(stat, dict) or not _is_int(stat.get("PropertyId")) or not _fits_bound(stat.get("PropertyValue")):
                    raise ValueError(f"weapon {wid} invalid {stat_key}")
            if rarity in ENKA_VALID_RARITIES:
                valid_count += 1
        if valid_count == 0:
            raise ValueError("enka weapons table has zero supported rarity entries")
    elif name == "equipments":
        items = data.get("Items")
        suits = data.get("Suits")
        if not isinstance(items, dict) or not items:
            raise ValueError("enka equipments missing Items")
        if not isinstance(suits, dict) or not suits:
            raise ValueError("enka equipments missing Suits")
        valid_items = 0
        for iid, row in items.items():
            if not _is_numeric_key(iid) or not isinstance(row, dict):
                raise ValueError(f"invalid equipment item key: {iid!r}")
            if not _is_int(row.get("Rarity")) or not _is_int(row.get("SuitId")):
                raise ValueError(f"invalid equipment item {iid}")
            if row["Rarity"] in ENKA_VALID_RARITIES:
                valid_items += 1
        if valid_items == 0:
            raise ValueError("enka equipments has zero valid discs")
        for sid, row in suits.items():
            if not _is_numeric_key(sid) or not isinstance(row, dict):
                raise ValueError(f"invalid equipment suit key: {sid!r}")
            if not isinstance(row.get("Name"), str) or not row["Name"]:
                raise ValueError(f"equipment suit {sid} missing Name")
            _validate_int_map(row.get("SetBonusProps"), f"equipment suit {sid} SetBonusProps")
            icon = row.get("Icon")
            if icon is not None and not isinstance(icon, str):
                raise ValueError(f"equipment suit {sid} invalid Icon")
    elif name == "locs":
        english = data.get("en")
        if not isinstance(english, dict) or not english:
            raise ValueError("enka locs missing non-empty 'en' map")
        if not all(isinstance(k, str) and isinstance(v, str) for k, v in english.items()):
            raise ValueError("enka locs 'en' must map strings to strings")
    elif name == "property":
        if not data:
            raise ValueError("enka property table is empty")
        for pid, row in data.items():
            if not _is_numeric_key(pid) or not isinstance(row, dict) or not isinstance(row.get("Name"), str):
                raise ValueError(f"invalid property entry: {pid!r}")
    elif name in ("weapon_level", "equipment_level"):
        items = data.get("Items")
        if not isinstance(items, list) or not items:
            raise ValueError(f"enka {name} missing Items")
        valid_rows = 0
        for row in items:
            if not isinstance(row, dict):
                raise ValueError(f"enka {name} row must be an object")
            if not (_is_int(row.get("Rarity")) and _is_int(row.get("Level")) and _fits_bound(row.get("EnhanceRate"))):
                raise ValueError(f"enka {name} invalid row: {row!r}")
            if row["Rarity"] in ENKA_VALID_RARITIES:
                valid_rows += 1
        if valid_rows == 0:
            raise ValueError(f"enka {name} has zero supported rarity rows")
    elif name == "weapon_star":
        items = data.get("Items")
        if not isinstance(items, list) or not items:
            raise ValueError("enka weapon_star missing Items")
        valid_rows = 0
        for row in items:
            if not isinstance(row, dict):
                raise ValueError("enka weapon_star row must be an object")
            if not (_is_int(row.get("Rarity")) and _is_int(row.get("BreakLevel"))
                    and _fits_bound(row.get("StarRate")) and _fits_bound(row.get("RandRate"))):
                raise ValueError(f"enka weapon_star invalid row: {row!r}")
            if row["Rarity"] in ENKA_VALID_RARITIES:
                valid_rows += 1
        if valid_rows == 0:
            raise ValueError("enka weapon_star has zero supported rarity rows")
    else:
        raise ValueError(f"unknown enka table: {name}")


def check_enka_table_floor(name, candidate, floor, *, allow_shrink=False):
    if floor is None or allow_shrink:
        return
    if name in ("avatars", "weapons", "property"):
        missing = set(floor.keys()) - set(candidate.keys())
        if missing:
            sample = ", ".join(sorted(missing)[:6])
            raise ValueError(f"enka {name} shrank: removed {len(missing)} key(s) ({sample})")
    elif name == "equipments":
        missing_items = set(floor["Items"].keys()) - set(candidate["Items"].keys())
        if missing_items:
            sample = ", ".join(sorted(missing_items)[:6])
            raise ValueError(f"enka equipments.Items shrank: removed {len(missing_items)} key(s) ({sample})")
        missing_suits = set(floor["Suits"].keys()) - set(candidate["Suits"].keys())
        if missing_suits:
            sample = ", ".join(sorted(missing_suits)[:6])
            raise ValueError(f"enka equipments.Suits shrank: removed {len(missing_suits)} key(s) ({sample})")
    elif name == "locs":
        if len(candidate["en"]) < len(floor["en"]):
            raise ValueError(f"enka locs.en shrank ({len(candidate['en'])} < {len(floor['en'])})")
    elif name in ("weapon_level", "equipment_level"):
        floor_pairs = {(r["Rarity"], r["Level"]) for r in floor["Items"]}
        cand_pairs = {(r["Rarity"], r["Level"]) for r in candidate["Items"]}
        missing = floor_pairs - cand_pairs
        if missing:
            raise ValueError(f"enka {name} shrank: removed {len(missing)} level row(s)")
    elif name == "weapon_star":
        floor_pairs = {(r["Rarity"], r["BreakLevel"]) for r in floor["Items"]}
        cand_pairs = {(r["Rarity"], r["BreakLevel"]) for r in candidate["Items"]}
        missing = floor_pairs - cand_pairs
        if missing:
            raise ValueError(f"enka weapon_star shrank: removed {len(missing)} star row(s)")


def validate_enka_artifact(doc, *, floor=None, allow_shrink=False):
    if not isinstance(doc, dict):
        raise ValueError("enka artifact must be a JSON object")
    if type(doc.get("schemaVersion")) is not int or doc["schemaVersion"] != 1:
        raise ValueError("unsupported enka schemaVersion")
    iso_date(doc.get("generatedAt"))
    tables = doc.get("tables")
    if not isinstance(tables, dict):
        raise ValueError("enka artifact missing tables object")
    for name in ENKA_TABLE_NAMES:
        if name not in tables:
            raise ValueError(f"enka artifact missing table: {name}")
        validate_enka_table(name, tables[name])
        if floor is not None:
            check_enka_table_floor(name, tables[name], floor["tables"][name], allow_shrink=allow_shrink)


def load_bundled_enka_tables(enka_dir=BUNDLED_ENKA_DIR):
    tables = {}
    for name in ENKA_TABLE_NAMES:
        raw = read_json(enka_dir / f"{name}.json")
        normalized = normalize_enka_table(name, raw)
        validate_enka_table(name, normalized)
        tables[name] = normalized
    return tables


def build_enka(fetcher, bundled_tables, previous, now, *, allow_shrink=False, enabled=True, warnings=None):
    collected = warnings if warnings is not None else []
    sources = {
        "enkaApiDocs": ENKA_API_DOCS_BASE,
        "enkaPyAssets": ENKA_PY_ASSETS_BASE,
    }
    if previous is not None:
        validate_enka_artifact(previous)
        fallback_tables = previous["tables"]
    else:
        fallback_tables = bundled_tables

    if not enabled:
        base_doc = {"schemaVersion": 1, "sources": sources, "tables": fallback_tables}
        result = {**base_doc, "generatedAt": resolve_generated_at(base_doc, previous, now)}
        validate_enka_artifact(result)
        health = {"status": "disabled", "source": ENKA_API_DOCS_BASE, "fallbackUsed": True,
                  "detail": "disabled via featureFlags.enkaScraperEnabled"}
        return result, health

    final_tables = {}
    degraded_tables = []
    for name, base_url in ENKA_TABLES:
        url = f"{base_url}{name}.json"
        floor_table = fallback_tables[name]
        try:
            raw = fetcher.fetch_json(url, (f"enka/{name}.json", f"{name}.json"))
            normalized = normalize_enka_table(name, raw)
            validate_enka_table(name, normalized)
            check_enka_table_floor(name, normalized, bundled_tables[name], allow_shrink=allow_shrink)
            check_enka_table_floor(name, normalized, floor_table, allow_shrink=allow_shrink)
            final_tables[name] = normalized
        except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
            if isinstance(error, HTTPError):
                error.close()
            detail = _format_error(error)
            message = f"Enka {name}: {detail} (preserved previous table)"
            collected.append(message)
            print(message, file=sys.stderr)
            degraded_tables.append(f"{name}: {detail}")
            final_tables[name] = floor_table

    assembled = {"schemaVersion": 1, "sources": sources, "tables": final_tables}
    candidate = {**assembled, "generatedAt": resolve_generated_at(assembled, previous, now)}
    validate_enka_artifact(candidate, floor=previous, allow_shrink=allow_shrink)
    if degraded_tables:
        health = {
            "status": "degraded",
            "source": ENKA_API_DOCS_BASE,
            "fallbackUsed": True,
            "detail": "; ".join(degraded_tables[:4]),
        }
    else:
        health = {"status": "ok", "source": ENKA_API_DOCS_BASE, "fallbackUsed": False}
    return candidate, health


# ---------------------------------------------------------------------------
# Art Manifest (`art-manifest-v1.json`)
# ---------------------------------------------------------------------------

def _dedupe_fallbacks(primary, fallbacks):
    seen = {primary} if primary else set()
    result = []
    for url in fallbacks:
        if valid_https_url(url) and url not in seen:
            seen.add(url)
            result.append(url)
    return result


def _enka_ui_url(path):
    if not isinstance(path, str) or not path.startswith("/ui/zzz/") or ".." in path.split("/"):
        return None
    url = ENKA_ASSET_HOST + path
    return url if valid_https_url(url) else None


def _apply_art_overrides(manifest, overrides):
    if overrides is None:
        return
    if not isinstance(overrides, dict) or "generatedAt" in overrides or "schemaVersion" in overrides:
        raise ValueError("art overrides must be a JSON object without generatedAt or schemaVersion")
    if not overrides:
        return
    for section, patch in overrides.items():
        if section not in ART_SECTIONS:
            raise ValueError(f"unknown art manifest section in overrides: {section!r}")
        if not isinstance(patch, dict):
            raise ValueError(f"art overrides.{section} must be an object")
        target = manifest[section]
        for key, entry in patch.items():
            if entry is None:
                target.pop(key, None)
                continue
            if not isinstance(entry, dict):
                raise ValueError(f"art overrides.{section}[{key!r}] must be an object")
            if "fallbacks" in entry and entry["fallbacks"] is not None:
                raw_fallbacks = entry["fallbacks"]
                if not isinstance(raw_fallbacks, list) or not all(valid_https_url(u) for u in raw_fallbacks):
                    raise ValueError(f"invalid fallbacks in art overrides.{section}[{key!r}]")
            merged = dict(target.get(key, {}))
            for field, val in entry.items():
                if val is None:
                    merged.pop(field, None)
                else:
                    merged[field] = val
            merged["fallbacks"] = _dedupe_fallbacks(merged.get("url"), merged.get("fallbacks", []))
            target[key] = merged


def validate_art_manifest(doc, *, floor=None, allow_shrink=False):
    if not isinstance(doc, dict):
        raise ValueError("art manifest must be a JSON object")
    if type(doc.get("schemaVersion")) is not int or doc["schemaVersion"] != 1:
        raise ValueError("unsupported art manifest schemaVersion")
    iso_date(doc.get("generatedAt"))
    for section in ART_SECTIONS:
        entries = doc.get(section)
        if not isinstance(entries, dict) or not entries:
            raise ValueError(f"art manifest section {section} must be a non-empty object")
        for key, entry in entries.items():
            if not isinstance(key, str) or not key.strip() or not isinstance(entry, dict):
                raise ValueError(f"invalid art entry in {section}: {key!r}")
            if not valid_https_url(entry.get("url")):
                raise ValueError(f"invalid url in {section}[{key!r}]: {entry.get('url')!r}")
            fallbacks = entry.get("fallbacks")
            if not isinstance(fallbacks, list) or not all(valid_https_url(u) for u in fallbacks):
                raise ValueError(f"invalid fallbacks in {section}[{key!r}]")
            if section == "agents" and "circleIcon" in entry and entry["circleIcon"] is not None:
                if not valid_https_url(entry["circleIcon"]):
                    raise ValueError(f"invalid circleIcon in agents[{key!r}]")
            if section == "bangboos":
                if not isinstance(entry.get("name"), str) or not entry["name"].strip():
                    raise ValueError(f"missing name in bangboos[{key!r}]")
                if "icon" in entry and entry["icon"] is not None and not valid_https_url(entry["icon"]):
                    raise ValueError(f"invalid icon in bangboos[{key!r}]")
            if section == "bosses" and "aliases" in entry:
                aliases = entry["aliases"]
                if not isinstance(aliases, list) or not all(isinstance(a, str) and a.strip() for a in aliases):
                    raise ValueError(f"invalid aliases in bosses[{key!r}]")
    if floor is not None and not allow_shrink:
        for section in ART_SECTIONS:
            floor_entries = floor.get(section, {})
            new_entries = doc[section]
            if section == "bangboos":
                new_names = {entry["name"].casefold() for entry in new_entries.values()}
                missing = [
                    k for k, v in floor_entries.items()
                    if k not in new_entries and v.get("name", k).casefold() not in new_names
                ]
            else:
                missing = sorted(set(floor_entries.keys()) - set(new_entries.keys()))
            if missing:
                sample = ", ".join(missing[:6])
                raise ValueError(f"art manifest {section} removed {len(missing)} key(s) ({sample})")


def build_art_manifest(catalog, codex_art, enka_doc, previous, now, *, overrides=None, allow_shrink=False):
    if not isinstance(catalog, dict):
        raise ValueError("catalog must be a JSON object")
    if not isinstance(codex_art, dict):
        raise ValueError("codex art sources must be a JSON object")
    if previous is not None:
        validate_art_manifest(previous)

    manifest = {section: {} for section in ART_SECTIONS}
    if previous is not None:
        for section in ART_SECTIONS:
            for key, entry in previous[section].items():
                manifest[section][key] = dict(entry)

    # 1. Seed static codex categories from bundled codex-art-sources.json
    for section in ("attributes", "specialties", "factions", "materials"):
        for name, url in sorted((codex_art.get(section) or {}).items()):
            if not valid_https_url(url):
                continue
            prev_entry = manifest[section].get(name, {})
            fallbacks = _dedupe_fallbacks(url, prev_entry.get("fallbacks", []))
            manifest[section][name] = {"url": url, "fallbacks": fallbacks}

    # 2. Agents from catalog + any new Enka avatar icon paths
    for agent in catalog.get("agents", []):
        aid = str(agent["id"])
        portrait = agent.get("portrait")
        circle = agent.get("circleIcon")
        if not valid_https_url(portrait):
            continue
        prev_entry = manifest["agents"].get(aid, {})
        entry = {
            "url": portrait,
            "fallbacks": _dedupe_fallbacks(portrait, prev_entry.get("fallbacks", [])),
        }
        if valid_https_url(circle):
            entry["circleIcon"] = circle
        elif valid_https_url(prev_entry.get("circleIcon")):
            entry["circleIcon"] = prev_entry["circleIcon"]
        manifest["agents"][aid] = entry
    for aid, row in (enka_doc.get("tables", {}).get("avatars") or {}).items():
        if aid in manifest["agents"]:
            continue
        portrait = _enka_ui_url(row.get("Image"))
        circle = _enka_ui_url(row.get("CircleIcon"))
        primary = portrait or circle
        if primary:
            entry = {"url": primary, "fallbacks": []}
            if circle:
                entry["circleIcon"] = circle
            manifest["agents"][aid] = entry

    # 3. W-Engines from catalog + any new Enka weapon icon paths
    for engine in catalog.get("wEngines", []):
        wid = str(engine["id"])
        icon = engine.get("icon")
        if not valid_https_url(icon):
            continue
        prev_entry = manifest["wEngines"].get(wid, {})
        manifest["wEngines"][wid] = {
            "url": icon,
            "fallbacks": _dedupe_fallbacks(icon, prev_entry.get("fallbacks", [])),
        }
    for wid, row in (enka_doc.get("tables", {}).get("weapons") or {}).items():
        if wid in manifest["wEngines"]:
            continue
        icon = _enka_ui_url(row.get("ImagePath"))
        if icon:
            manifest["wEngines"][wid] = {"url": icon, "fallbacks": []}

    # 4. Bangboos from codex-art-sources.json + catalog (with Fandom portrait as fallback mirror)
    codex_bangboos = codex_art.get("bangboos") or {}
    codex_bangboo_icons = codex_art.get("bangbooIcons") or {}
    for bangboo in catalog.get("bangboos", []):
        name = bangboo["name"]
        bid = str(bangboo["id"]) if bangboo.get("id") is not None else name
        # Migrate legacy name-keyed entry if an ID was newly assigned
        if bid != name and name in manifest["bangboos"]:
            prev_entry = manifest["bangboos"].pop(name)
        else:
            prev_entry = manifest["bangboos"].get(bid, {})
        codex_url = codex_bangboos.get(name)
        catalog_url = bangboo.get("portrait")
        primary = codex_url if valid_https_url(codex_url) else catalog_url
        if not valid_https_url(primary):
            continue
        fallback_candidates = [*prev_entry.get("fallbacks", [])]
        if valid_https_url(catalog_url) and catalog_url != primary:
            fallback_candidates.append(catalog_url)
        entry = {
            "name": name,
            "url": primary,
            "fallbacks": _dedupe_fallbacks(primary, fallback_candidates),
        }
        icon_url = codex_bangboo_icons.get(name)
        if valid_https_url(icon_url):
            entry["icon"] = icon_url
        elif valid_https_url(prev_entry.get("icon")):
            entry["icon"] = prev_entry["icon"]
        manifest["bangboos"][bid] = entry

    # 5. Disc Sets from Enka equipments.Suits
    for sid, suit in (enka_doc.get("tables", {}).get("equipments", {}).get("Suits") or {}).items():
        icon_url = _enka_ui_url(suit.get("Icon"))
        if not icon_url:
            continue
        prev_entry = manifest["discSets"].get(sid, {})
        manifest["discSets"][sid] = {
            "url": icon_url,
            "fallbacks": _dedupe_fallbacks(icon_url, prev_entry.get("fallbacks", [])),
        }

    # 6. Bosses from catalog endgame.bosses
    for boss in (catalog.get("endgame") or {}).get("bosses", []):
        name = boss["name"]
        portrait = boss.get("portraitURL")
        if not valid_https_url(portrait):
            continue
        prev_entry = manifest["bosses"].get(name, {})
        entry = {
            "url": portrait,
            "fallbacks": _dedupe_fallbacks(portrait, prev_entry.get("fallbacks", [])),
        }
        aliases = boss.get("aliases")
        if aliases:
            entry["aliases"] = sorted(dict.fromkeys(aliases))
        manifest["bosses"][name] = entry

    _apply_art_overrides(manifest, overrides)

    assembled = {"schemaVersion": 1, **manifest}
    candidate = {**assembled, "generatedAt": resolve_generated_at(assembled, previous, now)}
    validate_art_manifest(candidate, floor=previous, allow_shrink=allow_shrink)
    return candidate


# ---------------------------------------------------------------------------
# Status / Ops Manifest (`status-v1.json`)
# ---------------------------------------------------------------------------

def load_status_config(path):
    if path is None or not path.is_file():
        return {
            "minSupportedVersion": "1.0.0",
            "notices": [],
            "featureFlags": dict(DEFAULT_FEATURE_FLAGS),
        }
    raw = read_json(path)
    if not isinstance(raw, dict):
        raise ValueError("status config must be a JSON object")
    flags = dict(DEFAULT_FEATURE_FLAGS)
    if "featureFlags" in raw:
        if not isinstance(raw["featureFlags"], dict):
            raise ValueError("status config featureFlags must be an object")
        for key, value in raw["featureFlags"].items():
            if not isinstance(key, str) or not key.strip() or type(value) is not bool:
                raise ValueError(f"invalid featureFlag {key!r}: must be boolean")
            flags[key] = value
    min_version = raw.get("minSupportedVersion", "1.0.0")
    if not isinstance(min_version, str) or not SEMVER_PATTERN.fullmatch(min_version):
        raise ValueError(f"invalid minSupportedVersion: {min_version!r}")
    notices = raw.get("notices", [])
    if not isinstance(notices, list):
        raise ValueError("status config notices must be an array")
    return {
        "minSupportedVersion": min_version,
        "latestCatalogVersion": raw.get("latestCatalogVersion"),
        "notices": notices,
        "featureFlags": flags,
    }


def _validate_notice(notice):
    if not isinstance(notice, dict):
        raise ValueError("notice must be an object")
    nid = notice.get("id")
    if not isinstance(nid, str) or not nid.strip():
        raise ValueError("notice missing id")
    if notice.get("severity") not in VALID_SEVERITIES:
        raise ValueError(f"notice {nid} invalid severity: {notice.get('severity')!r}")
    if not isinstance(notice.get("title"), str) or not notice["title"].strip():
        raise ValueError(f"notice {nid} missing title")
    if not isinstance(notice.get("message"), str) or not notice["message"].strip():
        raise ValueError(f"notice {nid} missing message")
    starts_at = iso_date(notice["startsAt"]) if notice.get("startsAt") is not None else None
    ends_at = iso_date(notice["endsAt"]) if notice.get("endsAt") is not None else None
    if starts_at and ends_at and starts_at >= ends_at:
        raise ValueError(f"notice {nid} ends before it starts")
    for bound_key in ("minVersion", "maxVersion"):
        bound = notice.get(bound_key)
        if bound is not None and (not isinstance(bound, str) or not SEMVER_PATTERN.fullmatch(bound)):
            raise ValueError(f"notice {nid} invalid {bound_key}: {bound!r}")
    return ends_at


def validate_status_artifact(doc):
    if not isinstance(doc, dict):
        raise ValueError("status artifact must be a JSON object")
    if type(doc.get("schemaVersion")) is not int or doc["schemaVersion"] != 1:
        raise ValueError("unsupported status schemaVersion")
    iso_date(doc.get("generatedAt"))
    if not isinstance(doc.get("minSupportedVersion"), str) or not SEMVER_PATTERN.fullmatch(doc["minSupportedVersion"]):
        raise ValueError("invalid minSupportedVersion")
    if not isinstance(doc.get("latestCatalogVersion"), str) or not doc["latestCatalogVersion"].strip():
        raise ValueError("invalid latestCatalogVersion")
    artifacts = doc.get("artifacts")
    if not isinstance(artifacts, dict):
        raise ValueError("status missing artifacts index")
    for key in ("catalog", "events", "banners", "enka", "artManifest"):
        entry = artifacts.get(key)
        if not isinstance(entry, dict) or not isinstance(entry.get("file"), str):
            raise ValueError(f"status missing artifact entry: {key}")
        iso_date(entry.get("generatedAt"))
        sha = entry.get("sha256")
        if not isinstance(sha, str) or not re.fullmatch(r"[0-9a-f]{64}", sha):
            raise ValueError(f"status invalid sha256 for {key}")
    health = doc.get("upstreamHealth")
    if not isinstance(health, dict) or not health:
        raise ValueError("status missing upstreamHealth")
    for name, entry in health.items():
        if not isinstance(entry, dict) or entry.get("status") not in VALID_HEALTH_STATUSES:
            raise ValueError(f"invalid upstreamHealth status for {name}")
        if type(entry.get("fallbackUsed")) is not bool:
            raise ValueError(f"invalid fallbackUsed for {name}")
        if not valid_https_url(entry.get("source"), allow_root=True):
            raise ValueError(f"invalid source URL for {name}")
    notices = doc.get("notices")
    if not isinstance(notices, list):
        raise ValueError("status notices must be an array")
    seen_notices = set()
    for notice in notices:
        _validate_notice(notice)
        if notice["id"] in seen_notices:
            raise ValueError(f"duplicate notice id: {notice['id']}")
        seen_notices.add(notice["id"])
    flags = doc.get("featureFlags")
    if not isinstance(flags, dict) or not all(isinstance(k, str) and type(v) is bool for k, v in flags.items()):
        raise ValueError("status featureFlags must map strings to booleans")


def build_status(config, catalog, events_doc, banners_doc, enka_doc, art_doc,
                 upstream_health, previous, now):
    if previous is not None:
        validate_status_artifact(previous)

    active_notices = []
    for notice in config.get("notices", []):
        ends_at = _validate_notice(notice)
        if ends_at is not None and ends_at <= now:
            continue
        active_notices.append(dict(notice))
    active_notices.sort(key=lambda n: n["id"])

    latest_version = (
        catalog.get("patchVersion")
        or config.get("latestCatalogVersion")
        or events_doc.get("version")
        or "1.0"
    )
    artifacts_index = {
        "catalog": {
            "file": "catalog-v1.json",
            "generatedAt": catalog["generatedAt"],
            "sha256": sha256_payload(catalog),
        },
        "events": {
            "file": "events-v1.json",
            "generatedAt": events_doc["generatedAt"],
            "sha256": sha256_payload(events_doc),
        },
        "banners": {
            "file": "banners-v1.json",
            "generatedAt": banners_doc["generatedAt"],
            "sha256": sha256_payload(banners_doc),
        },
        "enka": {
            "file": "enka-v1.json",
            "generatedAt": enka_doc["generatedAt"],
            "sha256": sha256_payload(enka_doc),
        },
        "artManifest": {
            "file": "art-manifest-v1.json",
            "generatedAt": art_doc["generatedAt"],
            "sha256": sha256_payload(art_doc),
        },
    }
    assembled = {
        "schemaVersion": 1,
        "minSupportedVersion": config["minSupportedVersion"],
        "latestCatalogVersion": str(latest_version),
        "artifacts": artifacts_index,
        "upstreamHealth": dict(sorted(upstream_health.items())),
        "notices": active_notices,
        "featureFlags": dict(sorted(config["featureFlags"].items())),
    }
    candidate = {**assembled, "generatedAt": resolve_generated_at(assembled, previous, now)}
    validate_status_artifact(candidate)
    return candidate


# ---------------------------------------------------------------------------
# Summary & CLI
# ---------------------------------------------------------------------------

def render_summary(events_doc, banners_doc, enka_doc, art_doc, status_doc, warnings):
    lines = [
        "## Companion OTA artifacts",
        "",
        "| Artifact | Generated At | Summary |",
        "| --- | --- | --- |",
        f"| `events-v1.json` | `{events_doc['generatedAt']}` | v{events_doc['version']} ({len(events_doc['activities'])} events) |",
        f"| `banners-v1.json` | `{banners_doc['generatedAt']}` | {len(banners_doc['banners'])} banners |",
        f"| `enka-v1.json` | `{enka_doc['generatedAt']}` | {len(enka_doc['tables']['avatars'])} avatars, {len(enka_doc['tables']['weapons'])} weapons, {len(enka_doc['tables']['equipments']['Suits'])} disc sets |",
        f"| `art-manifest-v1.json` | `{art_doc['generatedAt']}` | {sum(len(art_doc[s]) for s in ART_SECTIONS)} remote asset URLs across {len(ART_SECTIONS)} categories |",
        f"| `status-v1.json` | `{status_doc['generatedAt']}` | min v{status_doc['minSupportedVersion']}, latest v{status_doc['latestCatalogVersion']}, {len(status_doc['notices'])} active notice(s) |",
        "",
        "### Upstream health",
        "",
    ]
    for name, entry in sorted(status_doc["upstreamHealth"].items()):
        detail = f" — {entry['detail']}" if entry.get("detail") else ""
        lines.append(f"- `{name}`: **{entry['status']}** (fallback: `{str(entry['fallbackUsed']).lower()}`){detail}")
    if warnings:
        lines.extend(["", "### Companion artifact warnings", ""])
        for warning in warnings:
            lines.append(f"- {warning}")
    lines.append("")
    return "\n".join(lines)


def _read_optional_previous(previous_dir, filename):
    if previous_dir is None:
        return None
    path = previous_dir / filename
    if not path.is_file():
        return None
    data = read_json(path)
    if not isinstance(data, dict):
        raise ValueError(f"previous {filename} must be a JSON object")
    return data


def build_all(catalog, *, output_dir, previous_dir=None, offline_fixtures=None,
              status_config_path=DEFAULT_STATUS_CONFIG, art_overrides_path=DEFAULT_ART_OVERRIDES,
              catalog_health_path=None, bundled_events_path=BUNDLED_EVENTS,
              bundled_banners_path=BUNDLED_BANNERS, bundled_codex_art_path=BUNDLED_CODEX_ART,
              bundled_enka_dir=BUNDLED_ENKA_DIR, allow_shrink=False, now=None, fetcher=None):
    if not isinstance(catalog, dict):
        raise ValueError("catalog must be a JSON object")
    ref_now = now or datetime.now(UTC).replace(microsecond=0)
    http = fetcher or Fetcher(offline_fixtures)
    warnings = []
    config = load_status_config(status_config_path)
    flags = config["featureFlags"]

    prev_events = _read_optional_previous(previous_dir, "events-v1.json")
    prev_banners = _read_optional_previous(previous_dir, "banners-v1.json")
    prev_enka = _read_optional_previous(previous_dir, "enka-v1.json")
    prev_art = _read_optional_previous(previous_dir, "art-manifest-v1.json")
    prev_status = _read_optional_previous(previous_dir, "status-v1.json")

    events_doc, events_health = build_events(
        http, read_json(bundled_events_path), prev_events, ref_now,
        allow_shrink=allow_shrink, enabled=flags.get("eventsScraperEnabled", True), warnings=warnings,
    )
    banners_doc, banners_health = build_banners(
        http, read_json(bundled_banners_path), prev_banners, ref_now,
        allow_shrink=allow_shrink, enabled=flags.get("bannersScraperEnabled", True), warnings=warnings,
    )
    enka_doc, enka_health = build_enka(
        http, load_bundled_enka_tables(bundled_enka_dir), prev_enka, ref_now,
        allow_shrink=allow_shrink, enabled=flags.get("enkaScraperEnabled", True), warnings=warnings,
    )
    art_overrides = read_json(art_overrides_path) if art_overrides_path and art_overrides_path.is_file() else None
    art_doc = build_art_manifest(
        catalog, read_json(bundled_codex_art_path), enka_doc, prev_art, ref_now,
        overrides=art_overrides, allow_shrink=allow_shrink,
    )

    upstream_health = {
        "events": events_health,
        "banners": banners_health,
        "enka": enka_health,
    }
    if catalog_health_path and catalog_health_path.is_file():
        catalog_health_data = read_json(catalog_health_path)
        if not isinstance(catalog_health_data, dict):
            raise ValueError("catalog health report must be a JSON object")
        health_entries = catalog_health_data.get("health")
        if health_entries is not None and not isinstance(health_entries, dict):
            raise ValueError("catalog health report 'health' must be an object")
        for key, entry in (health_entries or {}).items():
            upstream_health[key] = entry

    status_doc = build_status(
        config, catalog, events_doc, banners_doc, enka_doc, art_doc,
        upstream_health, prev_status, ref_now,
    )

    output_dir.mkdir(parents=True, exist_ok=True)
    artifacts = {
        "events-v1.json": events_doc,
        "banners-v1.json": banners_doc,
        "enka-v1.json": enka_doc,
        "art-manifest-v1.json": art_doc,
        "status-v1.json": status_doc,
    }
    for filename, doc in artifacts.items():
        write_json_atomic(output_dir / filename, doc)

    summary = render_summary(events_doc, banners_doc, enka_doc, art_doc, status_doc, warnings)
    return artifacts, summary, warnings


def main():
    parser = argparse.ArgumentParser(description="Build Ridu Station companion OTA artifacts.")
    parser.add_argument("--catalog", type=Path, default=BUNDLED_CATALOG, help="Built catalog-v1.json path.")
    parser.add_argument("--output-dir", type=Path, required=True, help="Directory to write companion JSON artifacts.")
    parser.add_argument("--previous-dir", type=Path, help="Directory containing previously published companion JSONs.")
    parser.add_argument("--status-config", type=Path, default=DEFAULT_STATUS_CONFIG, help="Ops status/flags config JSON.")
    parser.add_argument("--art-overrides", type=Path, default=DEFAULT_ART_OVERRIDES, help="Optional art manifest overrides JSON.")
    parser.add_argument("--catalog-health", type=Path, help="Optional JSON health report emitted by build-catalog.py.")
    parser.add_argument("--summary-report", type=Path, help="Append Markdown summary to this file.")
    parser.add_argument("--allow-shrink", action="store_true", help="Permit reviewed inventory removals.")
    parser.add_argument("--at", type=iso_date, help="UTC reference time for reproducible runs.")
    parser.add_argument("--offline-fixtures", type=Path, help="Directory with offline upstream fixture payloads.")
    args = parser.parse_args()

    try:
        catalog = read_json(args.catalog)
        _, summary, _ = build_all(
            catalog,
            output_dir=args.output_dir,
            previous_dir=args.previous_dir,
            offline_fixtures=args.offline_fixtures,
            status_config_path=args.status_config,
            art_overrides_path=args.art_overrides,
            catalog_health_path=args.catalog_health,
            allow_shrink=args.allow_shrink,
            now=args.at,
        )
        if args.summary_report:
            args.summary_report.parent.mkdir(parents=True, exist_ok=True)
            with args.summary_report.open("a", encoding="utf-8") as handle:
                handle.write("\n" + summary)
    except (OSError, http.client.HTTPException, ValueError, TypeError, KeyError) as error:
        if args.summary_report:
            args.summary_report.parent.mkdir(parents=True, exist_ok=True)
            with args.summary_report.open("a", encoding="utf-8", newline="\n") as handle:
                handle.write(f"\n## Companion OTA publication blocked\n\n{error}\n")
        parser.exit(1, f"ota-artifacts: {error}\n")


if __name__ == "__main__":
    main()
