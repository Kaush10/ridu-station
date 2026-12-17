# Ridu Station v1.0 — App Store Launch & Live-Ops Kit

This guide is the public-safe pre-flight checklist, App Review defense kit, App Store Connect questionnaire mapping, and post-launch OTA runbook for **Ridu Station v1.0.0** (100% free, zero in-app purchases, zero ads, zero tracking, zero bundled HoYoverse copyrighted artwork).

---

## 1. Release Identity & URLs

| Field | Value |
| --- | --- |
| App Name | Ridu Station |
| Marketing Version | `1.0.0` (synchronized across all 4 targets) |
| Primary Bundle ID (iOS) | `com.kaush.ridustation` |
| Widgets & Live Activities ID | `com.kaush.ridustation.widgets` |
| watchOS App ID | `com.kaush.ridustation.watchkitapp` |
| watchOS Widgets ID | `com.kaush.ridustation.watchkitapp.widgets` |
| App Group | `group.com.kaush.ridustation` |
| URL Scheme | `ridustation://` |
| Pricing (v1.0) | Free — $0.00, zero in-app purchases (`RIDU_PAID_PASS` disabled, StoreKit unlinked) |
| Privacy Policy URL | `https://kaushrajesh.com/ridu-station/privacy.html` |
| Support URL | `https://kaushrajesh.com/ridu-station/support.html` |
| Marketing URL | `https://kaushrajesh.com/ridu-station/` |
| Source Repository | `https://github.com/Kaush10/ridu-station` |

---

## 2. App Review Notes (Copy-Paste Draft)

Paste the following into **App Store Connect → App Review Information → Notes** (select **"Sign-in not required"**):

> **Unofficial Fan-Made Companion (100% Free in v1.0)**
> Ridu Station is a free, open-source, unofficial companion for *Zenless Zone Zero* on iPhone and Apple Watch. It has no affiliation with HoYoverse or COGNOSPHERE PTE. LTD., collects no personal data, includes no ads or third-party tracking SDKs, and has zero in-app purchases in v1.0.
>
> **Full Guest Mode (No Sign-In Required)**
> No account or sign-in is required to review or use Ridu Station. From first launch, choose to continue as a guest (or dismiss the sign-in prompt) and open **Menu** to test:
> 1. **Events** — live event timeline and copyable redemption codes.
> 2. **Codex** — searchable reference for Agents, W-Engines, Drive Discs, Bangboo, and Boss Dossiers.
> 3. **Pulls** — exact probability planner and offline UIGF v4 JSON history import.
> 4. **Public Showcase Lookup (Enka.Network)** — open **Menu → Account → Use a showcase UID**, enter any valid public *Zenless Zone Zero* UID (for example, any public profile on `enka.network`), tap **Look up**, and tap **Add Proxy** to inspect public Agent builds and Drive Disc grading without signing in.
>
> **Optional HoYoLAB Sign-In & WKWebView Safari User-Agent Rationale**
> Players who want live Battery Charge, daily check-in, personal endgame timers, or code redemption may optionally link their existing HoYoLAB account. Sign-in opens HoYoLAB's own web login page (`account.hoyolab.com`) inside an ephemeral, non-persistent `WKWebView` (`WKWebsiteDataStore.nonPersistent()`).
> - Ridu Station sets `configuration.applicationNameForUserAgent` to Safari's mobile user-agent string solely so federated identity providers offered on HoYoLAB's login page (such as Sign in with Apple and Google OAuth popups) do not reject the login flow as an embedded web view (`disallowed_useragent`).
> - Passwords, passkeys, and verification challenges are handled exclusively on HoYoLAB's and the identity provider's pages; Ridu Station never inspects page inputs or transmits credentials to any developer server (the app has no backend server of its own).
> - Resulting session cookies (scoped strictly to `hoyolab.com` / `hoyoverse.com`) are stored only in the device-local iOS Keychain (`ThisDeviceOnly`), never sync via iCloud Keychain, and never leave the device except in direct HTTPS requests to HoYoLAB/HoYoverse.
>
> **Zero Bundled Copyrighted Game Art**
> All official game icons, character portraits, banners, and animations are streamed on-device from public endpoints (`enka.network`, public wiki/HoYoWiki CDNs) and cached locally in `Library/Caches`. No HoYoverse copyrighted artwork is bundled inside the IPA.
>
> **Apple Watch & Widgets**
> Home Screen / Lock Screen widgets, Live Activities, and the Apple Watch companion display sanitized game snapshots shared over the local App Group (`group.com.kaush.ridustation`) and WatchConnectivity; session cookies never leave the iPhone Keychain.

---

## 3. App Privacy Nutrition Label Mapping

In **App Store Connect → App Privacy**:

- **Do you or your third-party partners collect data from this app?**
  - Answer: **No, we do not collect data from this app** → displays **"Data Not Collected"** on the App Store product page.

### Why "Data Not Collected" is accurate under Apple's definitions
1. **No developer server & no analytics/advertising SDKs:** Zero data is transmitted to the developer or any analytics/ad partner.
2. **Local-only storage:** Settings, pull plans, widget presets, widget photos (picked via `PhotosPicker`), and cached artwork stay on the user's device (and App Group / WatchConnectivity for paired Apple Watch).
3. **Optional direct-to-third-party user requests:** When a user voluntarily signs in to HoYoLAB or queries a public UID on `enka.network`, requests go directly from the user's device to that service under the user's own session/action—Ridu Station never routes, logs, or collects those credentials or records.
4. **Diagnostics:** Unified OS logs contain fixed non-identifying labels only; MetricKit payloads (up to 16 local summaries) stay on-device and are only exported if the user manually initiates **Settings → Export diagnostics**.
5. **Privacy Manifests (`PrivacyInfo.xcprivacy`):** All 4 targets declare:
   - `NSPrivacyTracking = false`
   - `NSPrivacyTrackingDomains = []`
   - `NSPrivacyCollectedDataTypes = []`
   - `NSPrivacyAccessedAPITypes`:
     - `NSPrivacyAccessedAPICategoryUserDefaults`: `CA92.1` (app preferences), `1C8F.1` (shared App Group preferences)
     - `NSPrivacyAccessedAPICategoryFileTimestamp`: `C617.1` (local container/cache timestamp management)

---

## 4. Export Compliance

- **Does your app use encryption?**
  - All 4 targets set `ITSAppUsesNonExemptEncryption = NO` (`<false/>`) in their `Info.plist`.
- **Justification:** Ridu Station uses only standard Apple OS HTTPS/TLS (`URLSession` / `WKWebView`), iOS Keychain, and Apple-provided system cryptography (SHA-256 checksums for local backup integrity). It implements no proprietary or non-exempt cryptographic algorithms.
- **Automated check:** `scripts/check-release-hygiene.py` fails CI and archive verification if any of the 4 `Info.plist` files omits `ITSAppUsesNonExemptEncryption = false`.

---

## 5. Age Rating Questionnaire

Recommended answers in **App Store Connect → App Information → Age Rating**:

| Question | Answer | Rationale |
| --- | --- | --- |
| Cartoon or Fantasy Violence | None | Companion utility / reference tool; no gameplay violence depicted |
| Realistic Violence | None | None |
| Prolonged Graphic or Sadistic Realistic Violence | None | None |
| Profanity or Crude Humor | None | None |
| Mature/Suggestive Themes | None | None |
| Horror/Fear Themes | None | None |
| Medical/Treatment Information | None | None |
| Alcohol, Tobacco, or Drug Use or References | None | None |
| Simulated Gambling | None | Probability calculator only; no wagering, no currency purchases, no simulated slot/gacha rolling |
| Sexual Content or Nudity | None | None |
| Graphic Sexual Content and Nudity | None | None |
| Contests | None | None |
| Unrestricted Web Access | No | Ephemeral `WKWebView` is restricted strictly to optional HoYoLAB sign-in/verification; no general web browser |
| Gambling (Real-Money) | No | None |
| User-Generated Content / Messaging | No | No social feed, chat, or user uploads |

- **Expected Rating:** **4+** (or **12+** if Apple requests matching *Zenless Zone Zero*'s teen theme for streamed character/boss reference copy; 4+ is standard for pure reference/tracker companions with no gambling or unrestricted browsing).

---

## 6. Guideline Pre-Flight Checklist (2.23 / 4.1 / 5.1.1 / 5.2.1)

### Guideline 2.23 — iCloud Data Storage Guidelines
- [ ] All downloaded/streamed artwork, wiki responses, and regenerable caches are stored under `Library/Caches` (never in `Documents/` where iCloud Backup would bloat).
- [ ] User-created data (archive JSON, pull history, plans, widget presets) is small, structured JSON in Application Support / App Group container.
- [ ] Optional CloudKit private database sync only runs when the build is explicitly signed with the iCloud entitlement (`StationCloudKitContainer` key present alongside the entitlement); unsigned/unentitled builds never invoke `CKContainer`.

### Guideline 4.1 — Copycats & Original Design
- [ ] App name (**Ridu Station**), icon, and desk-instrument hardware UI are original and distinct from HoYoverse's official apps (*HoYoLAB*, *Zenless Zone Zero*).
- [ ] App Store description, screenshots, and web pages clearly lead with "unofficial fan-made companion" and never imply official endorsement.
- [ ] Zero third-party or HoYoverse logos appear in the app icon or App Store icon metadata.

### Guideline 5.1.1 — Data Collection, Storage & Accountless Access
- [ ] Full Guest Mode works immediately on first launch (Events, Codes, Codex, Pulls planner, UIGF v4 import, and public Enka UID lookup require zero login).
- [ ] HoYoLAB sign-in is strictly optional and clearly labeled as connecting directly to HoYoLAB.
- [ ] Privacy Policy URL (`https://kaushrajesh.com/ridu-station/privacy.html`) and Support URL (`https://kaushrajesh.com/ridu-station/support.html`) are live, mobile-friendly, HTTPS, and match app behavior line-for-line.
- [ ] Clear sign-out (**Account → Sign out of HoYoLAB**) and data deletion instructions exist both in-app and on the web pages.

### Guideline 5.2.1 — Intellectual Property
- [ ] Unofficial fan-made non-affiliation notice naming *Zenless Zone Zero*, *HoYoverse*, and *COGNOSPHERE PTE. LTD.* appears in `PRIVACY.md`, `docs/privacy.html`, `docs/support.html`, `docs/index.html`, and App Store metadata.
- [ ] Zero HoYoverse copyrighted game artwork or Inter-Knot ticket PNGs are bundled inside the app (`THIRD_PARTY_NOTICES.md` is bundled in `RiduStation.app` and credits all open-source licenses, fonts, and streamed data sources).
- [ ] Zero paid assets, StoreKit references, alternate paid icons, or external HoYoverse top-up/payment links exist in the Release binary (`RIDU_PAID_PASS` unset).

### Mechanical Pre-Archive Verification Gate
Run all checks before uploading a build to App Store Connect:

```bash
python3 scripts/check-privacy-manifests.py --verbose
python3 scripts/test-check-privacy-manifests.py
python3 scripts/test-check-release-hygiene.py
python3 scripts/check-release-hygiene.py --source-only
python3 scripts/check-release-hygiene.py --archive /path/to/RiduStation.xcarchive
plutil -lint \
  Apps/RiduStation/PrivacyInfo.xcprivacy \
  Apps/RiduStationWatch/PrivacyInfo.xcprivacy \
  Extensions/RiduStationWidgets/PrivacyInfo.xcprivacy \
  Extensions/RiduStationWatchWidgets/PrivacyInfo.xcprivacy
```

> **Pre-submission archive blocker note:** Ensure any placeholder media named `*-temp.*` (specifically `Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Welcome/FirstSignal-temp.mp4` on base `main`) is replaced with its final production asset name before cutting the Release `.xcarchive`. `scripts/check-release-hygiene.py --archive` rejects `*-temp.*` files unconditionally.

---

## 7. Post-Launch OTA Catalog Update & Rollback Runbook

Ridu Station v1.0 streams game catalog updates (redemption codes, Deadly Assault rotations, new agents/W-Engines/grading overrides) from the `catalog-data` branch without requiring an App Store binary update:

- **Primary v1.0 endpoint:** `https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/catalog-v1.json`
- **Legacy compatibility endpoint:** `https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/catalog.json`
- **Fallback if offline or unreachable:** Bundled `Packages/StationCore/Sources/StationCore/Bundled/Catalog/*.json` and `Bundled/Enka/*.json` inside the binary.

### Routine Patch Publication (New Game Version / Codes / Bosses)
1. **Scheduled automatic updates:** `.github/workflows/update-catalog.yml` runs every 6 hours (`17 */6 * * *`), refreshes Wiki redemption codes and Deadly Assault bosses, applies `catalog/overrides.json`, validates decoding against `StationCore` (`publishedCatalogDecodes`) and the pinned installed v1 reader (`selectCatalogForInstalledReader`), and commits only if changed.
2. **Patch-day manual edits:**
   - Update `catalog/overrides.json` on `main` (see `catalog/README.md` for `upsert`, `buildOverrides`, and `teamCombat` schema).
   - Test locally before merging:
     ```bash
     python3 scripts/test-build-catalog.py
     python3 scripts/build-catalog.py --overrides catalog/overrides.json --output /tmp/catalog.json
     ```
   - Merge to `main` and trigger **Actions → Update OTA catalog → Run workflow**.
   - Inspect the workflow run summary's inventory diff. If an entry was intentionally retired, re-run with `allow_shrink = true` (**Permit reviewed inventory removals**).

### Emergency OTA Rollback (< 2 Minutes)
If a published `catalog-data` commit introduces bad data or breaks parsing for live users:

1. **Inspect `catalog-data` commit history:**
   ```bash
   git fetch origin catalog-data
   git log --oneline -n 10 origin/catalog-data
   ```
2. **Identify the last known-good commit SHA** (`<GOOD_SHA>`).
3. **Publish a forward rollback commit** (preferred over force-push so audit history stays intact and CDN caches invalidate cleanly):
   ```bash
   git checkout -B rollback-catalog origin/catalog-data
   git checkout <GOOD_SHA> -- catalog-v1.json catalog.json
   git commit -m "revert(catalog): roll back OTA catalog to <GOOD_SHA>"
   git push origin rollback-catalog:catalog-data
   ```
4. **Verify live raw endpoint:**
   ```bash
   curl -fsSL "https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/catalog-v1.json" | python3 -m json.tool > /dev/null && echo "OK"
   ```
5. **Prevent the next 6-hour scheduled run from re-publishing the broken state:**
   - If the bad data came from `catalog/overrides.json`, revert the offending commit on `main`.
   - If the bad data came from an upstream Wiki format change, either fix `scripts/build-catalog.py` on `main` or temporarily disable the `Update OTA catalog` workflow in GitHub Actions until patched.

### Bundled Fallback Integrity
Because v1.0 clients automatically fall back to their bundled JSON snapshots (`catalog.json`, `events-zzz-en-US.json`, `banners-fandom.json`, `codex-art-sources.json`, `Bundled/Enka/*.json`) whenever an OTA response is unreachable or fails schema decoding, a corrupted or offline remote endpoint will never brick installed apps.
