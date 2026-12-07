---
name: paper-craft
description: Use when designing or reviewing Ridu Station artboards in Paper, promoting a wave to the Golden Spec, or implementing or reviewing SwiftUI against Paper.
---

# Ridu Station Paper craft

## Golden Spec and theme tokens

- Treat one Golden Spec file as `main`. Keep only the canonical Component Kit and promoted screens there. Run heavy explorations and multi-round arenas in separate per-wave scratch files as branches.
- For a new theme or skin, clone the Golden Spec with `create_file(cloneFileId)` to preserve its token bindings.
- Before creating or editing styles in a tokenized file, call `get_tokens`. Call it again if `contentHash.tokens` changes.
- Reuse the file's CSS custom properties, including `var(--color-*)` and `var(--radius-*)`. Use existing color tokens in `color-mix(...)`, for gradient stops and shadow colors, and for SVG `fill` and `stroke`. Never give an existing token a second name.
- During Promote & Clean, apply each global change to every affected Golden Spec page in the same pass. Check wordmarks, display headings, dropdowns, and Top Drawer chrome wherever the changed rule applies.
- Before deleting or archiving a scratch page or file, verify directly in Paper that the Golden Spec contains the promoted version of every board on it.

## Shared chrome

Clone Top Drawers, Sidebars, Headers, Bezels, Regular Drawers, and Official Art from their canonical kits with `paper.duplicate_nodes`. Edit only the inner slot in scope. Never redraw shared chrome from prose. Keep frozen personal reference pages `00–08` read-only.

## Typography

| Where | Treatment |
| --- | --- |
| Top Drawer page wordmarks for `today`, `events`, `endgame`, `agents`, `pulls`, `codex`, and `settings` | Render `BrushWordmark` in Planet Kosmos at 35.2 pt high. Use the S3 Blind Anodized CNC Cut finish. |
| Artistic CRT poster and hero headings | Reserve Tektur 800 with the D3 steel gradient for Today CRT hero cards, Agent showcase and dossier cards, Boss CRT cards, and Event poster cards. |
| Regular UI | Use SF Pro for headings, sheet and drawer titles, section headers, plan and option titles, settings labels, and all numeric readouts. |

## Drawers and controls

- Keep all three Top Drawer detents for overview and navigation only. Use the LCD drum in Compact, an overview in Medium, and overview and navigation in Expanded. Place actions that change data or settings outside the Top Drawer.
- Present regular drawers with `StationDrawer`. Omit close chrome, `NavigationStack`, and opaque `PublicColor` boxes.
- Build inline dropdown triggers as a `Menu` with bare text and `chevron.up.chevron.down`. Omit pill or capsule backgrounds and borders.
- Keep raised chrome static. Park the glint and omit animated sweeps. Use black or sunken wells sparingly.

## Paper and SwiftUI verification

Target a 402 × 874 pt frame for iPhone 18 Pro @3x. For a Paper-only pass, make all edits in Paper and leave Swift, Xcode, and repository files untouched.

Before coding a SwiftUI pass, extract the exact JSX and styles from each target Paper artboard. Before marking the wave done, compare each target artboard side by side with its matching @3x Simulator capture. Keep Paper URLs in debug-only Swift code and omit internal Paper node-ID comments. `scripts/check-style.py` enforces both rules.
