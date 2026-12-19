#!/usr/bin/env python3
"""Audit bundled and OTA remote asset URLs offline and optionally via live HTTP probes."""

from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
import http.client
import ipaddress
import json
from pathlib import Path
import re
import socket
import sys
import time
from typing import Any, Callable
import urllib.error
import urllib.parse
import urllib.request

_ORIG_URLOPEN = urllib.request.urlopen

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BUNDLED_SOURCES = (
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/codex-art-sources.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/catalog.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/events-zzz-en-US.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Catalog/banners-fandom.json"),
    Path("Packages/StationCore/Sources/StationCore/Bundled/Enka/avatars.json"),
)

DEFAULT_MAX_ASSET_BYTES = 3 * 1024 * 1024
DEFAULT_SLOW_SECONDS = 3.0
DEFAULT_TIMEOUT_SECONDS = 10.0
DEFAULT_CONCURRENCY = 8
RANGE_PROBE_BYTES = 65535
USER_AGENT = "RiduStationAssetAudit/1.0 (+https://github.com/Kaush10/ridu-station)"

SCHEME_RE = re.compile(r"^(?:[a-zA-Z][a-zA-Z0-9+.-]*://|//[^/\s]+|(?i:data:))")
NUMERIC_IPV4_PART_RE = re.compile(r"^(?:0[xX][0-9a-fA-F]+|[0-9]+)$")
HOST_LIKE_RE = re.compile(r"^(?:localhost|127(?:\.\d+){3}|app\.paper\.design)(?::\d+)?(?:/|$)", re.IGNORECASE)
IMAGE_EXT_RE = re.compile(r"\.(?:png|jpe?g|webp|gif|avif|heic|bmp|tiff?)(?:$|[/?#])", re.IGNORECASE)
CONTENT_RANGE_TOTAL_RE = re.compile(r"bytes\s+\d+-\d+/(\d+|\*)", re.IGNORECASE)

CGNAT_NETWORK = ipaddress.IPv4Network((0x64400000, 10))
BLOCKED_EXACT_HOSTS = frozenset({"localhost", "app.paper.design"})
BLOCKED_HOST_SUFFIXES = (
    ".paper.design",
    ".localhost",
    ".local",
    ".internal",
    ".invalid",
    ".test",
    ".example",
)
URL_KEY_HINTS = (
    "url",
    "uri",
    "href",
    "icon",
    "portrait",
    "cover",
    "image",
    "art",
    "avatar",
    "banner",
    "thumbnail",
    "source",
)
NON_IMAGE_LINK_KEYS = frozenset({"source", "pageurl", "wikiurl", "link", "href"})

IMAGE_SIGNATURES = (
    b"\x89PNG\r\n\x1a\n",  # PNG
    b"\xff\xd8\xff",       # JPEG
    b"GIF87a",             # GIF
    b"GIF89a",             # GIF
    b"RIFF",               # WebP (RIFF....WEBP)
)


@dataclass(frozen=True)
class AssetReference:
    url: str
    source_file: str
    json_path: str
    category: str
    asset_kind: str


@dataclass(frozen=True)
class OfflineIssue:
    url: str
    code: str
    message: str
    categories: list[str]
    references: list[str]


@dataclass(frozen=True)
class ProbeResponse:
    status: int | None
    content_type: str | None
    content_length: int | None
    elapsed_seconds: float
    method: str
    final_url: str | None = None
    body_prefix: bytes = b""
    error: str | None = None


@dataclass
class LiveProbeResult:
    url: str
    host: str
    asset_kind: str
    categories: list[str]
    references: list[str]
    status: int | None
    content_type: str | None
    content_length: int | None
    elapsed_seconds: float
    method: str
    final_url: str | None
    severity: str  # "ok", "warning", "error"
    issues: list[str] = field(default_factory=list)
    error: str | None = None


def _file_prefix(path: Path, is_ota: bool = False) -> str:
    if is_ota:
        return "ota"
    name = path.name.lower()
    if name == "codex-art-sources.json":
        return "codex"
    if name == "catalog.json":
        return "catalog"
    if name.startswith("events"):
        return "events"
    if name.startswith("banners"):
        return "banners"
    if name == "avatars.json":
        return "enka"
    return path.stem


def _looks_like_url(value: str, key: str | None) -> bool:
    stripped = value.strip()
    if not stripped or any(ch.isspace() for ch in stripped):
        return False
    if SCHEME_RE.match(stripped):
        return True
    if key and any(hint in key.lower() for hint in URL_KEY_HINTS):
        if HOST_LIKE_RE.match(stripped):
            return True
    return False


def _classify_asset_kind(url: str, category: str, leaf_key: str | None) -> str:
    lower_key = (leaf_key or "").lower()
    if lower_key in NON_IMAGE_LINK_KEYS or category.endswith(":codes"):
        if IMAGE_EXT_RE.search(url) or "special:filepath/" in url.lower():
            return "image"
        return "link"
    return "image"


def extract_urls_from_json(
    data: Any,
    source_label: str,
    file_prefix: str,
) -> list[AssetReference]:
    refs: list[AssetReference] = []

    def walk(node: Any, top_key: str | None, path: str, leaf_key: str | None) -> None:
        if isinstance(node, dict):
            for key, value in node.items():
                next_top = top_key if top_key is not None else str(key)
                next_path = f"{path}.{key}" if path else str(key)
                walk(value, next_top, next_path, str(key))
        elif isinstance(node, list):
            for idx, item in enumerate(node):
                next_path = f"{path}[{idx}]"
                walk(item, top_key, next_path, leaf_key)
        elif isinstance(node, str):
            stripped = node.strip()
            if _looks_like_url(stripped, leaf_key):
                category = f"{file_prefix}:{top_key}" if top_key else file_prefix
                asset_kind = _classify_asset_kind(stripped, category, leaf_key)
                refs.append(
                    AssetReference(
                        url=stripped,
                        source_file=source_label,
                        json_path=path,
                        category=category,
                        asset_kind=asset_kind,
                    )
                )

    walk(data, None, "", None)
    return refs


def collect_assets(
    source_paths: list[Path],
    ota_manifests: list[Path] | None = None,
    root: Path = ROOT,
) -> tuple[list[AssetReference], list[dict[str, Any]]]:
    references: list[AssetReference] = []
    scanned_files: list[dict[str, Any]] = []

    entries: list[tuple[Path, bool]] = [(path, False) for path in source_paths]
    for manifest in ota_manifests or []:
        entries.append((manifest, True))

    for raw_path, is_ota in entries:
        resolved = raw_path if raw_path.is_absolute() else (root / raw_path)
        try:
            label = resolved.relative_to(root).as_posix()
        except ValueError:
            label = resolved.as_posix()
        if not resolved.is_file():
            raise FileNotFoundError(f"Asset source not found: {resolved}")
        payload = json.loads(resolved.read_text(encoding="utf-8"))
        file_refs = extract_urls_from_json(payload, label, _file_prefix(resolved, is_ota=is_ota))
        references.extend(file_refs)
        scanned_files.append(
            {
                "path": label,
                "kind": "ota" if is_ota else "bundled",
                "url_references": len(file_refs),
            }
        )

    return references, scanned_files


def _parse_obfuscated_ipv4(host: str) -> tuple[ipaddress.IPv4Address | None, bool]:
    """Parse legacy inet_aton / WHATWG numeric IPv4 literals (decimal, octal, hex, shorthand).

    Returns (addr, is_numeric_host). If every dot-separated label is numeric/hex-like but
    overflows or contains invalid octal digits, returns (None, True) so it is rejected.
    """
    parts = host.split(".")
    if not (1 <= len(parts) <= 4) or not all(NUMERIC_IPV4_PART_RE.match(p) for p in parts):
        return None, False
    values: list[int] = []
    for part in parts:
        try:
            if part.lower().startswith("0x"):
                values.append(int(part, 16))
            elif len(part) > 1 and part.startswith("0"):
                values.append(int(part, 8))
            else:
                values.append(int(part, 10))
        except ValueError:
            return None, True
    if any(v > 255 for v in values[:-1]):
        return None, True
    last_limit = 256 ** (5 - len(values))
    if values[-1] >= last_limit:
        return None, True
    ipv4_int = values[-1]
    for idx, val in enumerate(values[:-1]):
        ipv4_int += val << (24 - 8 * idx)
    return ipaddress.IPv4Address(ipv4_int), True


def _is_private_or_disallowed_host(host: str) -> tuple[bool, str | None]:
    normalized = host.strip().lower().rstrip(".")
    if not normalized:
        return True, "URL is missing a host"
    if normalized in BLOCKED_EXACT_HOSTS:
        return True, f"disallowed host '{normalized}'"
    for suffix in BLOCKED_HOST_SUFFIXES:
        if normalized.endswith(suffix):
            return True, f"disallowed host suffix '{suffix}' on '{normalized}'"

    addr: ipaddress.IPv4Address | ipaddress.IPv6Address | None = None
    try:
        addr = ipaddress.ip_address(normalized)
    except ValueError:
        obfuscated, is_numeric = _parse_obfuscated_ipv4(normalized)
        if not is_numeric:
            return False, None
        if obfuscated is None:
            return True, f"invalid or obfuscated numeric IP host '{normalized}'"
        addr = obfuscated

    check_addrs: list[ipaddress.IPv4Address | ipaddress.IPv6Address] = [addr]
    if isinstance(addr, ipaddress.IPv6Address):
        if addr.ipv4_mapped is not None:
            check_addrs.append(addr.ipv4_mapped)
        if addr.sixtofour is not None:
            check_addrs.append(addr.sixtofour)
        if addr.teredo is not None:
            check_addrs.extend(addr.teredo)

    for candidate in check_addrs:
        if (
            not candidate.is_global
            or candidate.is_private
            or candidate.is_loopback
            or candidate.is_link_local
            or candidate.is_reserved
            or candidate.is_multicast
            or candidate.is_unspecified
            or (isinstance(candidate, ipaddress.IPv4Address) and candidate in CGNAT_NETWORK)
        ):
            return True, f"private or non-routable IP address '{normalized}'"
    return False, None


def _has_unsafe_url_chars(url: str) -> bool:
    return any(ch.isspace() or ord(ch) < 0x20 or ord(ch) == 0x7F for ch in url)


def _safe_urlparse(url: str) -> tuple[urllib.parse.ParseResult | None, str | None]:
    if _has_unsafe_url_chars(url):
        return None, "URL contains whitespace or control characters"
    target = "https:" + url if url.startswith("//") else url
    try:
        parsed = urllib.parse.urlparse(target)
        if "\\" in parsed.netloc:
            return None, "URL authority contains backslash"
        _ = parsed.hostname
        _ = parsed.port
        return parsed, None
    except ValueError as exc:
        return None, str(exc)


def normalize_url(url: str) -> str:
    if _has_unsafe_url_chars(url) or url.startswith("//"):
        return url
    parsed, parse_error = _safe_urlparse(url)
    if parse_error is not None or parsed is None:
        return url
    scheme = parsed.scheme.lower()
    if scheme not in ("http", "https") or not parsed.hostname:
        return url
    if parsed.username is not None or parsed.password is not None:
        return url
    host = parsed.hostname.lower().rstrip(".")
    if not host:
        return url
    netloc = f"[{host}]" if ":" in host else host
    port = parsed.port
    if port is not None and not ((scheme == "https" and port == 443) or (scheme == "http" and port == 80)):
        netloc = f"{netloc}:{port}"
    return urllib.parse.urlunparse((scheme, netloc, parsed.path, parsed.params, parsed.query, ""))


def validate_url_offline(url: str) -> list[tuple[str, str]]:
    issues: list[tuple[str, str]] = []
    parsed, parse_error = _safe_urlparse(url)
    if parse_error is not None or parsed is None:
        return [("malformed_url", parse_error or "invalid URL syntax")]

    if url.startswith("//"):
        issues.append(("bad_scheme", "protocol-relative URL without explicit https:// scheme"))
    else:
        scheme = parsed.scheme.lower()
        if scheme != "https":
            issues.append(("bad_scheme", f"expected https scheme, found '{scheme or 'none'}'"))

    if parsed.username or parsed.password:
        issues.append(("embedded_credentials", "URL contains embedded user credentials"))

    host = parsed.hostname or ""
    disallowed, reason = _is_private_or_disallowed_host(host)
    if disallowed:
        issues.append(("disallowed_host", reason or f"disallowed host '{host}'"))

    return issues


def audit_offline(
    references: list[AssetReference],
    scanned_files: list[dict[str, Any]],
) -> dict[str, Any]:
    grouped: dict[str, list[AssetReference]] = defaultdict(list)
    for ref in references:
        grouped[normalize_url(ref.url)].append(ref)

    host_unique_urls: dict[str, set[str]] = defaultdict(set)
    host_ref_counts: Counter[str] = Counter()
    category_unique_urls: dict[str, set[str]] = defaultdict(set)
    category_ref_counts: Counter[str] = Counter()
    issues: list[OfflineIssue] = []

    for url in sorted(grouped):
        refs = grouped[url]
        parsed, _ = _safe_urlparse(url)
        host = (parsed.hostname if parsed and parsed.hostname else "<missing-host>").lower()
        host_unique_urls[host].add(url)
        host_ref_counts[host] += len(refs)

        categories = sorted({r.category for r in refs})
        for cat in categories:
            category_unique_urls[cat].add(url)
        for ref in refs:
            category_ref_counts[ref.category] += 1

        ref_labels = [f"{r.source_file}:{r.json_path}" for r in refs[:5]]
        for code, message in validate_url_offline(url):
            issues.append(
                OfflineIssue(
                    url=url,
                    code=code,
                    message=message,
                    categories=categories,
                    references=ref_labels,
                )
            )

    by_host = [
        {
            "host": host,
            "unique_urls": len(urls),
            "references": host_ref_counts[host],
        }
        for host, urls in sorted(host_unique_urls.items(), key=lambda item: (-len(item[1]), item[0]))
    ]
    by_category = [
        {
            "category": cat,
            "unique_urls": len(urls),
            "references": category_ref_counts[cat],
        }
        for cat, urls in sorted(category_unique_urls.items(), key=lambda item: (-len(item[1]), item[0]))
    ]

    return {
        "scanned_files": scanned_files,
        "total_references": len(references),
        "unique_urls": len(grouped),
        "unique_hosts": len(host_unique_urls),
        "hosts": by_host,
        "categories": by_category,
        "issues": [asdict(issue) for issue in issues],
    }


def _parse_content_length(headers: Any) -> int | None:
    content_range = headers.get("Content-Range")
    if content_range:
        match = CONTENT_RANGE_TOTAL_RE.search(content_range)
        if match and match.group(1).isdigit():
            return int(match.group(1))
    raw_len = headers.get("Content-Length")
    if raw_len and raw_len.strip().isdigit():
        return int(raw_len.strip())
    return None


def _clean_mime(content_type: str | None) -> str | None:
    if not content_type:
        return None
    essence = content_type.split(";", 1)[0].strip().lower()
    return essence or None


def _looks_like_image_bytes(prefix: bytes) -> bool:
    if not prefix:
        return False
    if any(prefix.startswith(sig) for sig in IMAGE_SIGNATURES):
        if prefix.startswith(b"RIFF"):
            return len(prefix) >= 12 and prefix[8:12] == b"WEBP"
        return True
    if len(prefix) >= 12 and prefix[4:8] == b"ftyp":
        return True
    return False


def _is_acceptable_image_mime(mime: str | None, body_prefix: bytes) -> bool:
    if mime is None:
        return _looks_like_image_bytes(body_prefix)
    if mime == "image/svg+xml":
        return False
    if mime.startswith("image/"):
        return True
    if mime in ("application/octet-stream", "binary/octet-stream"):
        return _looks_like_image_bytes(body_prefix) if body_prefix else True
    return False


def _validate_live_target(url: str, *, check_dns: bool = False) -> str | None:
    issues = validate_url_offline(url)
    if issues:
        return "; ".join(f"{code}: {msg}" for code, msg in issues)
    if check_dns:
        parsed, _ = _safe_urlparse(url)
        host = parsed.hostname if parsed else None
        if host:
            port = parsed.port or 443
            try:
                infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
            except OSError:
                infos = []
            for info in infos:
                ip_str = info[4][0]
                disallowed, reason = _is_private_or_disallowed_host(ip_str)
                if disallowed:
                    return f"disallowed_resolved_ip: {host} resolved to {reason or ip_str}"
    return None


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        resolved_url = urllib.parse.urljoin(req.full_url, newurl)
        unsafe = _validate_live_target(resolved_url, check_dns=True)
        if unsafe is not None:
            raise urllib.error.URLError(f"unsafe redirect target '{resolved_url}': {unsafe}")
        return super().redirect_request(req, fp, code, msg, headers, resolved_url)


def default_http_probe(url: str, timeout: float = DEFAULT_TIMEOUT_SECONDS) -> ProbeResponse:
    unsafe_initial = _validate_live_target(url, check_dns=False)
    if unsafe_initial is not None:
        return ProbeResponse(
            status=None,
            content_type=None,
            content_length=None,
            elapsed_seconds=0.0,
            method="HEAD",
            error=f"unsafe_url: {unsafe_initial}",
        )

    def run_request(method: str, extra_headers: dict[str, str] | None = None) -> ProbeResponse:
        headers = {"User-Agent": USER_AGENT, "Accept": "image/*,*/*;q=0.8"}
        if extra_headers:
            headers.update(extra_headers)
        req = urllib.request.Request(url, headers=headers, method=method)
        start = time.monotonic()
        try:
            if urllib.request.urlopen is _ORIG_URLOPEN:
                unsafe_dns = _validate_live_target(url, check_dns=True)
                if unsafe_dns is not None:
                    return ProbeResponse(
                        status=None,
                        content_type=None,
                        content_length=None,
                        elapsed_seconds=time.monotonic() - start,
                        method=method,
                        error=f"unsafe_url: {unsafe_dns}",
                    )
                opener = urllib.request.build_opener(_SafeRedirectHandler)
                cm = opener.open(req, timeout=timeout)
            else:
                cm = urllib.request.urlopen(req, timeout=timeout)
            with cm as resp:
                final_url = resp.geturl()
                unsafe_final = _validate_live_target(final_url, check_dns=False) if final_url else None
                if unsafe_final is not None:
                    return ProbeResponse(
                        status=None,
                        content_type=None,
                        content_length=None,
                        elapsed_seconds=time.monotonic() - start,
                        method=method,
                        final_url=final_url,
                        error=f"unsafe_redirect: {unsafe_final}",
                    )
                body_prefix = resp.read(64) if method == "GET" else b""
                elapsed = time.monotonic() - start
                status_code = resp.status if hasattr(resp, "status") else resp.getcode()
                return ProbeResponse(
                    status=status_code,
                    content_type=_clean_mime(resp.headers.get("Content-Type")),
                    content_length=_parse_content_length(resp.headers),
                    elapsed_seconds=elapsed,
                    method=method,
                    final_url=final_url,
                    body_prefix=body_prefix,
                )
        except urllib.error.HTTPError as exc:
            elapsed = time.monotonic() - start
            try:
                final_url = exc.geturl() if exc.fp is not None else exc.filename
                return ProbeResponse(
                    status=exc.code,
                    content_type=_clean_mime(exc.headers.get("Content-Type")) if exc.headers else None,
                    content_length=_parse_content_length(exc.headers) if exc.headers else None,
                    elapsed_seconds=elapsed,
                    method=method,
                    final_url=final_url,
                    error=f"HTTP {exc.code}",
                )
            finally:
                if exc.fp is not None:
                    exc.close()
        except (urllib.error.URLError, TimeoutError, OSError, http.client.HTTPException) as exc:
            elapsed = time.monotonic() - start
            return ProbeResponse(
                status=None,
                content_type=None,
                content_length=None,
                elapsed_seconds=elapsed,
                method=method,
                error=str(exc),
            )

    head = run_request("HEAD")
    needs_range_fallback = (
        head.status in (403, 405, 501)
        or (head.status is not None and 200 <= head.status < 300 and (head.content_type is None or head.content_length is None))
    )
    if needs_range_fallback:
        ranged = run_request("GET", {"Range": f"bytes=0-{RANGE_PROBE_BYTES}"})
        if ranged.error and ranged.error.startswith(("unsafe_url:", "unsafe_redirect:")):
            return ranged
        if ranged.status is not None and (head.status in (403, 405, 501) or 200 <= ranged.status < 300):
            return ranged
    return head


def classify_live_probe(
    url: str,
    asset_kind: str,
    categories: list[str],
    references: list[str],
    probe: ProbeResponse,
    max_asset_bytes: int = DEFAULT_MAX_ASSET_BYTES,
    slow_seconds: float = DEFAULT_SLOW_SECONDS,
) -> LiveProbeResult:
    parsed, _ = _safe_urlparse(url)
    host = (parsed.hostname if parsed and parsed.hostname else "<missing-host>").lower()
    errors: list[str] = []
    warnings: list[str] = []

    if probe.status is None:
        errors.append(f"network_error: {probe.error or 'request failed'}")
    elif not (200 <= probe.status < 300):
        errors.append(f"http_status: {probe.status}")
    else:
        if probe.final_url:
            unsafe_final = _validate_live_target(probe.final_url, check_dns=False)
            if unsafe_final is not None:
                errors.append(f"unsafe_redirect: {unsafe_final}")
        if asset_kind == "image" and not _is_acceptable_image_mime(probe.content_type, probe.body_prefix):
            errors.append(f"non_image_mime: {probe.content_type or 'missing'}")
        if probe.content_length is not None and probe.content_length > max_asset_bytes:
            mb = probe.content_length / (1024 * 1024)
            limit_mb = max_asset_bytes / (1024 * 1024)
            warnings.append(f"oversized: {mb:.2f} MB > {limit_mb:.1f} MB")

    if probe.elapsed_seconds > slow_seconds:
        warnings.append(f"slow_host: {probe.elapsed_seconds:.2f}s > {slow_seconds:.1f}s")

    if errors:
        severity = "error"
    elif warnings:
        severity = "warning"
    else:
        severity = "ok"

    return LiveProbeResult(
        url=url,
        host=host,
        asset_kind=asset_kind,
        categories=categories,
        references=references,
        status=probe.status,
        content_type=probe.content_type,
        content_length=probe.content_length,
        elapsed_seconds=round(probe.elapsed_seconds, 3),
        method=probe.method,
        final_url=probe.final_url,
        severity=severity,
        issues=errors + warnings,
        error=probe.error,
    )


def select_live_targets(
    references: list[AssetReference],
    max_urls: int | None = None,
) -> list[tuple[str, str, list[str], list[str]]]:
    grouped: dict[str, list[AssetReference]] = defaultdict(list)
    for ref in references:
        grouped[normalize_url(ref.url)].append(ref)

    entries: list[tuple[str, str, list[str], list[str], str]] = []
    for url in sorted(grouped):
        refs = grouped[url]
        categories = sorted({r.category for r in refs})
        ref_labels = [f"{r.source_file}:{r.json_path}" for r in refs[:5]]
        # Prefer "image" if any reference treats this URL as an image.
        asset_kind = "image" if any(r.asset_kind == "image" for r in refs) else "link"
        parsed, _ = _safe_urlparse(url)
        host = (parsed.hostname if parsed and parsed.hostname else "<missing-host>").lower()
        entries.append((url, asset_kind, categories, ref_labels, host))

    if max_urls is None or max_urls <= 0 or len(entries) <= max_urls:
        return [(u, k, c, r) for u, k, c, r, _ in entries]

    # Round-robin across (host, primary_category) buckets so bounded samples cover every host/category.
    buckets: dict[tuple[str, str], list[tuple[str, str, list[str], list[str]]]] = defaultdict(list)
    for url, asset_kind, categories, ref_labels, host in entries:
        buckets[(host, categories[0])].append((url, asset_kind, categories, ref_labels))

    selected: list[tuple[str, str, list[str], list[str]]] = []
    ordered_keys = sorted(buckets.keys())
    idx = 0
    while len(selected) < max_urls:
        progressed = False
        for key in ordered_keys:
            bucket = buckets[key]
            if idx < len(bucket):
                selected.append(bucket[idx])
                progressed = True
                if len(selected) >= max_urls:
                    break
        if not progressed:
            break
        idx += 1
    return selected


def audit_live(
    references: list[AssetReference],
    *,
    max_urls: int | None = None,
    concurrency: int = DEFAULT_CONCURRENCY,
    timeout: float = DEFAULT_TIMEOUT_SECONDS,
    max_asset_bytes: int = DEFAULT_MAX_ASSET_BYTES,
    slow_seconds: float = DEFAULT_SLOW_SECONDS,
    prober: Callable[[str, float], ProbeResponse] = default_http_probe,
) -> dict[str, Any]:
    targets = select_live_targets(references, max_urls=max_urls)
    results: list[LiveProbeResult] = []

    safe_targets: list[tuple[str, str, list[str], list[str]]] = []
    for url, asset_kind, categories, ref_labels in targets:
        unsafe = _validate_live_target(url, check_dns=False)
        if unsafe is not None:
            results.append(
                classify_live_probe(
                    url,
                    asset_kind,
                    categories,
                    ref_labels,
                    ProbeResponse(
                        status=None,
                        content_type=None,
                        content_length=None,
                        elapsed_seconds=0.0,
                        method="HEAD",
                        error=f"unsafe_url: {unsafe}",
                    ),
                    max_asset_bytes=max_asset_bytes,
                    slow_seconds=slow_seconds,
                )
            )
        else:
            safe_targets.append((url, asset_kind, categories, ref_labels))

    worker_count = max(1, min(concurrency, max(1, len(safe_targets))))
    with ThreadPoolExecutor(max_workers=worker_count) as pool:
        future_map = {
            pool.submit(prober, url, timeout): (url, asset_kind, categories, ref_labels)
            for url, asset_kind, categories, ref_labels in safe_targets
        }
        for future in as_completed(future_map):
            url, asset_kind, categories, ref_labels = future_map[future]
            probe = future.result()
            results.append(
                classify_live_probe(
                    url,
                    asset_kind,
                    categories,
                    ref_labels,
                    probe,
                    max_asset_bytes=max_asset_bytes,
                    slow_seconds=slow_seconds,
                )
            )

    results.sort(key=lambda item: (0 if item.severity == "error" else 1 if item.severity == "warning" else 2, item.url))

    host_timings: dict[str, list[float]] = defaultdict(list)
    host_errors: Counter[str] = Counter()
    for item in results:
        host_timings[item.host].append(item.elapsed_seconds)
        if item.severity == "error":
            host_errors[item.host] += 1

    host_summary = []
    for host in sorted(host_timings):
        samples = host_timings[host]
        max_s = max(samples)
        avg_s = sum(samples) / len(samples)
        host_summary.append(
            {
                "host": host,
                "probed": len(samples),
                "errors": host_errors[host],
                "avg_seconds": round(avg_s, 3),
                "max_seconds": round(max_s, 3),
                "slow": max_s > slow_seconds,
            }
        )

    errors = [asdict(r) for r in results if r.severity == "error"]
    warnings = [asdict(r) for r in results if r.severity == "warning"]
    ok_count = sum(1 for r in results if r.severity == "ok")

    return {
        "probed_urls": len(results),
        "max_urls": max_urls,
        "concurrency": worker_count,
        "timeout_seconds": timeout,
        "max_asset_bytes": max_asset_bytes,
        "slow_seconds": slow_seconds,
        "ok_count": ok_count,
        "warning_count": len(warnings),
        "error_count": len(errors),
        "host_summary": host_summary,
        "errors": errors,
        "warnings": warnings,
        "results": [asdict(r) for r in results],
    }


def render_markdown_report(report: dict[str, Any]) -> str:
    offline = report["offline"]
    live = report.get("live")
    lines = [
        "# Remote Asset Audit Report",
        "",
        f"- Generated: `{report['generated_at']}`",
        f"- Mode: `{report['mode']}`",
        f"- Files scanned: **{len(offline['scanned_files'])}**",
        f"- Total URL references: **{offline['total_references']}** (**{offline['unique_urls']}** unique URLs across **{offline['unique_hosts']}** hosts)",
        f"- Offline issues: **{len(offline['issues'])}**",
    ]
    if live is not None:
        lines.append(
            f"- Live probes: **{live['probed_urls']}** checked — **{live['ok_count']}** ok, "
            f"**{live['warning_count']}** warnings, **{live['error_count']}** errors"
        )

    lines.extend(["", "## Scanned Sources", "", "| Source | Kind | URL References |", "| --- | --- | ---: |"])
    for item in offline["scanned_files"]:
        lines.append(f"| `{item['path']}` | {item['kind']} | {item['url_references']} |")

    lines.extend(["", "## Inventory by Host", "", "| Host | Unique URLs | References |", "| --- | ---: | ---: |"])
    for item in offline["hosts"]:
        lines.append(f"| `{item['host']}` | {item['unique_urls']} | {item['references']} |")

    lines.extend(["", "## Inventory by Category", "", "| Category | Unique URLs | References |", "| --- | ---: | ---: |"])
    for item in offline["categories"]:
        lines.append(f"| `{item['category']}` | {item['unique_urls']} | {item['references']} |")

    if offline["issues"]:
        lines.extend(["", "## Offline Violations", "", "| Code | URL | Reason |", "| --- | --- | --- |"])
        for issue in offline["issues"]:
            lines.append(f"| `{issue['code']}` | `{issue['url']}` | {issue['message']} |")

    if live is not None:
        lines.extend(
            [
                "",
                "## Live Host Summary",
                "",
                "| Host | Probed | Errors | Avg (s) | Max (s) | Slow (> threshold) |",
                "| --- | ---: | ---: | ---: | ---: | --- |",
            ]
        )
        for host in live["host_summary"]:
            slow_label = "yes" if host["slow"] else "no"
            lines.append(
                f"| `{host['host']}` | {host['probed']} | {host['errors']} | "
                f"{host['avg_seconds']:.3f} | {host['max_seconds']:.3f} | {slow_label} |"
            )

        if live["errors"]:
            lines.extend(["", "## Live Errors", "", "| Status | MIME | Elapsed (s) | Issues | URL |", "| --- | --- | ---: | --- | --- |"])
            for item in live["errors"]:
                status = str(item["status"]) if item["status"] is not None else "ERR"
                mime = item["content_type"] or "-"
                issues_str = "; ".join(item["issues"])
                lines.append(f"| `{status}` | `{mime}` | {item['elapsed_seconds']:.3f} | {issues_str} | `{item['url']}` |")

        if live["warnings"]:
            lines.extend(["", "## Live Warnings", "", "| Status | Bytes | Elapsed (s) | Issues | URL |", "| --- | ---: | ---: | --- | --- |"])
            for item in live["warnings"]:
                status = str(item["status"]) if item["status"] is not None else "ERR"
                size = str(item["content_length"]) if item["content_length"] is not None else "-"
                issues_str = "; ".join(item["issues"])
                lines.append(f"| `{status}` | {size} | {item['elapsed_seconds']:.3f} | {issues_str} | `{item['url']}` |")

    lines.append("")
    return "\n".join(lines)


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Audit bundled and OTA remote asset URLs offline and via live HTTP probes."
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--offline", action="store_true", help="Run offline URL/scheme/host validation only (default).")
    mode.add_argument("--live", action="store_true", help="Run offline checks plus bounded live HTTP probes.")
    parser.add_argument(
        "--input",
        action="append",
        type=Path,
        help="Explicit JSON file to scan (repeatable; overrides default bundled sources).",
    )
    parser.add_argument(
        "--ota-manifest",
        action="append",
        type=Path,
        default=[],
        help="Optional OTA manifest JSON path to include alongside bundled sources (repeatable).",
    )
    parser.add_argument("--max-urls", type=int, default=None, help="Maximum unique URLs to probe in --live mode.")
    parser.add_argument("--concurrency", type=int, default=DEFAULT_CONCURRENCY, help="Concurrent HTTP workers in --live mode.")
    parser.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT_SECONDS, help="Per-request timeout in seconds.")
    parser.add_argument(
        "--max-bytes",
        type=int,
        default=DEFAULT_MAX_ASSET_BYTES,
        help="Warn when an asset exceeds this byte size (default: 3 MiB).",
    )
    parser.add_argument(
        "--slow-seconds",
        type=float,
        default=DEFAULT_SLOW_SECONDS,
        help="Warn when a host response exceeds this latency in seconds (default: 3.0).",
    )
    parser.add_argument(
        "--format",
        choices=("markdown", "json"),
        default="markdown",
        help="Stdout report format (default: markdown).",
    )
    parser.add_argument("--report-md", type=Path, default=None, help="Optional file path to write the Markdown report.")
    parser.add_argument("--report-json", type=Path, default=None, help="Optional file path to write the JSON report.")
    parser.add_argument(
        "--strict-warnings",
        action="store_true",
        help="Exit non-zero if --live finds oversized/slow warnings in addition to errors.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    sources = args.input if args.input else list(DEFAULT_BUNDLED_SOURCES)
    is_live = bool(args.live)

    try:
        references, scanned_files = collect_assets(sources, ota_manifests=args.ota_manifest)
    except (OSError, ValueError) as exc:
        sys.stderr.write(f"audit-remote-assets: {exc}\n")
        return 1
    offline_report = audit_offline(references, scanned_files)

    live_report = None
    if is_live:
        live_report = audit_live(
            references,
            max_urls=args.max_urls,
            concurrency=args.concurrency,
            timeout=args.timeout,
            max_asset_bytes=args.max_bytes,
            slow_seconds=args.slow_seconds,
        )

    report = {
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "mode": "live" if is_live else "offline",
        "offline": offline_report,
        "live": live_report,
    }

    markdown = render_markdown_report(report)
    json_text = json.dumps(report, indent=2) + "\n"

    if args.report_md:
        args.report_md.parent.mkdir(parents=True, exist_ok=True)
        args.report_md.write_text(markdown, encoding="utf-8")
    if args.report_json:
        args.report_json.parent.mkdir(parents=True, exist_ok=True)
        args.report_json.write_text(json_text, encoding="utf-8")

    sys.stdout.write(json_text if args.format == "json" else markdown)

    has_errors = bool(offline_report["issues"])
    if live_report is not None:
        has_errors = has_errors or live_report["error_count"] > 0
        if args.strict_warnings and live_report["warning_count"] > 0:
            has_errors = True
    return 1 if has_errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
