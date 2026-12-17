# OTA Catalog & Companion Artifacts

The scheduled **Update OTA catalog** workflow runs every 6 hours (`17 */6 * * *`) and atomically publishes all versioned OTA feeds to `refs/heads/catalog-data` in one Git commit whenever content changes:

| File | Purpose |
| --- | --- |
| `catalog-v1.json` | Current StationCore catalog (agents, W-Engines, Bangboos, disc sets, redemption codes, Deadly Assault bosses). |
| `catalog.json` | Compatibility catalog verified against the installed v1 reader (`5a96969786cc`). Retains its last compatible snapshot if a patch introduces newer vocabulary. |
| `events-v1.json` | Normalized live ZZZ events/calendar feed with schema version, UTC `generatedAt`, classified kinds, and extracted rewards. |
| `banners-v1.json` | Normalized live Signal Search banner feed (Exclusive & W-Engine channels) with per-version phase numbers and retained history. |
| `enka-v1.json` | Validated bundle of live Enka ZZZ game tables (`avatars`, `weapons`, `equipments`, `locs`, `property`, `weapon_level`, `weapon_star`, `equipment_level`) with shrink and corruption guards. |
| `art-manifest-v1.json` | Versioned remote HTTPS asset URL manifest covering agents, W-Engines, Bangboos, disc sets, bosses, attributes, specialties, factions, and materials, with optional fallback/mirror URLs. |
| `status-v1.json` | Lightweight client health/ops manifest (`minSupportedVersion`, `latestCatalogVersion`, artifact SHA-256 index, `upstreamHealth`, active `notices`, and `featureFlags` kill-switches). |

Base URL for clients: `https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/<filename>`.

## Publish a patch

Edit `catalog/overrides.json` once for each game patch. Keep earlier inventory edits until they are in the bundled catalog. The scheduled job applies this file after refreshing redemption codes and Deadly Assault bosses from the Wiki. Use original descriptions and verified game facts. The Enka fixtures do not grant permission to import external table dumps.

An object merges fields recursively. A null removes a field. An array replaces the whole collection. For a small inventory edit, use `upsert` with an ID, boss name, or redemption code. A Bangboo without an ID uses its name. New rows need every required field. An agent's optional `pronoun` is `she`, `he`, or `they`. Search leaves the pronoun out of its copy when the field is missing.

```json
{
  "patchVersion": "3.4",
  "agents": {"upsert": [{"id": 1011, "fullName": "Anby Demara"}]},
  "buildOverrides": {"1011": {"preferredFourPiece": [31000]}}
}
```

The grading override can also set `preferredTwoPiece` or borrow a bundled grading profile by `profileAgentID`. Omitted values inherit the agent's profile. The existing `teamCombat` section accepts agent and boss overrides.

### Ops controls (`catalog/status.json` & `catalog/art-overrides.json`)

- **`catalog/status.json`**: Controls `minSupportedVersion`, optional `latestCatalogVersion`, `notices`, and `featureFlags` (including client and server scraper kill-switches). Expired notices (`endsAt <= now`) are filtered out automatically on publish.
- **`catalog/art-overrides.json`**: Adds or overrides remote asset URLs and `fallbacks` per category (`agents`, `wEngines`, `bangboos`, `discSets`, `bosses`, `attributes`, `specialties`, `factions`, `materials`) without requiring an App Store submission.

## Artifact schemas

### `events-v1.json`
```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-12-17T18:00:00Z",
  "source": "https://starrailassistant.top/api/v1/activity/zzz-en-US.json",
  "version": "3.4",
  "versionName": "The Finality of the Day",
  "startTime": "2026-12-02T06:00:00",
  "endTime": "2027-01-13T06:00:00",
  "cover": "https://...",
  "activities": [
    {
      "id": "Special Visitor@2026-12-02 11:00:00",
      "name": "Special Visitor",
      "description": "...",
      "startTime": "2026-12-02T11:00:00",
      "endTime": "2027-02-24T05:59:59",
      "cover": "https://...",
      "kind": "login",
      "rewards": ["limited S-Rank Agent Robin"]
    }
  ]
}
```

### `banners-v1.json`
```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-12-17T18:00:00Z",
  "source": "https://zenless-zone-zero.fandom.com/wiki/Category:Signal_Searches_by_Date_Descending",
  "banners": [
    {
      "id": "Into the Flames of Life/2026-10-21",
      "name": "Into the Flames of Life",
      "channel": "exclusive",
      "featuredS": ["Phoenix Reffaella"],
      "featuredA": ["Komano Manato", "Seth Lowell"],
      "version": "3.3",
      "phase": 1,
      "startTime": "2026-10-21T11:00:00",
      "startTimeOffset": "GMT+8",
      "endTime": "2026-11-11T11:59:59",
      "endTimeOffset": null
    }
  ]
}
```

### `enka-v1.json`
```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-12-17T18:00:00Z",
  "sources": {
    "enkaApiDocs": "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/",
    "enkaPyAssets": "https://raw.githubusercontent.com/seriaati/enka-py-assets/main/data/zzz/"
  },
  "tables": {
    "avatars": {},
    "weapons": {},
    "equipments": {"Items": {}, "Suits": {}},
    "locs": {"en": {}},
    "property": {},
    "weapon_level": {"Items": []},
    "weapon_star": {"Items": []},
    "equipment_level": {"Items": []}
  }
}
```

### `art-manifest-v1.json`
```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-12-17T18:00:00Z",
  "agents": {"1011": {"url": "https://...", "circleIcon": "https://...", "fallbacks": []}},
  "wEngines": {"12001": {"url": "https://...", "fallbacks": []}},
  "bangboos": {"53001": {"name": "Penguinboo", "url": "https://...", "icon": "https://...", "fallbacks": ["https://..."]}},
  "discSets": {"31000": {"url": "https://...", "fallbacks": []}},
  "bosses": {"Kusarikku": {"url": "https://...", "fallbacks": []}},
  "attributes": {"Electric": {"url": "https://...", "fallbacks": []}},
  "specialties": {"Attack": {"url": "https://...", "fallbacks": []}},
  "factions": {"Cunning Hares": {"url": "https://...", "fallbacks": []}},
  "materials": {"Denny": {"url": "https://...", "fallbacks": []}}
}
```

### `status-v1.json`
```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-12-17T18:00:00Z",
  "minSupportedVersion": "1.0.0",
  "latestCatalogVersion": "3.4",
  "artifacts": {
    "catalog": {"file": "catalog-v1.json", "generatedAt": "...", "sha256": "..."},
    "events": {"file": "events-v1.json", "generatedAt": "...", "sha256": "..."},
    "banners": {"file": "banners-v1.json", "generatedAt": "...", "sha256": "..."},
    "enka": {"file": "enka-v1.json", "generatedAt": "...", "sha256": "..."},
    "artManifest": {"file": "art-manifest-v1.json", "generatedAt": "...", "sha256": "..."}
  },
  "upstreamHealth": {
    "events": {"status": "ok", "source": "https://...", "fallbackUsed": false}
  },
  "notices": [],
  "featureFlags": {
    "useOTACatalog": true,
    "useOTAEvents": true,
    "useOTABanners": true,
    "useOTAEnkaTables": true,
    "useOTAArtManifest": true,
    "directEventsScraperEnabled": false,
    "directBannersScraperEnabled": false,
    "directEnkaTablesEnabled": true,
    "eventsScraperEnabled": true,
    "bannersScraperEnabled": true,
    "enkaScraperEnabled": true
  }
}
```

## Resilience, floors, and rollback

- **Bounded retries & partial degradation**: Every upstream fetch uses bounded retries (`3` attempts) with exponential backoff (honoring numeric `Retry-After` up to 10s). On persistent timeout, HTTP 403/429/5xx, HTML challenge pages, or corrupt JSON, the affected feed preserves its last-known-good published snapshot (or bundled seed on first run), logs warnings in the run summary, and reports `status: "degraded"` in `status-v1.json` without blocking other feeds.
- **Inventory & table floors**: Read the diff summary in **Update OTA catalog**. Missing inventory IDs, shrunken Enka tables, or regressed event versions fail/block updates even when total counts grow. To intentionally retire an entry, remove it from the maintained inputs and select **Permit reviewed inventory removals** (`allow_shrink: true`) on a manual `workflow_dispatch` run.
- **Disabling a flaky scraper (kill-switch)**: Set the relevant flag in `catalog/status.json` to `false` (for example `"bannersScraperEnabled": false` to pause server-side banner refreshes while preserving the last good `banners-v1.json`, or `"directBannersScraperEnabled": false` for clients), merge to `main`, and trigger **Update OTA catalog**.
- **Rolling back `catalog-data`**: Never force-push `refs/heads/catalog-data`. To roll back to a known-good commit `<GOOD_SHA>` while preserving fast-forward history:
  1. Revert any bad edit to `catalog/overrides.json`, `catalog/status.json`, or `catalog/art-overrides.json` on `main`.
  2. Create a forward rollback commit on `catalog-data` pointing to `<GOOD_SHA>`'s tree:
     ```bash
     git fetch origin refs/heads/catalog-data
     HEAD_SHA=$(git rev-parse FETCH_HEAD)
     ROLLBACK=$(git commit-tree "<GOOD_SHA>^{tree}" -p "$HEAD_SHA" -m "Rollback OTA catalog-data to <GOOD_SHA>")
     git push origin "$ROLLBACK:refs/heads/catalog-data"
     ```
  3. Re-run **Update OTA catalog** manually once the issue is resolved.
