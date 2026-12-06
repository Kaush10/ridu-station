# Endgame team allocator

Create a `TeamScoringEngine` from the latest `PublicCatalog`. Pass that engine to `EndgameTeamAllocator` with the synced `AgentRoster` and an ordered list of encounters. Resolve Deadly Assault profiles by boss name or pass a `DeadlyAssaultStageBrief` for the rotation's affinities. For a Shiyu Defense room, build the profile from its `ShiyuCycle.Monster` or pass the room affinities explicitly.

Each encounter has its own ID and pins. Invalid pins return an input error. Ranked options maximize total team score with strictly disjoint teams. Creative options keep the highest-scoring plan for each pattern of primary carry archetypes by room. The default floor is 12 points per room below the best total. When a full strict plan is impossible, the allocator reserves every pin, shares available slots across rooms, and picks lenient teams in descending pin count and ascending legal candidate count. Every empty slot and scoring violation appears in the breakdown.

## Catalog updates

The bundled rows in `BundledTeamCombat.swift` cover core 1.x and 2.x agents and the named matchup fixtures. Agent identity, specialty, attribute, and faction come from `PublicCatalog`. A known agent missing a combat profile can appear in lenient results with an explicit deduction. A roster ID missing from the catalog is reported separately.

The optional schema-v1 `teamCombat` object accepts `agents` keyed by numeric AgentID strings and `bosses` keyed by boss names. Each entry replaces the corresponding bundled row in full. Fields with an implicit default can be omitted. A boss can declare archetypes under `shill` using integers from -2 through 2. Live stage affinities take precedence when a `DeadlyAssaultStageBrief` is supplied. Use the Codable representation of `TeamCombatCatalog.bundled` to seed a feed, or publish just the rows that changed. Existing feeds work with the built-in rows, and new rows can use the current mechanics vocabulary without an app update.

## Scoring and verification

Every point has a typed reason. Buffs and utility are scored in the supplier-to-consumer direction. The per-pair cap limits the benefit of listing several effects for the same interaction. Support, stun, and defense quality earns points only if a teammate uses an effect. A strongly favored archetype can waive the off-element deduction, while resistance still disqualifies a primary carry in strict mode. The defensive assist count is a planning threshold for reliable parry sequences.

`TeamScoreDelta.compare` reports score, legality, reasons, and strict rank changes across named bosses and candidate trios. The fixture ranks encode mechanics-based expectations for those squads. Gear, Mindscapes, selectable rotation buffs, rotation execution, and actual clear scores are outside the model.

The seed uses factual kit and encounter rules. Its Swift schema, tier assignments, strategy thresholds, and score weights were authored for StationCore. [Core skill reference](https://zenless-zone-zero.fandom.com/wiki/Core_Skill/List) · [Assist reference](https://zenless-zone-zero.fandom.com/wiki/Assist/List) · [Official version 2.5 lineup](https://zenless.hoyoverse.com/en-us/news/161728) · [Deadly Assault rotation record](https://zenless-zone-zero.fandom.com/wiki/Deadly_Assault/2025-11-14) · [Encounter affinities and mechanics](https://sixthstreet.wiki/encounters/)

Run the full allocation benchmark with `swift test --package-path Packages/StationCore -c release --filter EndgameAllocatorBenchmark`. The timing starts before roster preparation and ends after the selected teams are explained. The test validates each returned plan and prints sample teams for in-game checks.
