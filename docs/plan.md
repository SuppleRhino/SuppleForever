# SuppleForever - build plan

Target: World of Warcraft: Forever live client, 1.60.1, TOC interface `16001`.
New repo `C:\Users\Dean\SuppleForever`, addon folder `SuppleForever` at the repo
root. Combines SuppleStonks (auction pricing, profit ranking, affordable batches,
buy list) and SuppleCrafter (Professions Add button, movable tracker, bag/bank
counts, craft progress and Done) into one addon.

## Confirmed brief

1. **Name:** SuppleForever, new repo and addon folder.
2. **Purpose:** one addon for planning profitable crafts and tracking the
   materials and completion of the recipes you decide to make.
3. **Formats:** WoW Forever addon, Lua 5.1, `Interface 16001`, ZIP release with
   a top-level `SuppleForever/` folder, GitHub release and one site card on
   `supplerhino.github.io/wow-tools.html`.
4. **Functionality:**
   - Everything from SuppleStonks: recipe capture per character, read-only
     auction scan, profit ranking with 5% listing fee, affordable batch and
     buy list, Send to chat.
   - Everything from SuppleCrafter: "Add to Tracker" button in the Professions
     window, tracker with `Bag / Bank` and `Need` rows, quantity 1-999,
     remove/collapse/clear/lock/drag/resize, craft progress and **Done** badge,
     `/sc` toggle, per-character persistence.
   - Replace SuppleStonks' separate "Track Plan" tracker: the plan's
     `targetCrafts` quantity and recipe go straight into SuppleForever's
     SuppleCrafter tracking list, which opens.
   - `/sf` primary slash command; `/ss` and `/sc` aliases preserved.
5. **Other:** native WoW UI only; existing SuppleStonksDB (account prices and
   plans) and SuppleCrafterDB (per-character tracker) preserved by declaring
   both SavedVariables directives. Old addons and their repos stay untouched.
   On the site, one SuppleForever card replaces the SuppleStonks and
   SuppleCrafter cards; Companion cards stay. No licence specified (all rights
   reserved, matching SuppleCrafter).

## Architecture

Namespace isolation in one addon:

- `Crafter_Core.lua` and `Crafter_UI.lua` use `root.Crafter`.
- `Stonks_Engine.lua`, `Stonks_Core.lua`, `Stonks_Recipes.lua`,
  `Stonks_Scanner.lua`, `Stonks_UI.lua` use `root.Stonks`; `Engine.lua` stays a
  plain Lua module exposed as `root.Stonks.Engine` and `_G.SuppleForeverEngine`.
- `Bridge.lua` owns `/sf`, aliases, and `Stonks.TrackPlanToCrafter(record)`.

TOC load order: Engine, Crafter_Core, Crafter_UI, Stonks_Core, Stonks_Recipes,
Stonks_Scanner, Stonks_UI, Bridge.

SuppleStonks' duplicate tracker window (UI.lua roughly lines 754-1395) and all
`M.RefreshTracker` / `M.OpenTracker` / `M.HideTracker` / `/ss list` paths are
removed. `d.trackButton` stays in the detail pane and calls the bridge.

## Phase weights and checkpoints

| Phase | Weight | Checkpoint |
| --- | --- | --- |
| Planning + brief | 10 | 10 |
| API + codebase discovery | 10 | 20 |
| Namespace split and module copy | 15 | 35 |
| Remove duplicate tracker + bridge | 20 | 55 |
| Combined test suites + integration tests | 15 | 70 |
| Verification (syntax, tests, scans) | 10 | 80 |
| Review gates (scanners, fresh-context review, scorecard) | 10 | 90 |
| Release (zip, GitHub, site, report) | 10 | 100 |

## Verification and rollback

- Lua 5.1: `luac5.1.exe -p` on every `.lua`; `lua5.1.exe tests\run.lua` for
  combined suites (SuppleCrafter core + smoke, SuppleStonks engine + scanner +
  addon smoke, and new SuppleForever integration tests).
- `tools\check.ps1` wraps syntax, tests, ASCII source check and version
  consistency; `tools\build-zip.ps1` builds `dist\SuppleForever-<version>.zip`
  and SHA-256; GitHub release asset SHA must match.
- No live game client here; in-game checklist goes to the user.
- Rollback: git commits per phase, plus untouched SuppleCrafter and
  SuppleStonks repos as the last known good addons.
