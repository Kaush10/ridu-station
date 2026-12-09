# Ridu Station

Run `python3 scripts/check-style.py` and `python3 scripts/test-check-style.py` before opening a PR. The table names the checks in `scripts/check-style.py`.

| Rule | Enforcer |
| --- | --- |
| Use shared color, font, radius, and motion tokens | `literal color`, `system color`, `system font`, `literal radius`, `inline animation curve` |
| Show selection with fill | `show selection with a fill` |
| Reserve Tektur for approved CRT poster headings | `strict-3-font-law` |
| Keep Top Drawers for overview and navigation | `top-drawer-overview-only` |
| Draw every `PublicHead` wordmark with `BrushWordmark` | `public-head-brush-wordmark` |
| Wire public clients and feature entry points to UI or widgets | `anti-void-unwired-client` |
| Enable 120 Hz on iPhone and enforce render-path ceilings | `promotion-120hz-plist`, `no-sync-snapshot-blur`, `no-view-layer-shadow`, `no-live-blur-or-mask`, `no-inline-formatter`, `no-mainactor-image-decode`, `no-path-subtracting`, `no-filtered-canvas-loop`, `no-motion-surface-style`, `no-today-swiftui-menu` |
| Hide both scroll indicators directly on `ScrollView` | `hidden-scroll-indicators` |
| Use `StationDrawer` or `StationModal` for presentation | `retired sheet wrapper`, `raw presentation modifier` |
| Keep regular drawers free of close chrome, navigation bars, stacks, and opaque boxes | `drawer close chrome`, `drawer title bar`, `drawer in a NavigationStack`, `opaque PublicColor box in a drawer` |
| Guard dictionary construction against duplicate keys | `unguarded Dictionary(uniqueKeysWithValues:)` |
| Use current visual treatments and present Account directly | `retired chromatic heading`, `mock glass action`, `thumbnail frame`, `sidebar Account` |
| Keep Paper URLs debug-only, omit internal node IDs, and use the Ridu Station name | `Paper URL in non-DEBUG source`, `internal Paper node-ID comment`, `stale brand` |

For a navigation button, put `// style: allow-top-drawer-nav: <reason>` on its opening line or directly above it. A temporarily unwired declaration needs `// style: allow-unwired(GAR-XX, expires: YYYY-MM-DD)` directly above it. The waiver expires at the start of that UTC date.
