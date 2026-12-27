# Apex Relics (Phase 0 Core + Phase 1 Vertical Slice) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the complete offline-tested Phase 0 core framework, visual/audio asset pipeline, and Phase 1 6-character vertical slice (#1 Isaac, #2 Magdalene, #11 The Lost, #18 Tainted Isaac, #20 Tainted Cain, #28 Tainted Lost) of the *Apex Relics* Quality 5 character-exclusive mod for *The Binding of Isaac: Repentance* (v1.7.9b) & *Repentance+*.

**Architecture:** Modular Lua 5.3 mod running on REPENTOGON (`1.0.12e` shared baseline + capability-probed `Rep+` native hooks via `core/compat.lua`). All 34 collectibles are declared in `content/items.xml` with `quality="4" tags="quest"` and kept out of static `content/itempools.xml`; runtime pool isolation, real-pedestal natural ascension, Mom's Apex Pity Altar, Q5 VFX/Giantbook, EID, and MCM live in `scripts/core/`, while each character's relic logic lives in an isolated `scripts/items/{normal,tainted}/*.lua` module. Because the game client is not installed locally yet, every core module and character mechanic is TDD-verified offline on an embedded **Lua 5.3 VM (`fengari`)** running a deterministic Isaac + REPENTOGON mock harness across BOTH `1.0.12e` and `repentance_plus` profiles, plus a Python XML/PNG/ANM2 validator.

**Tech Stack:** Lua 5.3, REPENTOGON (`1.0.12e` & Repentance+ dual-compatible API), XML (`items.xml`, `itempools.xml`, `giantbook.xml`, `sounds.xml`, `metadata.xml`), ANM2, EID, MCM, Node.js + `fengari` (Lua 5.3 VM for offline TDD), Python 3.13 + Pillow 13 (procedural 32×32 pixel art, VFX spritesheets, WAV chimes, XML/asset linting), PowerShell 5.1 (`build.ps1`).

**Spec:** `d:\gemini\mods\binding-of-isaac\ApexRelics\docs\superpowers\specs\2026-12-27-apex-relics-design.md`

---

## Scope Check

Per Spec §6, the full 34-character mod is split into **three independently shippable plans**:
- **Plan 1 (This Document):** Phase 0 Core Foundation + Visual/Asset Baseline + Phase 1 6-Character Vertical Slice Demo (#1 Isaac, #2 Magdalene, #11 The Lost, #18 T. Isaac, #20 T. Cain, #28 T. Lost) + packaging script. Produces a complete, drop-in playable mod verified offline across both REPENTOGON profiles.
- **Plan 2 (Follow-up after in-game validation):** Phase 2 — Remaining 14 Normal characters (2 batches of 7).
- **Plan 3 (Follow-up):** Phase 3 — Remaining 14 Tainted characters + final Local Co-op / Clicker regression & Workshop release packaging.

---

## Global Constraints

- **Project Root:** `d:\gemini\mods\binding-of-isaac\ApexRelics\` (no files in `d:\gemini\` root; release `.zip` archives go to `d:\gemini\mods\binding-of-isaac\archives\`).
- **Dual REPENTOGON Baseline:** Must run cleanly on BOTH pure Repentance v1.7.9b (`REPENTOGON 1.0.12e`) and Repentance+ (modern REPENTOGON); capability detection in `scripts/core/compat.lua` with zero hardcoded version-string crashes.
- **No `items_metadata.xml`:** In Repentance custom mods, inline `quality="4" tags="quest"` on `<passive>` inside `content/items.xml` is the modern standard (adding `items_metadata.xml` risks clobbering vanilla item qualities).
- **Soulbound Quest Tag:** All 34 relics carry `tags="quest"` and `quality="4"` in `content/items.xml` (presented visually & in EID as **Quality 5**). `content/itempools.xml` stays empty (`<itempools />`).
- **Mode & Multiplayer Scope (v1):** Normal & Hard modes only (Greed / Greedier explicitly skipped in v1); Singleplayer + Local Co-op only (no Repentance+ Online Co-op netcode sync).
- **Non-Lethal Mom Altar:** Apex Altar spawns once per run after Mom kill (Depths II / Necropolis II / Dank Depths II / Mausoleum II) for uncollected players when MCM pity is enabled; payment MUST NEVER kill or soft-lock any character.
- **Clean Packaging:** `build.ps1` computes relative paths from `$PSScriptRoot`, stages in `dist/`, outputs to `..\archives\`, and excludes `DEVLOG.md`, `docs/`, `tests/`, `tools/`, `.git/`.

---

## Review Focus

Five high-risk failure modes implied by the spec that could silently break gameplay — each pinned by an explicit test in its owning task:

1. **Non-pedestal `GetCollectible` spam & Spindown Dice bleed:** Lemegeton wisps, Metronome, Bag of Crafting probes (`Decrease == false`), Glitched Crown 5-roll cycling, or Spindown Dice (`id - 1`) must NEVER consume the run's natural relic opportunity or yield another character's 33 relics. → **Pinned in Task 4 (`tests/test_pool_manager.lua`)**.
2. **Lethal/blocked Mom Pity Altar & Co-op theft:** A 1/2-heart standard player, 0-coin Keeper with <2 passives, or 0-passive Lost colliding with Mom's Apex Altar must NEVER die or soft-lock; a P2 of a different character touching P1's altar must NOT steal or pay for it. → **Pinned in Task 5 (`tests/test_altar_manager.lua`)**.
3. **Corrupt save data & Glowing Hourglass rewind desync:** Empty/malformed save JSON must recover cleanly without Lua errors; Glowing Hourglass load must roll back room-scoped `relicSpawned` and `altarSpawned` flags while R Key resets only uncollected players. → **Pinned in Task 3 (`tests/test_save_manager.lua`)**.
4. **Tainted Isaac swap-loop & Isaac battery-farm / Boss-pool Q4 exhaustion:** Repeatedly swapping A ↔ B on one pedestal as Tainted Isaac must imprint each `CollectibleType` only once per run; rerolling one pedestal with infinite charges as Isaac must cap imprints at 4 per pedestal and cap quality floor safely when a pool has no Q4 items (e.g., Boss pool). → **Pinned in Task 8 (`tests/test_01_isaac.lua`) & Task 11 (`tests/test_18_t_isaac.lua`)**.
5. **Tainted Cain recipe-overwrite & Tainted Lost shield-shatter streak / recursion:** Tainted Cain Overclock Alchemy must NEVER replace the player's crafted item; Tainted Lost shield shatter must reset the 5-room no-hit streak, drop reward Holy Cards on the floor without overwriting held cards, and never trigger recursive damage loops. → **Pinned in Task 12 (`tests/test_20_t_cain.lua`) & Task 13 (`tests/test_28_t_lost.lua`)**.

---

## File Structure

| Path | Responsibility |
| :--- | :--- |
| `metadata.xml` | Mod metadata (`Apex Relics`, version `0.1.0`, directory `ApexRelics`) |
| `main.lua` | Entrypoint, REPENTOGON presence guard + on-screen warning, core & item module bootstrap |
| `content/items.xml` | All 34 `<passive>` definitions (`quality="4" tags="quest"`, full `cache` flags, icon filenames) |
| `content/itempools.xml` | Empty `<itempools />` (zero static pool pollution) |
| `content/giantbook.xml` | Custom Q5 awakening giantbook overlay definition (`ApexRelicAwaken`) |
| `content/sounds.xml` | Custom awakening chime & altar payment SFX definitions |
| `scripts/core/compat.lua` | `1.0.12e` vs `repentance_plus` capability probing, JSON codec, shared wrappers |
| `scripts/core/registry.lua` | All 34 character definitions, sub-form mapping, natural pools, altar archetypes, item ID resolution |
| `scripts/core/save_manager.lua` | Per-run & per-player-slot state persistence, Glowing Hourglass snapshot/rollback, R Key lifecycle |
| `scripts/core/pool_manager.lua` | Real-pedestal natural ascend, Spindown/Chaos guard, Death Certificate injection, Local Co-op lock, T. Lazarus Flip mirror |
| `scripts/core/altar_manager.lua` | Mom boss kill detection, safe grid placement, 3 non-lethal cost archetypes, price render & purchase execution |
| `scripts/core/q5_vfx.lua` | Rotating gold-violet pedestal halo + starlight particles, Giantbook awakening & SFX trigger |
| `scripts/core/eid_integration.lua` | `[Q5]` custom inline icon + CN/EN EID descriptions for all 34 relics + dynamic Altar cost preview |
| `scripts/core/mcm_config.lua` | Mod Config Menu registration (Pity Altar toggle, Spawn Rate preset, Giantbook animation toggle) |
| `scripts/items/normal/01_isaac.lua` | #1 Isaac — *Genesis Die* (active reroll imprints, escalating quality floor, no-hit Boss +3 charges) |
| `scripts/items/normal/02_magdalene.lua` | #2 Magdalene — *Chalice of Overflow* (full-HP heart pickup, overflow stacks, crimson rings & heal burst) |
| `scripts/items/normal/11_lost.lua` | #11 The Lost — *Lantern of the Beyond* (pass-through scaling, room-entry wave, Mantle break fury & 3-kill reforge) |
| `scripts/items/tainted/18_t_isaac.lua` | #18 Tainted Isaac — *Echoing Chest* (evicted-item permanent imprint, Q3–Q4 Echo Core orb, once-per-ID dedupe) |
| `scripts/items/tainted/20_t_cain.lua` | #20 Tainted Cain — *Philosopher's Crucible* (floor sweep transmutation + lossless Overclock Alchemy; dual-profile) |
| `scripts/items/tainted/28_t_lost.lua` | #28 Tainted Lost — *Shattered Sanctity* (no-hit stacks, 5-room floor Holy Card drop, shield shatter nova) |
| `tools/test-runner/package.json` & `run_tests.js` | Offline Lua 5.3 VM (`fengari`) test runner supporting `--profile 1.0.12e` and `--profile repentance_plus` |
| `tests/mock_isaac.lua` | Deterministic Isaac + REPENTOGON mock runtime (entities, pools, rooms, players, callbacks, EID, MCM, Hourglass) |
| `tools/generate_assets.py` | Procedural Pillow 13 pixel-art generator (34× 32×32 icons, Q5 aura/altar/EID/Giantbook PNGs + ANM2s + WAVs) |
| `tools/validate_mod.py` | Static XML schema, 34-entry cross-check, PNG dimension, and ANM2 reference validator |
| `build.ps1` | Clean release archiver writing `..\archives\ApexRelics-v0.1.0-vertical-slice.zip` (excludes dev/test/doc files) |

---

## Tasks

### Task 1: Project Skeleton, Offline Lua 5.3 Test Harness & Mod XML Definitions

**Files:**
- Create: `metadata.xml`, `.gitignore`
- Create: `content/items.xml`, `content/itempools.xml`, `content/giantbook.xml`, `content/sounds.xml`
- Create: `tools/test-runner/package.json`, `tools/test-runner/run_tests.js`
- Create: `tests/mock_isaac.lua`, `tests/test_harness_spec.lua`
- Create: `tools/validate_mod.py`

**Interfaces:**
- Produces (Test CLI): `node tools/test-runner/run_tests.js [--profile 1.0.12e|repentance_plus] <test_file.lua ...|--all>` → exits `0` on all pass, non-zero on failure.
- Produces (`tests/mock_isaac.lua`): Global `MockIsaac.Reset(profile)` installing `Isaac`, `Game`, `ModCallbacks`, `PlayerType`, `ItemPoolType`, `CollectibleType`, `PickupVariant`, `EntityType`, `CacheFlag`, `LevelStage`, `StageType`, `RoomType`, `UseFlag`, `DamageFlag`, `TearFlags`, `SoundEffect`, `Card`, `Vector`, `Color`, `Sprite`, `SFXManager`, `ItemOverlay`, `REPENTOGON`, `RegisterMod`, plus helper simulators (`MockIsaac.CreatePlayer`, `MockIsaac.SpawnPickup`, `MockIsaac.FireCallback`, `MockIsaac.AddEnemy`, `MockIsaac.SetRepentogonEnabled`).
- Produces (`tools/validate_mod.py`): `py -3 tools/validate_mod.py [--skip-assets]` validating XML well-formedness, 34 unique `<passive>` items with `quality="4"` and `tags="quest"`, empty `<itempools />`, valid `giantbook.xml` & `sounds.xml`.

- [ ] **Step 1: Initialize git repo and install offline Lua 5.3 test runner (`fengari`)**

Initialize `git init` inside `d:\gemini\mods\binding-of-isaac\ApexRelics\`, add `.gitignore` (ignoring `tools/test-runner/node_modules/`, `dist/`, `__pycache__/`), create `tools/test-runner/package.json` depending on `fengari`, and run:
```powershell
npm --prefix tools/test-runner install --no-audit --no-fund
```
Expected: `fengari` installed cleanly with exit code `0`.

- [ ] **Step 2: Write the failing harness smoke test (`tests/test_harness_spec.lua`)**

```lua
local T = require("tests.mock_isaac")

return {
    ["switches cleanly between 1.0.12e and repentance_plus profiles"] = function()
        T.Reset("1.0.12e")
        assert(REPENTOGON == true)
        assert(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD ~= nil)
        assert(ModCallbacks.MC_TRY_ADD_TO_BAG_OF_CRAFTING == nil)

        T.Reset("repentance_plus")
        assert(ModCallbacks.MC_TRY_ADD_TO_BAG_OF_CRAFTING ~= nil)
        assert(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING ~= nil)
    end,
    ["resolves all 34 custom passive item IDs from content/items.xml"] = function()
        T.Reset("1.0.12e")
        assert(Isaac.GetItemIdByName("Genesis Die") > 0)
        assert(Isaac.GetItemIdByName("Chains of Reckoning") > 0)
        assert(Isaac.GetGiantBookIdByName("ApexRelicAwaken") > 0)
    end,
}
```

- [ ] **Step 3: Run test to verify it fails before implementation**

Run: `node tools/test-runner/run_tests.js tests/test_harness_spec.lua`
Expected: FAIL (`run_tests.js` / `mock_isaac.lua` not yet created).

- [ ] **Step 4: Implement `tools/test-runner/run_tests.js`, `tests/mock_isaac.lua`, XML files, and `tools/validate_mod.py`**

- Create `metadata.xml` (`name="Apex Relics"`, `directory="ApexRelics"`, `version="0.1.0"`, `visibility="Private"`).
- Create `content/items.xml` (`<items gfxroot="gfx/items/" version="1">`) containing all 34 `<passive>` definitions matching Spec §5 English names, `quality="4"`, `tags="quest"`, `gfx="collectibles_apex_NN_<slug>.png"`, `cache="all"`, and thematic descriptions. Do NOT create `items_metadata.xml`.
- Create `content/itempools.xml` (`<itempools />`), `content/giantbook.xml` (`ApexRelicAwaken`), and `content/sounds.xml` (`ApexRelicAwakenSfx`, `ApexAltarPaySfx`).
- Implement `tools/test-runner/run_tests.js` loading Lua 5.3 via `fengari` with `package.path` rooted at the mod directory and CLI `--profile` / `--all` support.
- Implement `tests/mock_isaac.lua` parsing `content/items.xml` & `content/giantbook.xml` dynamically so `Isaac.GetItemIdByName` and `Isaac.GetGiantBookIdByName` mirror real game ID assignment; expose both `"1.0.12e"` (omitting `v1.1.0+` callbacks) and `"repentance_plus"` (including `v1.1.0+` callbacks) profiles.
- Implement `tools/validate_mod.py` verifying XML structure, all 34 quest passives, empty `itempools.xml`, and (when `--skip-assets` is absent) every referenced PNG/ANM2/WAV file.

- [ ] **Step 5: Run harness tests & XML validator**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_harness_spec.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_harness_spec.lua; py -3 tools/validate_mod.py --skip-assets
```
Expected: Both Lua test runs PASS (2/2) and `validate_mod.py` exits `0` reporting 34 valid quest passives.

- [ ] **Step 6: Commit**

```powershell
git add .gitignore metadata.xml content/ tools/ tests/ docs/
git commit -m "chore: scaffold Apex Relics XML definitions and offline Lua 5.3 test harness"
```

---

### Task 2: Dual-Version Compatibility Shim (`compat.lua`) & 34-Character Registry (`registry.lua`)

**Files:**
- Create: `scripts/core/compat.lua`
- Create: `scripts/core/registry.lua`
- Test: `tests/test_compat_registry.lua`

**Interfaces:**
- Consumes: Repentance/REPENTOGON globals (`REPENTOGON`, `ModCallbacks`, `Isaac`, `PlayerType`, `ItemPoolType`, `ItemOverlay`).
- Produces (`scripts/core/compat.lua`):
  - `Compat.IsRepentogonLoaded() -> boolean`
  - `Compat.HasCallback(callbackName: string) -> boolean`
  - `Compat.GetProfile() -> "1.0.12e" | "repentance_plus"`
  - `Compat.GetItemQuality(itemId: number) -> number`
  - `Compat.ShowGiantbook(bookName: string, delay?: number, player?: EntityPlayer) -> boolean`
  - `Compat.EncodeJSON(tbl: table) -> string` and `Compat.DecodeJSON(str: string) -> table | nil` (uses REPENTOGON `json` when present, pure-Lua 5.3 JSON fallback otherwise).
- Produces (`scripts/core/registry.lua`):
  - `Registry.ResolveItemIds() -> void`
  - `Registry.GetAll() -> RelicDef[]` (34 entries, each with `{ index, key, nameEN, nameCN, subtitleEN, subtitleCN, isTainted, playerTypes, pools, costArchetype, phase, itemId }`)
  - `Registry.GetLogicalKey(playerType: number) -> string | nil`
  - `Registry.GetByKey(key: string) -> RelicDef | nil`
  - `Registry.GetByPlayer(player: EntityPlayer) -> RelicDef | nil`
  - `Registry.GetByItemId(itemId: number) -> RelicDef | nil`
  - `Registry.IsApexRelic(itemId: number) -> boolean`

- [ ] **Step 1: Write failing tests in `tests/test_compat_registry.lua`**

Test assertions:
- `Compat.GetProfile()` returns `"1.0.12e"` under `1.0.12e` mock and `"repentance_plus"` under `repentance_plus` mock; `Compat.IsRepentogonLoaded()` returns `false` when `REPENTOGON = nil`.
- `Compat.EncodeJSON` / `Compat.DecodeJSON` round-trip nested tables, booleans, numbers, arrays, and safely return `nil` on malformed JSON strings without raising errors.
- `Registry.ResolveItemIds()` populates 34 distinct positive `itemId`s matching `content/items.xml`; zero duplicate keys or duplicate item IDs.
- All 6 sub-form pairs collapse identically: `PLAYER_LAZARUS` == `PLAYER_LAZARUS2`, `PLAYER_JUDAS` == `PLAYER_BLACKJUDAS`, `PLAYER_THEFORGOTTEN` == `PLAYER_THESOUL`, `PLAYER_JACOB` == `PLAYER_ESAU`, `PLAYER_LAZARUS_B` == `PLAYER_LAZARUS2_B`, `PLAYER_THEFORGOTTEN_B` == `PLAYER_THESOUL_B`.
- Altar cost archetypes match Spec §4.4: `wealth` for `cain`, `keeper`, `t_keeper`; `fragile` for `lost`, `t_lost`; `standard` for the remaining 29.
- Exactly 6 entries have `phase = 1` (`isaac`, `magdalene`, `lost`, `t_isaac`, `t_cain`, `t_lost`).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_compat_registry.lua`
Expected: FAIL (`module 'scripts.core.compat' not found`).

- [ ] **Step 3: Implement `scripts/core/compat.lua` and `scripts/core/registry.lua`**

- Implement `compat.lua` with capability detection (`ModCallbacks.MC_TRY_ADD_TO_BAG_OF_CRAFTING ~= nil` distinguishes `repentance_plus` from `1.0.12e`), safe `ItemOverlay.Show` wrapper, and compact pure-Lua JSON fallback.
- Implement `registry.lua` encoding all 34 characters from Spec §5 with exact English/Chinese names, high-tier `ItemPoolType` lists, sub-form lookup table, and cost archetypes.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_compat_registry.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_compat_registry.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/core/compat.lua scripts/core/registry.lua tests/test_compat_registry.lua
git commit -m "feat(core): add REPENTOGON compat shim and 34-character relic registry"
```

---

### Task 3: Persistent Save State, Glowing Hourglass Rollback & R Key Lifecycle (`save_manager.lua`)

**Files:**
- Create: `scripts/core/save_manager.lua`
- Test: `tests/test_save_manager.lua`

**Interfaces:**
- Consumes: `Compat.EncodeJSON`, `Compat.DecodeJSON`, `Registry.GetLogicalKey`, `ModCallbacks.MC_POST_GAME_STARTED`, `MC_PRE_GAME_EXIT`, `MC_POST_NEW_ROOM`, `MC_POST_GLOWING_HOURGLASS_SAVE`, `MC_POST_GLOWING_HOURGLASS_LOAD`, `MC_USE_ITEM` (`COLLECTIBLE_R_KEY`).
- Produces (`scripts/core/save_manager.lua`):
  - `SaveManager.Init(mod) -> void`
  - `SaveManager.GetConfig() -> { pityAltarEnabled: boolean, spawnRatePreset: "low"|"standard"|"high", giantbookEnabled: boolean }`
  - `SaveManager.GetRunState() -> table`
  - `SaveManager.GetPlayerSlotKey(player: EntityPlayer) -> string` (uses twin-pair canonical key for Jacob & Esau so both brothers share one state slot; distinct per `ControllerIndex` / player seed for Local Co-op)
  - `SaveManager.GetPlayerState(player: EntityPlayer) -> { spawned: boolean, collected: boolean, relicData: table }`
  - `SaveManager.GetRelicData(player: EntityPlayer, relicKey: string) -> table`
  - `SaveManager.MarkRelicSpawned(slotKey: string) -> void` / `HasRelicSpawned(slotKey: string) -> boolean`
  - `SaveManager.MarkRelicCollected(slotKey: string) -> void` / `HasRelicCollected(slotKey: string) -> boolean`
  - `SaveManager.MarkAltarSpawned() -> void` / `HasAltarSpawned() -> boolean`
  - `SaveManager.Save() -> void`

- [ ] **Step 1: Write failing tests in `tests/test_save_manager.lua`**

Pin **Review Focus #3** + core lifecycle:
- Fresh run (`isContinued = false`) resets `runState` while preserving persistent `config` defaults (`pityAltarEnabled = true`, `spawnRatePreset = "standard"`, `giantbookEnabled = true`).
- Continue (`isContinued = true`) restores `spawned`, `collected`, `altarSpawned`, and nested `relicData` across simulated exit/reload.
- Corrupt/empty/truncated saved data string recovers gracefully to clean defaults without throwing.
- Glowing Hourglass save + room mutation (`MarkRelicSpawned`, `MarkAltarSpawned`) + `MC_POST_GLOWING_HOURGLASS_LOAD` rolls back `spawned` and `altarSpawned` to pre-room snapshot.
- `COLLECTIBLE_R_KEY` use: resets `spawned` and `altarSpawned` for uncollected players, while keeping `collected = true` and `spawned = true` for already-collected players.
- Jacob & Esau (`PLAYER_JACOB` + `PLAYER_ESAU`) resolve to the SAME `slotKey`; two separate Local Co-op Isaacs resolve to DISTINCT `slotKey`s.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_save_manager.lua`
Expected: FAIL (`module 'scripts.core.save_manager' not found`).

- [ ] **Step 3: Implement `scripts/core/save_manager.lua`**

Implement deep-copy snapshot stack for Glowing Hourglass (`MC_POST_GLOWING_HOURGLASS_SAVE` / `MC_POST_GLOWING_HOURGLASS_LOAD`), versioned JSON envelope (`{ schema = 1, config = ..., run = ... }`), safe `pcall` decode recovery, Jacob & Esau twin-pair slot unification, and R Key handler.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_save_manager.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_save_manager.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/core/save_manager.lua tests/test_save_manager.lua
git commit -m "feat(core): add persistent save manager with Glowing Hourglass rollback and R Key sync"
```

---

### Task 4: Zero-Pollution Pool Isolation, Real-Pedestal Ascension, Spindown Guard & Death Certificate (`pool_manager.lua`)

**Files:**
- Create: `scripts/core/pool_manager.lua`
- Test: `tests/test_pool_manager.lua`

**Interfaces:**
- Consumes: `Registry`, `SaveManager`, `Q5Vfx` (optional callback hook `onCollect` set during init to avoid circular require).
- Produces (`scripts/core/pool_manager.lua`):
  - `PoolManager.Init(mod, hooks?: { onRelicCollected?: fun(player, relicDef) }) -> void`
  - `PoolManager.GetPoolChance(poolType: number, preset: "low"|"standard"|"high") -> number` (Standard baseline: rare Secret/Planetarium/UltraSecret `0.08`, high Angel/Devil/Curse/Library `0.05`, frequent Treasure/Shop `0.03`; Low `0.5×`, High `1.75×`)
  - `PoolManager.TryAscendPickup(pickup: EntityPickup, poolType: number) -> boolean`
  - `PoolManager.SanitizeMorph(pickup: EntityPickup, targetSubType: number) -> number | nil`
  - `PoolManager.IsAllowedOwner(pickup: EntityPickup, player: EntityPlayer) -> boolean`
  - `PoolManager.TryInjectDeathCertificate() -> number` (returns count of pedestals spawned for eligible uncollected active players)

- [ ] **Step 1: Write failing tests in `tests/test_pool_manager.lua`**

Pin **Review Focus #1** + Spec §4.3 & §4.5:
- **Probe spam immunity:** Calling `MC_POST_GET_COLLECTIBLE` with `Decrease = false` (Bag of Crafting / probe) or during active Lemegeton/Metronome context or Glitched Crown rapid multi-draws does NOT consume `HasRelicSpawned(slotKey)`.
- **Real-pedestal ascension:** When a Treasure/Secret pedestal actually lands for Isaac (not yet spawned/collected, RNG under threshold, Normal/Hard mode), `TryAscendPickup` morphs the pedestal to `Genesis Die`, tags its owner slot key, and marks `spawned = true`. Does NOT fire in Greed/Greedier mode.
- **Zero-pollution & Spindown Dice guard:** `SanitizeMorph` intercepts any attempt to morph/Spindown a pickup into one of the other 33 characters' relic IDs and redirects it away (step past all 34 relic IDs to next non-relic ID).
- **Chaos compatibility:** Chaos drawing from Isaac's designated Secret/Treasure pool can ascend to `Genesis Die`, never to any other character's 33 relics.
- **Local Co-op ownership lock:** P2 Magdalene colliding with P1 Isaac's `Genesis Die` pedestal returns `false` on `MC_PRE_PICKUP_COLLISION` (cannot steal); P1 Isaac collects it normally and triggers `onRelicCollected`.
- **Dual-form completion:** Jacob collecting `Twinbound Knot` marks the shared Jacob & Esau slot collected; Tainted Lazarus A-side collecting `Hourglass of Duality` automatically mirrors the quest item onto B-side and blocks Flip from spawning a second ghost pedestal on a Q5 relic pedestal.
- **Death Certificate injection:** Entering Death Certificate dimension spawns `Genesis Die` for uncollected Isaac (and nothing for other 33 characters).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_pool_manager.lua`
Expected: FAIL (`module 'scripts.core.pool_manager' not found`).

- [ ] **Step 3: Implement `scripts/core/pool_manager.lua`**

Implement pool-context tracking (`MC_POST_GET_COLLECTIBLE` caches last `Decrease == true` poolType per seed without consuming run flags; actual ascension runs on `MC_POST_PICKUP_INIT` for `PICKUP_COLLECTIBLE` pedestals), `MC_PRE_PICKUP_MORPH` Spindown/other-33 guard, `MC_PRE_PICKUP_COLLISION` owner lock, `MC_POST_ADD_COLLECTIBLE` collection + T. Lazarus B-side mirror, Flip guard, and Death Certificate room hook.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_pool_manager.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_pool_manager.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/core/pool_manager.lua tests/test_pool_manager.lua
git commit -m "feat(core): add zero-pollution pool manager, Spindown guard, Co-op lock, and Death Certificate injection"
```

---

### Task 5: Mom's Apex Pity Altar (`altar_manager.lua`)

**Files:**
- Create: `scripts/core/altar_manager.lua`
- Test: `tests/test_altar_manager.lua`

**Interfaces:**
- Consumes: `Registry`, `SaveManager`, `PoolManager.IsAllowedOwner`, `Q5Vfx` (optional callback hook).
- Produces (`scripts/core/altar_manager.lua`):
  - `AltarManager.Init(mod, hooks?: { onRelicCollected?: fun(player, relicDef) }) -> void`
  - `AltarManager.IsMomBossRoom() -> boolean` (checks Depths II / Necropolis II / Dank Depths II / Mausoleum II boss room in Normal/Hard mode; `false` in Greed/Greedier)
  - `AltarManager.EvaluateCost(player: EntityPlayer, relicDef: RelicDef) -> CostPlan` where `CostPlan = { kind: "passive"|"heart"|"coins"|"coins_and_passive"|"coins_all"|"free", coins?: number, hearts?: number, passiveCandidates?: number[], displayTextEN: string, displayTextCN: string }`
  - `AltarManager.FindSafeAltarPosition(room: Room, existingPositions: Vector[]) -> Vector`
  - `AltarManager.TrySpawnMomAltars() -> number`
  - `AltarManager.TryPurchaseAltar(pickup: EntityPickup, player: EntityPlayer) -> boolean`

- [ ] **Step 1: Write failing tests in `tests/test_altar_manager.lua`**

Pin **Review Focus #2** + Spec §4.4:
- **Standard archetype:** ≥2 eligible non-quest/non-Apex passives → `kind = "passive"`, removes 1 random eligible passive (never removes quest items or Polaroid/Negative/Apex Relics); <2 passives with 3 hearts → `kind = "heart"`, deducts 1 full heart (2 half-hearts); <2 passives with **only 1/2 heart** → non-lethal (keeps at least 1 half-heart, never kills player!).
- **Wealth archetype (Cain / Keeper / T. Keeper):** ≥30 coins → `kind = "coins"` (-30 coins); 12 coins + ≥2 passives → `kind = "coins_and_passive"` (clears 12 coins + removes 1 passive); **0 coins + <2 passives** → `kind = "coins_all"` (grants relic cleanly without soft-locking or killing).
- **Fragile archetype (The Lost / T. Lost):** ≥2 passives → `kind = "passive"`; **<2 passives** → `kind = "free"` (zero HP cost, trial reward).
- **Spawn guards:** Spawns once on Mom room clear if uncollected and `pityAltarEnabled == true`; skipped when already collected, when `pityAltarEnabled == false`, when `HasAltarSpawned() == true`, or in Greed/Greedier mode.
- **Safe placement:** Never overlaps Polaroid/Negative spawn spots, trapdoor center, or Boss Rush wall.
- **Jacob & Esau:** Spawns exactly **1 shared altar** for the twin pair; whoever touches it pays and unlocks for both.
- **Local Co-op lock:** P2 Magdalene touching P1 Isaac's Mom Altar returns `false` and pays nothing; P1 Isaac touches it and succeeds.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_altar_manager.lua`
Expected: FAIL (`module 'scripts.core.altar_manager' not found`).

- [ ] **Step 3: Implement `scripts/core/altar_manager.lua`**

Implement Mom kill detection (`MC_PRE_SPAWN_CLEAN_AWARD`), safe grid search avoiding room center/pedestals/trapdoors/doors, exact 3-archetype `EvaluateCost` & `TryPurchaseAltar` (non-lethal heart clamping, quest/mod passive filter), custom price label rendering under altar pedestals, and `MC_PRE_PICKUP_COLLISION` payment transaction.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_altar_manager.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_altar_manager.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/core/altar_manager.lua tests/test_altar_manager.lua
git commit -m "feat(core): add Mom Apex Pity Altar with non-lethal tiered costs and Co-op locks"
```

---

### Task 6: Pixel Art / ANM2 / SFX Asset Pipeline + Q5 VFX, EID & MCM (`q5_vfx.lua`, `eid_integration.lua`, `mcm_config.lua`)

**Files:**
- Create: `tools/generate_assets.py`
- Create (generated): `resources/gfx/items/collectibles/collectibles_apex_*.png` (34× 32×32 PNGs), `resources/gfx/effects/apex_q5_aura.{png,anm2}`, `resources/gfx/effects/apex_altar_base.{png,anm2}`, `resources/gfx/ui/apex_q5_badge.{png,anm2}`, `resources/gfx/ui/giantbook/apex_awaken.{png,anm2}`, `resources/sfx/apex_awaken.wav`, `resources/sfx/apex_altar_pay.wav`
- Create: `scripts/core/q5_vfx.lua`, `scripts/core/eid_integration.lua`, `scripts/core/mcm_config.lua`
- Test: `tests/test_vfx_eid_mcm.lua`

**Interfaces:**
- Consumes: `Compat`, `Registry`, `SaveManager`, `AltarManager.EvaluateCost`, optional global `EID`, optional global `ModConfigMenu`.
- Produces (`scripts/core/q5_vfx.lua`): `Q5Vfx.Init(mod) -> void`, `Q5Vfx.TriggerAwakening(player: EntityPlayer, relicDef: RelicDef) -> void`
- Produces (`scripts/core/eid_integration.lua`): `EIDIntegration.Init(mod) -> void`, `EIDIntegration.GetAltarCostLine(costPlan: CostPlan, lang: string) -> string`
- Produces (`scripts/core/mcm_config.lua`): `MCMConfig.Init(mod) -> void`

- [ ] **Step 1: Write failing tests in `tests/test_vfx_eid_mcm.lua`**

Test assertions:
- `Q5Vfx.TriggerAwakening` calls `Compat.ShowGiantbook("ApexRelicAwaken")` and plays awakening SFX when `giantbookEnabled == true`, skips Giantbook when `giantbookEnabled == false`.
- `EIDIntegration.Init` registers custom icon `ApexQ5` (`16×16`) and registers BOTH `"en_us"` and `"zh_cn"` descriptions for all 34 relic IDs when `EID` global exists; safely no-ops when `EID == nil`.
- `EIDIntegration.GetAltarCostLine` outputs clear Chinese and English cost descriptions for all 6 `CostPlan.kind` variants (`passive`, `heart`, `coins`, `coins_and_passive`, `coins_all`, `free`).
- `MCMConfig.Init` registers all 3 settings (Pity Altar toggle, Spawn Rate preset `low`/`standard`/`high`, Giantbook toggle) synced directly with `SaveManager.GetConfig()`, and safely no-ops when `ModConfigMenu == nil`.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_vfx_eid_mcm.lua`
Expected: FAIL (`module 'scripts.core.q5_vfx' not found`).

- [ ] **Step 3: Implement `tools/generate_assets.py` and generate all PNG/ANM2/WAV assets**

- Use Python 3.13 + Pillow to render crisp, legible **32×32 pixel-art icons** with unified gold-violet Q5 highlight language for all 34 items (bespoke recognizable silhouettes for Phase 1's 6 icons: glowing 20-sided/6-sided Genesis Die, overflowing Crimson Chalice, spectral Lantern of the Beyond, glowing Echoing Chest, Philosopher's Crucible, shattered Holy Card halo; distinct character-themed emblems for the remaining 28 so zero textures are missing).
- Generate `apex_q5_aura.png` + `.anm2`, `apex_altar_base.png` + `.anm2`, `apex_q5_badge.png` (16×16 `[Q5]`) + `.anm2`, `apex_awaken.png` + `.anm2`, and crisp synthesized WAV chimes (`wave` stdlib) for `apex_awaken.wav` & `apex_altar_pay.wav`.

- [ ] **Step 4: Implement `scripts/core/q5_vfx.lua`, `scripts/core/eid_integration.lua`, and `scripts/core/mcm_config.lua`**

- `q5_vfx.lua`: Renders rotating gold-violet dual halo + rising particles behind Q5 pedestals (`MC_POST_PICKUP_RENDER`), triggers Giantbook + SFX + streak text banner on first pickup.
- `eid_integration.lua`: Registers `{{ApexQ5}}` badge + full CN & EN descriptions for all 34 relics + EID modifier appending dynamic Apex Altar cost text on altar pedestals.
- `mcm_config.lua`: Registers category `"Apex Relics"` with the 3 persistent toggles/presets writing through `SaveManager.Save()`.

- [ ] **Step 5: Generate assets, validate every asset/XML, and run Lua tests**

Run:
```powershell
py -3 tools/generate_assets.py; py -3 tools/validate_mod.py; node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_vfx_eid_mcm.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_vfx_eid_mcm.lua
```
Expected: All assets generated, `validate_mod.py` exits `0` with zero missing PNG/ANM2/WAV references and valid 32×32/16×16 dimensions, and Lua tests PASS on both profiles.

- [ ] **Step 6: Commit**

```powershell
git add tools/generate_assets.py resources/ scripts/core/q5_vfx.lua scripts/core/eid_integration.lua scripts/core/mcm_config.lua tests/test_vfx_eid_mcm.lua
git commit -m "feat(core): add Q5 VFX, Giantbook awakening, EID CN/EN, MCM config, and pixel asset pipeline"
```

---

### Task 7: Mod Entrypoint & Dynamic Module Bootstrap (`main.lua`)

**Files:**
- Create: `main.lua`
- Test: `tests/test_main_bootstrap.lua`

**Interfaces:**
- Consumes: All `scripts/core/*` modules + registered character modules exporting `{ Key: string, Init: fun(mod, ctx) }`.
- Produces (`main.lua`): Global `ApexRelics` namespace (`ApexRelics.Mod`, `ApexRelics.Version`, `ApexRelics.Ctx`, `ApexRelics.RegisterRelicModule(modDef)`).

- [ ] **Step 1: Write failing tests in `tests/test_main_bootstrap.lua`**

Test assertions:
- When `REPENTOGON == nil`, loading `main.lua` does NOT throw errors, registers a render warning callback (`MC_POST_RENDER`) displaying install instructions for REPENTOGON (`1.0.12e` / Repentance+), and skips core game callbacks.
- When `REPENTOGON == true`, loading `main.lua` initializes `Registry.ResolveItemIds()`, `SaveManager`, `Q5Vfx`, `PoolManager`, `AltarManager`, `EIDIntegration`, `MCMConfig`, and loads all registered Phase 1 item modules cleanly under both `1.0.12e` and `repentance_plus`.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_main_bootstrap.lua`
Expected: FAIL (`main.lua` not found).

- [ ] **Step 3: Implement `main.lua`**

Implement clean REPENTOGON guard, ordered core initialization wiring `onRelicCollected -> Q5Vfx.TriggerAwakening`, safe `pcall(require, ...)` loading of `scripts/items/` modules (so Phase 2/3 modules plug in with one line each).

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_main_bootstrap.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_main_bootstrap.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add main.lua tests/test_main_bootstrap.lua
git commit -m "feat(core): add main.lua entrypoint with REPENTOGON guard and module bootstrap"
```

---

### Task 8: Phase 1 Relic #1 — 表以撒《创世之骰 / Genesis Die》(`scripts/items/normal/01_isaac.lua`)

**Files:**
- Create: `scripts/items/normal/01_isaac.lua`
- Modify: `main.lua` (register `01_isaac`)
- Test: `tests/test_01_isaac.lua`

**Interfaces:**
- Consumes: `ctx = { Compat, Registry, SaveManager, Q5Vfx }`
- Produces: `{ Key = "isaac", Init = function(mod, ctx) ... end, _Internal = { ApplyRerollImprint, GetPedestalQualityFloor } }`

- [ ] **Step 1: Write failing tests in `tests/test_01_isaac.lua`**

Pin **Review Focus #4 (Isaac part)** + Spec §5.1 #1:
- Active pedestal reroll (D6 / Eternal D6 / Perthro / Dice Shard / Reroll Machine) on a Q2 pedestal imprints permanent stat growth (`damage`, `firedelay`, `luck`, or `speed`; Q3–Q4 doubles gain) and raises that pedestal's next minimum quality floor (`floor = min(4, rerollCount)`).
- Passive pedestal cycling (Birthright 2-choice toggle, Glitched Crown 5-cycle, Tainted Isaac alternation) and full-inventory rerolls (D4/D100) do **NOT** trigger imprints or quality floor increases.
- **Anti-battery-farm cap:** Rerolling the same pedestal 6 times caps stat imprints at **4** for that pedestal (`imprintCount == 4`).
- **Pool exhaustion fallback:** When a pedestal in Boss Pool (max item quality Q3, zero Q4 items) reaches floor 4, replacement safely selects the highest available quality in that pool instead of looping infinitely or spawning Breakfast.
- Clearing a Boss room without taking damage refunds `+3` active charges to Isaac's primary active item; taking damage in the Boss room grants `0` bonus charges.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_01_isaac.lua`
Expected: FAIL (`module 'scripts.items.normal.01_isaac' not found`).

- [ ] **Step 3: Implement `scripts/items/normal/01_isaac.lua` and register in `main.lua`**

Track active reroll window (set during `MC_PRE_USE_ITEM` for D6/Eternal D6/Spindown-excluded reroll actives, `MC_USE_CARD` for Perthro/Dice Shard, and Reroll Machine/Dice Room triggers), intercept `MC_PRE_PICKUP_MORPH` for collectible pedestals during that window, record per-pedestal `InitSeed` reroll count (cap 4 imprints), enforce quality floor with safe pool-max fallback, apply cached stat bonuses on `MC_EVALUATE_CACHE`, and grant +3 charges on no-hit Boss room clear (`MC_PRE_SPAWN_CLEAN_AWARD`).

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_01_isaac.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_01_isaac.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/items/normal/01_isaac.lua main.lua tests/test_01_isaac.lua
git commit -m "feat(items): implement #1 Isaac Q5 relic Genesis Die"
```

---

### Task 9: Phase 1 Relic #2 — 表抹大拉《圣血溢杯 / Chalice of Overflow》(`scripts/items/normal/02_magdalene.lua`)

**Files:**
- Create: `scripts/items/normal/02_magdalene.lua`
- Modify: `main.lua` (register `02_magdalene`)
- Test: `tests/test_02_magdalene.lua`

**Interfaces:**
- Consumes: `ctx = { Compat, Registry, SaveManager, Q5Vfx }`
- Produces: `{ Key = "magdalene", Init = function(mod, ctx) ... end, _Internal = { AddOverflowHalfHearts, TriggerCrimsonRing } }`

- [ ] **Step 1: Write failing tests in `tests/test_02_magdalene.lua`**

Test assertions (Spec §5.1 #2):
- **Full-HP ground heart pickup:** At full red hearts (`6/6` half-hearts), colliding with a Full Red Heart (`HEART_FULL`) consumes the pickup and converts `+2` half-hearts into `+1` permanent `overflowStacks`; colliding with a priced Shop Red Heart at full HP succeeds only when affordable and deducts its coin price.
- **Active/passive overheal conversion:** Using `Yum Heart` at `5/6` half-hearts heals `1` half-heart and routes the remaining overflow (`+1` half-heart; accumulates fractional half-hearts across heals so 2 half-hearts = `+1` stack) into `overflowStacks`, AND triggers a full-room Crimson Burst damaging all enemies scaling with `overflowStacks`.
- **Stat scaling:** `MC_EVALUATE_CACHE` increases damage and tear scale proportionally to `overflowStacks` (uncapped, with diminishing soft-curve so it stays exhilarating without NaN/overflow).
- **Periodic Crimson Ring:** In uncleared combat rooms with `overflowStacks >= 1`, periodic update pulse damages nearby enemies within scaling radius and deletes enemy projectiles (`ENTITY_PROJECTILE`) inside that radius.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_02_magdalene.lua`
Expected: FAIL (`module 'scripts.items.normal.02_magdalene' not found`).

- [ ] **Step 3: Implement `scripts/items/normal/02_magdalene.lua` and register in `main.lua`**

Intercept `MC_PRE_PICKUP_COLLISION` for red heart pickups when `player:GetHearts() >= player:GetMaxHearts()` (handling shop prices safely), hook healing actives (`Yum Heart`, `Charm of the Vampire`, `The Sun`, `Prayer Card`, `Queen of Hearts`, `Alabaster/Book of Rev` red-heal delta) via pre/post HP tracking, persist `overflowHalfHearts` & `overflowStacks` in `SaveManager.GetRelicData`, evaluate cache buffs, and run combat-room crimson ring ticks.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_02_magdalene.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_02_magdalene.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/items/normal/02_magdalene.lua main.lua tests/test_02_magdalene.lua
git commit -m "feat(items): implement #2 Magdalene Q5 relic Chalice of Overflow"
```

---

### Task 10: Phase 1 Relic #11 — 表游魂《往生灯笼 / Lantern of the Beyond》(`scripts/items/normal/11_lost.lua`)

**Files:**
- Create: `scripts/items/normal/11_lost.lua`
- Modify: `main.lua` (register `11_lost`)
- Test: `tests/test_11_lost.lua`

**Interfaces:**
- Consumes: `ctx = { Compat, Registry, SaveManager, Q5Vfx }`
- Produces: `{ Key = "lost", Init = function(mod, ctx) ... end, _Internal = { OnTearPassThrough, OnMantleBreak } }`

- [ ] **Step 1: Write failing tests in `tests/test_11_lost.lua`**

Test assertions (Spec §5.1 #11):
- **Pass-through escalation:** Spectral tear passing over a solid grid obstacle (rock/pit) or piercing an enemy escalates `CollisionDamage`, `Scale`, grants `TEAR_HOMING`, and spawns spectral shard sub-tears (capped cleanly per tear so one tear doesn't spawn infinite shards).
- **Intact Mantle opening wave:** Entering an uncleared room with Holy Mantle intact arms an opening burst; the first fired tear releases a spectral shockwave damaging enemies ahead and disarms until next room.
- **Mantle break Nether Fury + 3-kill reforge:** Breaking Holy Mantle enters 4-second (`120` frames) Nether Fury (`2×` damage, `2×` fire rate, boosted speed); killing 3 enemies during the fury window immediately restores 1 Holy Mantle shield (`AddHolyMantleEffect` / `SetMinDamageCooldown`) — capped at **1 reforge per room** (a second break in the same room does not reforge again even after 3 more kills).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_11_lost.lua`
Expected: FAIL (`module 'scripts.items.normal.11_lost' not found`).

- [ ] **Step 3: Implement `scripts/items/normal/11_lost.lua` and register in `main.lua`**

Track per-tear grid index & enemy hit set to detect obstacle/enemy pass-through cleanly, fire opening room-entry spectral wave while Mantle > 0, detect Mantle transition from `>0` to `0` to start the 120-frame Nether Fury timer (`MC_EVALUATE_CACHE` multiplier), count enemy deaths (`MC_POST_ENTITY_KILL`) during fury to trigger single-per-room Mantle reforge, and reset room flags on `MC_POST_NEW_ROOM`.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_11_lost.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_11_lost.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/items/normal/11_lost.lua main.lua tests/test_11_lost.lua
git commit -m "feat(items): implement #11 The Lost Q5 relic Lantern of the Beyond"
```

---

### Task 11: Phase 1 Relic #18 — 里以撒《回响之匣 / Echoing Chest》(`scripts/items/tainted/18_t_isaac.lua`)

**Files:**
- Create: `scripts/items/tainted/18_t_isaac.lua`
- Modify: `main.lua` (register `18_t_isaac`)
- Test: `tests/test_18_t_isaac.lua`

**Interfaces:**
- Consumes: `ctx = { Compat, Registry, SaveManager, Q5Vfx }`
- Produces: `{ Key = "t_isaac", Init = function(mod, ctx) ... end, _Internal = { ProcessEvictedItem } }`

- [ ] **Step 1: Write failing tests in `tests/test_18_t_isaac.lua`**

Pin **Review Focus #4 (T. Isaac part)** + Spec §5.2 #18:
- Because `Echoing Chest` has `tags="quest"`, holding it does not consume T. Isaac's 8 (or 12 with Birthright) passive slots.
- When a passive item is evicted/removed from T. Isaac's inventory (`MC_POST_TRIGGER_COLLECTIBLE_REMOVED` or inventory-diff fallback), `ProcessEvictedItem` permanently records quality-scaled bonuses (`damage`, `firedelay`, `luck`) in `SaveManager.GetRelicData`.
- Evicting a **Q3 or Q4** item additionally grants `+1` permanent **Echo Core** orbital (auto-fires tracking tears at nearby enemies in combat rooms).
- **Anti-swap-exploit deduplication:** Swapping Item A ↔ Item B back and forth on the same pedestal 5 times imprints Item A **exactly once** and Item B **exactly once** for the entire run (`imprintedIds[id] == true`).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_18_t_isaac.lua`
Expected: FAIL (`module 'scripts.items.tainted.18_t_isaac' not found`).

- [ ] **Step 3: Implement `scripts/items/tainted/18_t_isaac.lua` and register in `main.lua`**

Hook `MC_POST_TRIGGER_COLLECTIBLE_REMOVED` (present in `1.0.12e` and `Rep+`) ignoring quest/active/Apex items, deduplicate via persistent `imprintedIds` map in `SaveManager.GetRelicData`, apply cumulative stat gains via `MC_EVALUATE_CACHE`, and drive Echo Core orbital firing on `MC_POST_PEFFECT_UPDATE` (rendering orbiting star-cores cleanly around T. Isaac).

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_18_t_isaac.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_18_t_isaac.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/items/tainted/18_t_isaac.lua main.lua tests/test_18_t_isaac.lua
git commit -m "feat(items): implement #18 Tainted Isaac Q5 relic Echoing Chest"
```

---

### Task 12: Phase 1 Relic #20 — 里该隐《贤者炼金炉 / Philosopher's Crucible》(`scripts/items/tainted/20_t_cain.lua`)

**Files:**
- Create: `scripts/items/tainted/20_t_cain.lua`
- Modify: `main.lua` (register `20_t_cain`)
- Test: `tests/test_20_t_cain.lua`

**Interfaces:**
- Consumes: `ctx = { Compat, Registry, SaveManager, Q5Vfx }`
- Produces: `{ Key = "t_cain", Init = function(mod, ctx) ... end, _Internal = { TryTransmuteGroundPickup, EvaluateOverclockCraft } }`

- [ ] **Step 1: Write failing tests in `tests/test_20_t_cain.lua`**

Pin **Review Focus #5 (T. Cain part)** + dual-profile `1.0.12e` vs `repentance_plus` (Spec §4.2 & §5.2 #20):
- **Ground sweep transmutation:** Sweeping Bag of Crafting across low-tier ground pickups (`HEART_FULL`, `COIN_PENNY`, `KEY_NORMAL`, `BOMB_NORMAL`) has configured probability to transmute them **directly on the floor** into higher-rarity variants (`HEART_SOUL`, `COIN_NICKEL`/`COIN_LUCKYPENNY`, `KEY_GOLDEN`, `BOMB_GOLDEN`), and marks each pickup so a single pickup cannot be re-rolled endlessly.
- **Lossless Overclock Alchemy (BOTH profiles):** Crafting a target item (e.g., `Sacred Heart` or `Polyphemus`) when rare pickups were in the craft recipe **preserves the exact crafted `CollectibleType`** (NEVER randomly replaces or corrupts the crafted item!), adds permanent refinement stats (`damage`/`firedelay`/`luck` scaled by rare weight), and at high weight spawns bonus high-tier pickups / extra reward.
- **Dual-profile execution:** Verified explicitly under BOTH `--profile 1.0.12e` (using bag-swing proximity scan + craft-completion collectible-add detection) AND `--profile repentance_plus` (using `MC_POST_ADD_TO_BAG_OF_CRAFTING` rare-weight tracking + craft completion).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_20_t_cain.lua`
Expected: FAIL (`module 'scripts.items.tainted.20_t_cain' not found`).

- [ ] **Step 3: Implement `scripts/items/tainted/20_t_cain.lua` and register in `main.lua`**

Implement shared floor-transmutation table + one-shot pickup guard (`GetData().ApexTransmuted`), `Compat.HasCallback("MC_POST_ADD_TO_BAG_OF_CRAFTING")` branch for exact rare-material counting on `Rep+` alongside clean `1.0.12e` bag-content/pickup-absorption fallback, and lossless `EvaluateOverclockCraft` triggered when Bag of Crafting produces a collectible.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_20_t_cain.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_20_t_cain.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/items/tainted/20_t_cain.lua main.lua tests/test_20_t_cain.lua
git commit -m "feat(items): implement #20 Tainted Cain Q5 relic Philosopher's Crucible with dual-profile support"
```

---

### Task 13: Phase 1 Relic #28 — 里游魂《破碎圣光 / Shattered Sanctity》(`scripts/items/tainted/28_t_lost.lua`)

**Files:**
- Create: `scripts/items/tainted/28_t_lost.lua`
- Modify: `main.lua` (register `28_t_lost`)
- Test: `tests/test_28_t_lost.lua`

**Interfaces:**
- Consumes: `ctx = { Compat, Registry, SaveManager, Q5Vfx }`
- Produces: `{ Key = "t_lost", Init = function(mod, ctx) ... end, _Internal = { OnRoomClear, OnHolyShieldShatter } }`

- [ ] **Step 1: Write failing tests in `tests/test_28_t_lost.lua`**

Pin **Review Focus #5 (T. Lost part)** + Spec §5.2 #28:
- **No-hit stacking:** Clearing a normal combat room without breaking shield adds `+1` `sanctityStacks` and `+1` `noHitStreak`; clearing a Boss room adds `+3` `sanctityStacks` and `+1` `noHitStreak`; `MC_EVALUATE_CACHE` applies damage multiplier and subtle fire-rate increase scaled by `sanctityStacks`.
- **5-room floor Holy Card drop:** Reaching `noHitStreak == 5` resets streak to `0` and spawns `Card.CARD_HOLY` (`PICKUP_TAROTCARD`) **on the floor at the player's position** — leaving any held card (e.g., `The Fool` / `The Stars`) completely untouched!
- **Shield shatter judgment nova & streak reset:** Breaking Holy Card shield sets `noHitStreak = 0`, halves `sanctityStacks` (`math.floor(stacks / 2)`), deletes all enemy projectiles in the room, deals massive scaling true damage (`base + consumedStacks * scale`) to all active enemies, grants `90` frames (3 seconds) invincibility, and sets a re-entrancy guard preventing recursive `MC_ENTITY_TAKE_DMG` triggers.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js tests/test_28_t_lost.lua`
Expected: FAIL (`module 'scripts.items.tainted.28_t_lost' not found`).

- [ ] **Step 3: Implement `scripts/items/tainted/28_t_lost.lua` and register in `main.lua`**

Track per-room `tookHitOrShatter` flag, detect Holy Card mantle shatter (`GetEffects():GetCollectibleEffectNum(COLLECTIBLE_HOLY_MANTLE)` drop or `MC_PRE_PLAYER_TAKE_DMG` mantle-consume detection), execute recursion-guarded Shatter Judgment nova, persist `sanctityStacks` and `noHitStreak` in `SaveManager.GetRelicData`, spawn floor `CARD_HOLY` every 5 consecutive no-hit rooms, and evaluate cache buffs.

- [ ] **Step 4: Run tests under both profiles**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_28_t_lost.lua; node tools/test-runner/run_tests.js --profile repentance_plus tests/test_28_t_lost.lua
```
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```powershell
git add scripts/items/tainted/28_t_lost.lua main.lua tests/test_28_t_lost.lua
git commit -m "feat(items): implement #28 Tainted Lost Q5 relic Shattered Sanctity"
```

---

### Task 14: Full Regression Verification, Build/Package Script (`build.ps1`) & Project `DEVLOG.md`

**Files:**
- Create: `build.ps1`
- Create: `DEVLOG.md` (strictly following workspace 2-section format, excluded from release `.zip`)
- Create: `tests/test_e2e_vertical_slice.lua`

**Interfaces:**
- Produces (`build.ps1`): Stages runtime mod files into `dist/ApexRelics/` and creates `..\archives\ApexRelics-v0.1.0-vertical-slice.zip`, strictly excluding `DEVLOG.md`, `docs/`, `tests/`, `tools/`, `.git/`, `.gitignore`, `build.ps1`.

- [ ] **Step 1: Write failing end-to-end integration test (`tests/test_e2e_vertical_slice.lua`)**

Test full vertical slice lifecycle end-to-end:
- Boot `main.lua`, start run as each of the 6 Phase 1 characters (`isaac`, `magdalene`, `lost`, `t_isaac`, `t_cain`, `t_lost`).
- Verify natural rare-pool ascend → Q5 Giantbook trigger → core relic effect fires → exit & continue save restoration → Mom Pity Altar skipped when already collected (and triggered cleanly when uncollected) → zero leakage of other 33 relics across 200 simulated pool draws & Spindown steps.

- [ ] **Step 2: Run E2E test to verify it passes (or exposes integration gaps to fix)**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e --all; node tools/test-runner/run_tests.js --profile repentance_plus --all
```
Expected: ALL test suites PASS under BOTH `1.0.12e` and `repentance_plus` profiles.

- [ ] **Step 3: Implement `build.ps1` and write concise initial `DEVLOG.md`**

- `build.ps1`: Uses `$PSScriptRoot`, cleans `dist/`, copies ONLY `metadata.xml`, `main.lua`, `content/`, `resources/`, `scripts/`, compresses to `..\archives\ApexRelics-v0.1.0-vertical-slice.zip`, and verifies the resulting archive contains ZERO excluded files (`DEVLOG.md`, `tests/`, `tools/`, `docs/`, `.git/`).
- `DEVLOG.md`: Concise two-section log documenting verified REPENTOGON `1.0.12e` vs `Rep+` constraints (`items.xml` inline `quality`/`tags`, no `items_metadata.xml`, `tags="quest"` Death Certificate injection) and Phase 0+1 vertical slice completion.

- [ ] **Step 4: Run full verification pipeline**

Run:
```powershell
node tools/test-runner/run_tests.js --profile 1.0.12e --all; node tools/test-runner/run_tests.js --profile repentance_plus --all; py -3 tools/validate_mod.py; powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
```
Expected: All Lua tests PASS in both profiles, `validate_mod.py` exits `0`, and `d:\gemini\mods\binding-of-isaac\archives\ApexRelics-v0.1.0-vertical-slice.zip` is created and passes archive contents check.

- [ ] **Step 5: Commit**

```powershell
git add build.ps1 DEVLOG.md tests/test_e2e_vertical_slice.lua
git commit -m "chore: add E2E vertical-slice test, release build script, and DEVLOG"
```
