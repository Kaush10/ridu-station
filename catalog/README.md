# Publish a patch

Edit `overrides.json` once for each game patch. Keep earlier inventory edits until they are in the bundled catalog. The scheduled job applies this file after refreshing redemption codes and Deadly Assault bosses from the Wiki. Use original descriptions and verified game facts. The Enka fixtures do not grant permission to import external table dumps.

An object merges fields recursively. A null removes a field. An array replaces the whole collection. For a small inventory edit, use `upsert` with an ID, boss name, or redemption code. A Bangboo without an ID uses its name. New rows need every required field. An agent's optional `pronoun` is `she`, `he`, or `they`. Search leaves the pronoun out of its copy when the field is missing.

```json
{
  "patchVersion": "3.4",
  "agents": {"upsert": [{"id": 1011, "fullName": "Anby Demara"}]},
  "buildOverrides": {"1011": {"preferredFourPiece": [31000]}}
}
```

The grading override can also set `preferredTwoPiece` or borrow a bundled grading profile by `profileAgentID`. Omitted values inherit the agent's profile. The existing `teamCombat` section accepts agent and boss overrides.

Read the inventory diff in the **Update OTA catalog** run summary. A missing inventory ID fails publication even when the total count grows. To retire an entry, remove it from the maintained inputs and select **Permit reviewed inventory removals** on a manual run. Each later scheduled run checks against both the bundle and the last publication.

The workflow publishes both files in one Git commit. Current clients use `catalog-v1.json`. The installed v1 reader at commit `5a96969786cc` checks each candidate for `catalog.json`. That endpoint keeps its last verified copy when a patch introduces vocabulary the installed reader cannot decode.
