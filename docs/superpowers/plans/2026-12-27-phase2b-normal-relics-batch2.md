# Apex Relics Phase 2B (Normal Characters #10, #12–#17) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (recommended for quota efficiency — implement tasks in-session, then run one fresh whole-branch reviewer) OR superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add unified per-character base stats (`scripts/core/base_stats.lua`, `registry.lua` `baseStats` for all 34 relics, and EID stat-header integration per Spec §4.7), extend shared helpers (`scripts/core/utils.lua`) and dual-profile mocks (`1.0.12e` & `repentance_plus`), implement the final 7 Normal-character Quality 5 relics (**#10 Eden, #12 Lilith, #13 Keeper, #14 Apollyon, #15 The Forgotten, #16 Bethany, #17 Jacob & Esau**), complete all 17 Normal characters (`20/34` total), and ship verified `v0.3.0` release packaging.

**Architecture:** Add two reusable helpers (`Utils.ResolveOwnerPlayer`, `Utils.AddTearFlag`) to `scripts/core/utils.lua` and verified `1.0.12e` REPENTOGON callbacks (`MC_EVALUATE_FAMILIAR_MULTIPLIER`, `MC_POST_FAMILIAR_FIRE_PROJECTILE`, `MC_POST_FIRE_BONE_CLUB`, `MC_PRE_PICKUP_VOIDED`, `MC_PICKUP_GET_COIN_VALUE`, `AddInnateCollectible`, twin/sub-player/wisp APIs) to `tests/mock_isaac.lua`. Implement each remaining Normal character as a self-contained module (`scripts/items/normal/10_eden.lua`, `12_lilith.lua`..`17_jacob_esau.lua`) honoring the `{ Key, Init(mod, ctx) }` contract, JSON-only `SaveManager` persistence, and dual-version `1.0.12e` / `Rep+` parity.

**Tech Stack:** Lua 5.3, REPENTOGON (`1.0.12e` & Repentance+ dual-compatible API), XML (`metadata.xml`, `content/items.xml`, `content/itempools.xml`), Node.js + `fengari` (`tools/test-runner/run_tests.js`), Python 3 (`tools/validate_mod.py`), PowerShell (`build.ps1`).

**Spec:** `docs/superpowers/specs/2026-12-27-apex-relics-design.md`

## Global Constraints

- Dual-version compatibility: Every task MUST pass under BOTH `node tools/test-runner/run_tests.js --profile 1.0.12e --all` AND `node tools/test-runner/run_tests.js --profile repentance_plus --all`. Never require `v1.1.0+` callbacks without `Compat.HasCallback(...)` fallback.
- Engine & fengari safety: Avoid bitwise shifts `>= 31` in Lua literals; key JSON-persisted maps with `tostring(id)` or `tostring(InitSeed)`; never persist userdata/Entity references in `SaveManager`; track live entities with `Utils.GetEntityKey(entity)` (`ptrHash:InitSeed`) + `Exists()`.
- Verified real-engine invariants (`v1.7.9b.J835` + REPENTOGON `1.0.12e`):
  - `content/itempools.xml` stays `<ItemPools></ItemPools>` (PascalCase); projectile deletion MUST call `proj:Remove()`; spawned airborne tears MUST set `Height = -23.75` and `FallingSpeed = 0`; custom screen overlays MUST use `Utils.GetScreenRenderPos(room, pos, renderOffset)` and skip `Utils.IsWaterReflectPass(room)`; flat tears MUST use `Utils.AddFlatTears` (`-0.75` floor).
  - Exact enum values: `FamiliarVariant.INCUBUS = 80`, `FamiliarVariant.WISP = 206` (NOT `EffectVariant.WISP = 65`), `FamiliarVariant.TWISTED_BABY = 235` (NOT `TWISTED_PAIR`), `FamiliarVariant.ITEM_WISP = 237`, `CollectibleType.COLLECTIBLE_DEEP_POCKETS = 416`, `EffectVariant.BLACK_HOLE = 107`, `EffectVariant.CRACK_THE_SKY = 19`, `LaserVariant.LIGHT_BEAM = 5`.
  - `player:AddInnateCollectible(id, count)` does NOT persist across Save & Continue (`rgon_changelog.txt`): every innate grant MUST be persisted in `SaveManager` and cleanly re-applied on `MC_POST_GAME_STARTED(isContinued == true)`.
  - Startup/Continue callback order is `MC_POST_NEW_ROOM -> MC_POST_NEW_LEVEL -> MC_POST_GAME_STARTED`: never wipe room state blindly in `MC_POST_GAME_STARTED`, and reconcile persisted deltas in `MC_POST_PEFFECT_UPDATE` after Save/Continue or Glowing Hourglass rollback.
- Cross-character isolation & dual-form sharing: Each relic activates strictly for holders of its `relicDef.itemId`; dual-entity pairs (`PLAYER_THEFORGOTTEN`/`PLAYER_THESOUL`, `PLAYER_JACOB`/`PLAYER_ESAU`) share one `SaveManager.GetRelicData` slot via logical key; skip creating empty `SaveManager` sub-tables on non-holders during floor/room resets.
- Module contract: Every relic module returns `{ Key = "<registry_key>", Init = function(mod, ctx) ... end }` and cleanly removes/re-registers callbacks if `Init` is called repeatedly in tests.

## Review Focus

1. **Innate collectible Save/Continue & floor-cleanup leaks (`#10 Eden`, `#13 Keeper`)** — Because REPENTOGON `AddInnateCollectible` resets on game exit, Save & Continue MUST restore Eden's compiled floor passives and Keeper's `COLLECTIBLE_DEEP_POCKETS` without stacking duplicate innate copies; conversely, leaving a floor or converting one of Eden's compiled items into a permanent choice MUST remove its temporary innate copy so the player never keeps both innate + real copies.
2. **Eden Boss 3-choice pedestal atomicity & Save/Continue rehydration (`#10 Eden`)** — All 3 Boss pedestals (Keep A / Keep B / Reforge Stats+) MUST persist by `tostring(InitSeed)` in `SaveManager`, lock to the owning player slot, remove all sibling pedestals immediately when any one is picked, and NEVER grant a duplicate *Prime Seed* collectible or leave stale choice pedestals after re-entering the room.
3. **Apollyon Void active whitelist safety & Black Rune separation (`#14 Apollyon`)** — `MC_PRE_PICKUP_VOIDED(pickup, isBlackRune)` MUST ignore `isBlackRune == true`, NEVER waste passive stat budget on maxed speed (`MoveSpeed >= 1.85`), and periodic miniature satellite active pulses MUST NEVER raw-cast run-ending or destructive actives (`Plan C`, `R Key`, `Genesis`, `Glowing Hourglass`, `Damocles`, `Void`, `Abyss`, `D4`/`D100`, `Clickety Clack`/`Metronome`).
4. **Bethany Wisp removal false triggers & split/fusion loops (`#16 Bethany`)** — Room transitions (`MC_PRE_CHANGE_ROOM`), floor transitions, and intentional 2-to-1 Seraphim fusion removals MUST NOT trigger Wisp shatter retaliation beams or 35% split spawns; split wisps MUST carry cooldown/tag guards to prevent infinite shatter-split cascades.
5. **Jacob & Esau cache ping-pong & twin echo recursion (`#17 Jacob & Esau`)** — Underdog 50% Damage/Tears equalization MUST read a non-recursive pre-bonus stat snapshot rather than triggering mutual `EvaluateItems()` loops between Jacob and Esau, and retaliation double-volley echo tears MUST tag `ApexTwinEcho = true` so echo tears never spawn further echoes or re-trigger 50% tear-flag sharing infinitely.

---

### Task 1: Shared Core Utility Additions (`scripts/core/utils.lua`), Unified Base Stats (`scripts/core/base_stats.lua`), & Phase 2B Mock Parity

**Files:**
- Create: `scripts/core/base_stats.lua`
- Create: `tests/test_base_stats.lua`
- Modify: `scripts/core/registry.lua` (add `baseStats` table to all 34 `RAW_DEFS` entries per Spec §4.7)
- Modify: `scripts/core/eid_integration.lua` (auto-prepend formatted CN/EN green stat line from `def.baseStats`)
- Modify: `main.lua` (initialize `BaseStats.Init(mod, ctx)` in ordered core init)
- Modify: `scripts/core/utils.lua` (add `Utils.ResolveOwnerPlayer`, `Utils.AddTearFlag`)
- Modify: `tests/mock_isaac.lua` (add verified Phase 2B enums, callbacks, and mock helpers)
- Modify: `tests/test_utils.lua` (add unit tests for new helpers and mocks)

**Interfaces:**
- Consumes: Existing `scripts/core/utils.lua`, `scripts/core/registry.lua`, `scripts/core/save_manager.lua`, `tests/mock_isaac.lua`
- Produces (`scripts/core/base_stats.lua`):
  - `BaseStats.Init(mod, ctx) -> nil`: evaluates `MC_EVALUATE_CACHE` (`damage`, `tears` via `Utils.AddFlatTears`, `speed`, `range * 40`, `luck`) for every Apex Relic held by `player`, and grants one-time pickup hearts (`maxHearts` + fill, `soulHearts`, `blackHearts`, `boneHearts`) on `MC_POST_ADD_COLLECTIBLE` guarded by `SaveManager.GetRelicData(player, def.key).baseHeartsGranted = true` (skipping re-grants on Save & Continue, mirrored twin pickups only granting once per recipient entity via `Utils.GetEntityKey` / slot, and strictly respecting Spec §4.7 health-type rules).
  - `BaseStats.FormatSummary(baseStats, lang) -> string` (`"en"` / `"cn"` EID summary line, e.g. `"↑ +0.25 移速，+1 红心容器"`).
- Produces (`scripts/core/utils.lua`):
  - `Utils.ResolveOwnerPlayer(entity) -> EntityPlayer|nil` (resolves `entity:ToPlayer()`, `familiar.Player`, `entity.SpawnerEntity`, and `entity.Parent` up to depth 3; nil-safe)
  - `Utils.AddTearFlag(tear, flags) -> boolean` (calls `tear:AddTearFlags(flags)` when available, else bitwise-ORs `tear.TearFlags` safely for numeric masks)
- Produces (`tests/mock_isaac.lua`):
  - Verified enums: `CollectibleType.COLLECTIBLE_DEEP_POCKETS = 416`, `FamiliarVariant.INCUBUS = 80`, `FamiliarVariant.WISP = 206`, `FamiliarVariant.TWISTED_BABY = 235`, `FamiliarVariant.ITEM_WISP = 237`, `EffectVariant.BLACK_HOLE = 107`, `LaserVariant.LIGHT_BEAM = 5`, `TearVariant.BONE = 29`, `TearFlags.TEAR_LIGHT_FROM_HEAVEN`, `TearFlags.TEAR_MIDAS`, `TearFlags.TEAR_RIFT`, `SoundEffect.SOUND_BONE_SNAP = 462`, `SoundEffect.SOUND_BLACK_POOF = 80`, `SoundEffect.SOUND_LIGHTBOLT = 172`, `SoundEffect.SOUND_PENNYPICKUP = 234`.
  - Verified `1.0.12e` callbacks: `MC_PRE_PLAYER_APPLY_INNATE_COLLECTIBLE_NUM = 1092`, `MC_EVALUATE_FAMILIAR_MULTIPLIER = 1225`, `MC_POST_FAMILIAR_FIRE_PROJECTILE = 1252`, `MC_POST_FIRE_BONE_CLUB = 1254`, `MC_PRE_PICKUP_VOIDED = 1265`, `MC_PICKUP_GET_COIN_VALUE = 1250`, `MC_POST_PICKUP_COLLISION = 1239`, `MC_PRE_PLAYER_TRIGGER_ROOM_CLEAR = 1069`.
  - Mock methods & helpers:
    - Player: `AddInnateCollectible(id, amount)`, `GetInnateCollectibleNum(id)` (reset on mock Save/Continue reload to faithfully mirror `rgon_changelog.txt`!), `GetMaxCoins()` (`999` if `HasCollectible(COLLECTIBLE_DEEP_POCKETS)` else `99`), `AddWisp(collectibleId, pos, adjustOrbitLayer)`, `GetSubPlayer()`/`SetSubPlayer(sub)`, `GetOtherTwin()`/`SetOtherTwin(twin)`, `GetMainTwin()`, `NeedsCharge(slot)`, `SetActiveCharge(charge, slot)`, `GetActiveCharge(slot)`, `GetBatteryCharge(slot)`, `GetMaxCharge(slot)`.
    - Familiar: `familiar.Player`, `familiar.MaxHitPoints`, `familiar.HitPoints`, `familiar:GetMultiplier()`, `familiar:InvalidateCachedMultiplier()`.
    - Pickup: `pickup.OptionsPickupIndex`, `pickup:TriggerTheresOptionsPickup()`.
    - Room/MockIsaac triggers: `MockIsaac.SpawnFamiliar(variant, subType, pos, player)`, `MockIsaac.TriggerFamiliarMultiplier(familiar)`, `MockIsaac.TriggerFamiliarFireProjectile(tear, familiar)`, `MockIsaac.TriggerFireBoneClub(knife, player)`, `MockIsaac.TriggerPickupVoided(pickup, isBlackRune)`, `MockIsaac.TriggerEntityRemove(entity)`, `MockIsaac.TriggerPreChangeRoom()`.

- [ ] **Step 1: Write failing tests in `tests/test_utils.lua` and `tests/test_base_stats.lua`**

Verify: (a) `Utils.ResolveOwnerPlayer` walks tear -> Incubus familiar -> player and returns `nil` on enemy/nil; `Utils.AddTearFlag` works with both `AddTearFlags` method and plain bitmask; `MockIsaac` innate collectibles reset on simulated Save & Continue reload; `player:GetMaxCoins()` returns `99` normally and `999` with innate `COLLECTIBLE_DEEP_POCKETS`; `FamiliarVariant.WISP == 206` and `FamiliarVariant.TWISTED_BABY == 235`; `TriggerFamiliarMultiplier` chains numeric return values; (b) `BaseStats` applies `damage`, `tears` (via `AddFlatTears`), `speed`, `range` (`* 40`), and `luck` for all 34 `Registry` entries, grants one-time `maxHearts`/`soulHearts`/`blackHearts`/`boneHearts` strictly once on pickup (zero duplicate grants on Save & Continue), verifies zero HP grants on `lost`, `t_lost`, `keeper`, `t_keeper`, `eve`, and verifies `EIDIntegration` prepends the formatted CN/EN stat line.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_utils.lua tests/test_base_stats.lua`
Expected: FAIL (`Utils.ResolveOwnerPlayer` is nil / `module 'scripts.core.base_stats' not found`).

- [ ] **Step 3: Implement `scripts/core/base_stats.lua`, populate `baseStats` in `scripts/core/registry.lua`, wire `BaseStats` in `main.lua` & `eid_integration.lua`, add `Utils` helpers, and extend `tests/mock_isaac.lua`**

- [ ] **Step 4: Run full dual-profile test suite**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e --all`
- `node tools/test-runner/run_tests.js --profile repentance_plus --all`
Expected: All existing + updated suites PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/utils.lua scripts/core/base_stats.lua scripts/core/registry.lua scripts/core/eid_integration.lua main.lua tests/mock_isaac.lua tests/test_utils.lua tests/test_base_stats.lua
git commit -m "feat(core): add unified base stats, owner/tear-flag utils, and Phase 2B mock parity"
```

---

### Task 2: #10 表伊甸 (Eden) — *Prime Seed / 原初代码*

**Files:**
- Create: `scripts/items/normal/10_eden.lua`
- Test: `tests/test_10_eden.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`, `ctx.Compat`
- Produces: `{ Key = "eden", Init = function(mod, ctx) ... end }`, plus testable helpers (`PrimeSeed.RollFloorCompiledPair(player, seed)`, `PrimeSeed.ComputeNonDecreasingReforge(currentStats, seed)`).

**Spec Behavior Pinned:**
1. **Per-Floor Temporary Compilation (2 random passives, ≥1 Q3–Q4):** On first pickup on a floor AND on every `MC_POST_NEW_LEVEL` (keyed per floor `stage:stageType` in `SaveManager.GetRelicData(player, "eden")` so room re-entry never re-rolls):
   - First revoke any previous floor's temporary compiled IDs via `AddInnateCollectible(id, -1)` (fallback `RemoveCollectible` if `AddInnateCollectible` unavailable).
   - Select 2 distinct non-quest, non-ApexRelic, non-owned passive collectibles (`ItemType.ITEM_PASSIVE` / `ITEM_FAMILIAR`): slot A strictly `Quality >= 3`, slot B any valid passive (`Quality >= 0`), never `COLLECTIBLE_BREAKFAST` unless pool exhausted.
   - Persist `compiledA`, `compiledB`, `compiledFloorKey`, `bossChoiceResolved = false` in `relicData` and grant both via `AddInnateCollectible(id, 1)`.
   - On `MC_POST_GAME_STARTED(isContinued == true)` / first `MC_POST_PEFFECT_UPDATE` reconciliation, re-apply `AddInnateCollectible(id, 1)` for any active unresolved `compiledA`/`compiledB` strictly once per session (**Review Focus #1**).
2. **Boss Room Vanilla-Style 3-Choice Mutually Exclusive Pedestals:** On `MC_PRE_SPAWN_CLEAN_AWARD` in `ROOM_BOSS` (excluding Greed mode; once per floor while `bossChoiceResolved ~= true`):
   - Spawn 3 pedestals in a clean horizontal row at safe room positions (avoiding doors, trapdoors, Polaroid/Negative spots), sharing one `OptionsPickupIndex` (`510 + stage`):
     - Left (`choice = "keep_a"`): `SubType = compiledA` — label `"Keep A"`.
     - Center (`choice = "keep_b"`): `SubType = compiledB` — label `"Keep B"`.
     - Right (`choice = "reforge"`): `SubType = edenRelicDef.itemId` — label `"Reforge+"` (non-decreasing full-stat reforge).
   - Persist `edenChoices[tostring(pickup.InitSeed)] = { slotKey, choice, itemId, groupId }` in `SaveManager.GetRunState()` so pedestals survive room exit/re-entry and Save & Continue (**Review Focus #2**).
   - Render choice labels beneath pedestals in `MC_POST_PICKUP_RENDER` using `Utils.GetScreenRenderPos` skipping `Utils.IsWaterReflectPass`.
3. **Atomic Choice Resolution (`MC_PRE_PICKUP_COLLISION` registered at `CallbackPriority.EARLY`):**
   - Intercepts choice pedestals before `PoolManager`/`AltarManager` (`data.ApexEdenChoice ~= nil` rehydrated from `SaveManager` by `InitSeed`), and blocks non-owner co-op players (`return false`).
   - On owner touch: always `return false` (preventing double-collection or duplicate *Prime Seed*), immediately mark `bossChoiceResolved = true`, remove all 3 sibling pedestals in `groupId` from room and `edenChoices`:
     - `"keep_a"` / `"keep_b"`: revoke the chosen ID's temporary innate copy (`AddInnateCollectible(chosenId, -1)`) and grant it permanently (`AddCollectible(chosenId, 0, true)`), leaving the unchosen compiled item active until floor end.
     - `"reforge"`: apply permanent non-decreasing stat boosts stored in `relicData.reforgeBonuses` (`damage >= +0.5`, `tps >= +0.35`, `speed >= +0.08`, `range >= +0.8`, `luck >= +1.0`, with weighted random surge on 2 stats, never lowering any stat!) and trigger `EvaluateItems()` + `SOUND_SUPERHOLY`.

- [ ] **Step 1: Write failing tests in `tests/test_10_eden.lua`**

Verify: (a) floor entry compiles 2 distinct passives with at least one `Quality >= 3`, grants via innate API, and clears previous floor's temporary innate items on `MC_POST_NEW_LEVEL`, (b) **Review Focus #1**: simulated Save & Continue re-applies innate items exactly once without doubling, (c) clearing Boss room spawns 3 mutually exclusive pedestals persisted by `InitSeed`, (d) **Review Focus #2**: picking `"keep_a"` converts A to permanent (removing its innate copy so total count == 1), vanishes B & Reforge pedestals immediately, and blocks non-owner co-op players; picking `"reforge"` grants strictly non-decreasing bonuses without duplicating *Prime Seed*, (e) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_10_eden.lua`
Expected: FAIL (`module 'scripts.items.normal.10_eden' not found`).

- [ ] **Step 3: Implement `scripts/items/normal/10_eden.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_10_eden.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_10_eden.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/10_eden.lua tests/test_10_eden.lua
git commit -m "feat(items): implement #10 Eden Prime Seed relic"
```

---

### Task 3: #12 表莉莉丝 (Lilith) — *Primeval Womb / 万魔母胎*

**Files:**
- Create: `scripts/items/normal/12_lilith.lua`
- Test: `tests/test_12_lilith.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`, `ctx.Compat`
- Produces: `{ Key = "lilith", Init = function(mod, ctx) ... end }`, plus testable helpers (`PrimevalWomb.GetBonusChargeChance(familiarCount)`).

**Spec Behavior Pinned:**
1. **Box of Friends 1-Room Echo Retention (`残影继承`):**
   - On `MC_USE_ITEM(COLLECTIBLE_BOX_OF_FRIENDS)`: increment `pendingEchoStacks` (capped at `4` per room to avoid runaway familiar lag).
   - On `MC_POST_NEW_ROOM`: if `activeEchoStacks > 0` from the room just exited, drop it (echo lasts strictly 1 extra room!). If `pendingEchoStacks > 0`, promote `activeEchoStacks = pendingEchoStacks`, reset `pendingEchoStacks = 0`, and call `player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, false, activeEchoStacks)` so duplicated familiars fight through the next room's combat and naturally expire upon leaving that room (no infinite chaining across rooms!).
   - Persist `pendingEchoStacks` and `activeEchoStacks` in `relicData` across Save & Continue.
2. **All Familiars Inherit Player Tear Effects + `1.35×` Synergy Multiplier:**
   - In `MC_EVALUATE_FAMILIAR_MULTIPLIER(familiar, mult, player)`: if `Utils.HasRelic(player, "lilith", Registry)`, return `mult * 1.35`. On pickup (`MC_POST_ADD_COLLECTIBLE`) and `MC_FAMILIAR_INIT`, call `familiar:InvalidateCachedMultiplier()` when present.
   - In `MC_POST_FAMILIAR_FIRE_PROJECTILE(tear)` (plus `MC_POST_TEAR_INIT` fallback when `tear.SpawnerEntity` is an `ENTITY_FAMILIAR`): resolve owning player via `Utils.ResolveOwnerPlayer(tear.SpawnerEntity)` and copy `player.TearFlags` onto `tear` via `Utils.AddTearFlag(tear, player.TearFlags)` (deduped by `GetEntityKey(tear)`).
3. **Every 3 Familiars Boosts Kill-Charge Chance:** On hostile enemy death (`MC_POST_NPC_DEATH`, deduped by `GetEntityKey(npc)`), count active `ENTITY_FAMILIAR` entities owned by the holder (excluding decorative/non-combat dummy entities if needed; including Incubus, Twisted Baby, Box echoes, blue flies capped at max 6 counted from flies so Hive Mind doesn't trivialize to 100%): `chance = math.min(0.60, math.floor(familiarCount / 3) * 0.12)`. On roll success, if `player:NeedsCharge(ActiveSlot.SLOT_PRIMARY)`, grant `+1` active charge.

- [ ] **Step 1: Write failing tests in `tests/test_12_lilith.lua`**

Verify: (a) using `COLLECTIBLE_BOX_OF_FRIENDS` sets `pendingEchoStacks`, entering Room B applies `AddCollectibleEffect(COLLECTIBLE_BOX_OF_FRIENDS, false, stacks)` once, and entering Room C does NOT carry over again unless Box of Friends was reused in Room B, (b) `MC_EVALUATE_FAMILIAR_MULTIPLIER` returns `mult * 1.35` only for holders, (c) familiar-fired tears (`INCUBUS`, `TWISTED_BABY`, generic familiar) inherit player's `TearFlags` (`TEAR_HOMING | TEAR_POISON`), (d) kill-charge probability scales per 3 familiars (`0` at 2 familiars, `0.12` at 3, `0.24` at 6, capped at `0.60`) and charges `SLOT_PRIMARY` when `NeedsCharge` is true, (e) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_12_lilith.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/12_lilith.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_12_lilith.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_12_lilith.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/12_lilith.lua tests/test_12_lilith.lua
git commit -m "feat(items): implement #12 Lilith Primeval Womb relic"
```

---

### Task 4: #13 表店长 (Keeper) — *Midas Vault / 贪婪金库*

**Files:**
- Create: `scripts/items/normal/13_keeper.lua`
- Test: `tests/test_13_keeper.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "keeper", Init = function(mod, ctx) ... end }`, plus testable helpers (`MidasVault.GetCoinDamageMult(coins)`, `MidasVault.GetCoinFlatTps(coins)`, `MidasVault.GetAmmoForCoinSubType(subType)`).

**Spec Behavior Pinned:**
1. **999 Coin Cap Expansion:** Grant innate `CollectibleType.COLLECTIBLE_DEEP_POCKETS` (`player:AddInnateCollectible(CollectibleType.COLLECTIBLE_DEEP_POCKETS, 1)`) when Keeper acquires the relic (tracked in `relicData.deepPocketsGranted = true` and reconciled strictly once per session after Save & Continue — **Review Focus #1**), raising `player:GetMaxCoins()` natively to `999`.
2. **Every 10 Coins Boosts Triple-Shot Damage Multiplier & Breaks Tears Soft Cap:** Track `lastCoinTier = math.floor(coins / 10)` in `MC_POST_PEFFECT_UPDATE` and trigger `CACHE_DAMAGE | CACHE_FIREDELAY` whenever tier changes:
   - `CACHE_DAMAGE`: `player.Damage = player.Damage * math.min(3.0, 1.0 + tiers * 0.03)` (`+3%` per 10 coins, up to `3.0×`).
   - `CACHE_FIREDELAY`: `Utils.AddFlatTears(player, math.min(4.0, tiers * 0.08))` (`+0.08` flat TPS per 10 coins, breaking the soft cap).
3. **Full Coin-Hearts Coin Pickup Loads "Pure Gold Magazine" (`纯金弹匣`):**
   - Detect coin collection in `MC_PRE_PICKUP_COLLISION` / `MC_POST_PICKUP_COLLISION` (`PICKUP_COIN`) when `player:GetHearts() >= player:GetEffectiveMaxHearts()` (full coin-hearts, deduped by `GetEntityKey(pickup)` so one coin never double-loads): load `goldMag` (persisted in `relicData`, capped at `60` volleys): penny/double `+3/+6`, nickel `+8`, dime `+15`, lucky penny `+6`, golden coin `+10`.
   - On `MC_POST_FIRE_TEAR`: if `goldMag > 0` (or same-frame active volley window `volleyFrame == frameCount` so all 3–4 spread tears of a single shot share 1 ammo charge!), decrement `goldMag` once per volley frame and transform each tear into an **Armor-Piercing Midas Round**: `TearVariant.COIN`, golden tint, `Utils.AddTearFlag(tear, TEAR_PIERCING | TEAR_MIDAS)`, `CollisionDamage * 1.35`, tagged `ApexGoldRound = true`.
   - On enemy hit by `ApexGoldRound` (`MC_ENTITY_TAKE_DMG`): spawn `1` blue fly (`player:AddBlueFlies(1, enemy.Position, nil)`, `12`-frame cooldown per `GetEntityKey(enemy)`). Mark `goldMarkedKill[GetEntityKey(enemy)] = frameCount + 30`.
   - On hostile enemy death (`MC_POST_NPC_DEATH`, deduped by `GetEntityKey`) while `goldMarkedKill` is active: burst `2–4` pennies (`COIN_PENNY`, `15%` chance one upgrades to `COIN_NICKEL`) with radial scatter velocity.

- [ ] **Step 1: Write failing tests in `tests/test_13_keeper.lua`**

Verify: (a) picking up relic grants innate `COLLECTIBLE_DEEP_POCKETS` so `player:GetMaxCoins() == 999`, and Save & Continue restores it once without stacking (**Review Focus #1**), (b) holding 0, 50, 200, 999 coins scales `CACHE_DAMAGE` multiplier and flat TPS via `Utils.AddFlatTears` accurately, (c) collecting coins while injured does NOT load `goldMag`, while collecting at full coin-hearts loads `goldMag` (capped at 60), (d) firing a 3-tear triple-shot in the same frame consumes only `1` `goldMag` volley while upgrading all 3 tears to `TearVariant.COIN` + `TEAR_PIERCING | TEAR_MIDAS` + `1.35x` damage, (e) Gold Round hits spawn blue flies (rate-limited) and kills burst 2–4 coins, (f) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_13_keeper.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/13_keeper.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_13_keeper.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_13_keeper.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/13_keeper.lua tests/test_13_keeper.lua
git commit -m "feat(items): implement #13 Keeper Midas Vault relic"
```

---

### Task 5: #14 表亚玻伦 (Apollyon) — *Singularity Core / 奇点核心*

**Files:**
- Create: `scripts/items/normal/14_apollyon.lua`
- Test: `tests/test_14_apollyon.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`, `ctx.Compat`
- Produces: `{ Key = "apollyon", Init = function(mod, ctx) ... end }`, plus testable helpers (`SingularityCore.GetQualityRefinementBudget(quality)`, `SingularityCore.IsSafeMiniPulseActive(itemId)`, `SingularityCore.GetSatelliteCount(voidCount)`).

**Spec Behavior Pinned:**
1. **Void Absorption Interception (`MC_PRE_USE_ITEM(COLLECTIBLE_VOID)` + `MC_PRE_PICKUP_VOIDED`):**
   - On `MC_PRE_USE_ITEM(COLLECTIBLE_VOID)`: record active Void user (`activeVoidSlotKey`, `activeVoidFrame = frameCount`).
   - On `MC_PRE_PICKUP_VOIDED(pickup, isBlackRune)`: strictly ignore `isBlackRune == true` (**Review Focus #3**) and non-collectible/empty pedestals (`Variant ~= PICKUP_COLLECTIBLE` or `SubType <= 0`), deduped by `GetEntityKey(pickup)`:
     - Look up `ItemConfig:GetCollectible(pickup.SubType)`.
     - **Passive (`ITEM_PASSIVE` or `ITEM_FAMILIAR`):** allocate quality-scaled refinement budget (`Q0: 1.0, Q1: 1.5, Q2: 2.0, Q3: 3.0, Q4: 4.0`) across `damage`, `tps`, `range`, `shotspeed`, `luck`, and `speed` ONLY if `player.MoveSpeed < 1.85` (**Review Focus #3** — zero wasted points on capped speed!). Persist cumulative `refinedStats` in `relicData` and apply in `MC_EVALUATE_CACHE`.
     - **Active (`ITEM_ACTIVE`):** record `pickup.SubType` in `relicData.absorbedActives` (FIFO capped at `8` unique entries) if safe/recognized, or tag as generic `"gravity_nova"` pulse source so every absorbed active empowers satellites without dangerous raw-casting!
     - Increment `relicData.voidCount`; satellites = `math.min(6, math.floor(voidCount / 2))`.
2. **Orbiting Mini Black Hole Satellites (1 per 2 Voided Collectibles, max 6):**
   - Updated every tick in `MC_POST_PEFFECT_UPDATE` (orbit radius `62`, angular speed `0.055 rad/tick`), rendered on `MC_POST_RENDER` via `Utils.GetScreenRenderPos` skipping `Utils.IsWaterReflectPass`:
     - **Gravity Pull:** gently pull non-boss hostile enemies within radius `115` (`vel += dir * 0.65`, bosses `0.15` capped so bosses never snap onto player).
     - **Bullet Crushing:** call `Utils.ClearEnemyProjectiles(satPos, 36)`.
     - **Contact Damage:** deal `player.Damage * 1.4` every `15` frames to hostile enemies within radius `26` (`inSingularityDmg` recursion guard).
     - **Periodic Miniature Absorbed-Active Pulse:** every `180` frames during active combat (hostile enemy exists in room) when `#absorbedActives > 0`, trigger a safe miniature pulse from a curated non-destructive dispatcher (`IsSafeMiniPulseActive` blocks `Plan C`, `R Key`, `Genesis`, `Glowing Hourglass`, `Damocles`, `Void`, `Abyss`, `D4`, `D100`, `Metronome` — **Review Focus #3**): e.g., Book of Belial -> mini red laser ring, Tammy's Head -> 6-way mini tears, Shoop/Brimstone -> short thin laser, Crack the Sky -> 1 light beam, fallback -> miniature Gravity Nova (AoE `player.Damage * 1.6` + `TEAR_RIFT` shard + bullet clear).

- [ ] **Step 1: Write failing tests in `tests/test_14_apollyon.lua`**

Verify: (a) Voiding a Q4 passive grants `4.0`-budget refined stats, and when `player.MoveSpeed >= 1.85` ZERO budget is allocated to speed (**Review Focus #3**), (b) `MC_PRE_PICKUP_VOIDED` with `isBlackRune == true` is completely ignored (**Review Focus #3**), (c) every 2 voided items spawns 1 orbiting Mini Black Hole Satellite (capped at 6) that pulls enemies, destroys projectiles within `36` via `Remove()`, and deals contact damage without recursion, (d) absorbing an unsafe active (`COLLECTIBLE_R_KEY`, `COLLECTIBLE_VOID`, `COLLECTIBLE_D100`) NEVER calls `UseActiveItem` on it and safely falls back to miniature Gravity Nova pulse (**Review Focus #3**), (e) Save & Continue preserves `voidCount`, `refinedStats`, and `absorbedActives`, (f) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_14_apollyon.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/14_apollyon.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_14_apollyon.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_14_apollyon.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/14_apollyon.lua tests/test_14_apollyon.lua
git commit -m "feat(items): implement #14 Apollyon Singularity Core relic"
```

---

### Task 6: #15 表遗骸 / 骨哥 (The Forgotten) — *Marrow Resonance / 魂骨共鸣*

**Files:**
- Create: `scripts/items/normal/15_forgotten.lua`
- Test: `tests/test_15_forgotten.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "forgotten", Init = function(mod, ctx) ... end }`, plus testable helpers (`MarrowResonance.GetResonanceDamageMult(stacks)`, `MarrowResonance.GetResonanceFlatTps(stacks)`).

**Spec Behavior Pinned:**
1. **Form-Switch Shockwave + Resonance Stacks:** Track `lastFormType` (`PLAYER_THEFORGOTTEN` vs `PLAYER_THESOUL`) per slot in `MC_POST_PEFFECT_UPDATE`. On form transition (debounced `12` frames):
   - Clear hostile projectiles within radius `160` (`Utils.ClearEnemyProjectiles`).
   - Deal `player.Damage * 2.0` shockwave damage to hostile enemies within radius `150` (`inResonanceWave` recursion guard) and play `SoundEffect.SOUND_BONE_SNAP`.
   - Add `+1` **Resonance Stack** (max `5`, `180`-frame decay timer refreshed on switch): `+15%` damage multiplier and `+0.35` flat TPS per stack in `MC_EVALUATE_CACHE`.
2. **Inactive Half Autonomous Co-Combat:**
   - **Controlling The Soul (`PLAYER_THESOUL`):** locate dormant Skeleton (`player:GetSubPlayer()`). Every `24` frames if a hostile enemy or hostile projectile is within `105` of skeleton position:
     - Auto-swing bone club around skeleton: clear hostile projectiles within `90` via `Utils.ClearEnemyProjectiles`; for each cleared bullet (max `2` per swing), fire a counter-deflected bone tear (`Utils.SafeSpawnTear(..., TearVariant.BONE, ...)` with `0.85 * player.Damage`) toward the nearest hostile enemy; deal `player.Damage * 1.8` melee bone strike to hostile enemies within `95` (`inAutoBone` guard).
   - **Controlling The Forgotten (`PLAYER_THEFORGOTTEN`):** on Bone Club swing (`MC_POST_FIRE_BONE_CLUB`, plus `18`-frame cadence fallback when holder swings/fires with hostile enemies present): overhead Soul volley fires **2 spectral homing Soul Tears** (`Utils.SafeSpawnTear`, `TEAR_SPECTRAL | TEAR_HOMING`, `0.75 * player.Damage`, aimed at nearest hostile enemy, tagged `ApexSoulAssist = true`).
3. **Sub-form continuity:** Both `PLAYER_THEFORGOTTEN` and `PLAYER_THESOUL` share `relicData` cleanly via `SaveManager.GetPlayerSlotKey`.

- [ ] **Step 1: Write failing tests in `tests/test_15_forgotten.lua`**

Verify: (a) switching `PLAYER_THEFORGOTTEN -> PLAYER_THESOUL` clears enemy bullets within `160`, damages nearby enemies without recursion, and stacks Resonance (`+15%` dmg, `+0.35` TPS per stack up to 5, decays after 180 frames), (b) while controlling Soul, dormant Skeleton (`GetSubPlayer()`) auto-swings every 24 frames: deflects bullets within `90` into airborne `TearVariant.BONE` shards (`Height == -23.75`) and strikes nearby enemies, (c) while controlling Forgotten, `MC_POST_FIRE_BONE_CLUB` triggers overhead Soul to fire 2 `TEAR_SPECTRAL | TEAR_HOMING` tears aimed at nearest hostile enemy, (d) non-holder players are unaffected, (e) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_15_forgotten.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/15_forgotten.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_15_forgotten.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_15_forgotten.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/15_forgotten.lua tests/test_15_forgotten.lua
git commit -m "feat(items): implement #15 Forgotten Marrow Resonance relic"
```

---

### Task 7: #16 表伯大尼 (Bethany) — *Codex of Seraphim / 圣咏典籍*

**Files:**
- Create: `scripts/items/normal/16_bethany.lua`
- Test: `tests/test_16_bethany.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "bethany", Init = function(mod, ctx) ... end }`, plus testable helpers (`CodexOfSeraphim.GetSeraphimCount(player)`).

**Spec Behavior Pinned:**
1. **Virtue Wisp Double HP:** On `MC_FAMILIAR_INIT(FamiliarVariant.WISP)` (and one-time sweep of existing holder wisps on pickup, latched in `doubledWisps[GetEntityKey(wisp)] = true`): multiply `wisp.MaxHitPoints` and `wisp.HitPoints` by `2.0`. Track `lastWispAttacker[GetEntityKey(wisp)]` on `MC_ENTITY_TAKE_DMG` against holder's wisps.
2. **Wisp Shatter Retaliation Light Beam + 35% Split:** Guard room/level transitions (`roomTransitioning = true` on `MC_PRE_CHANGE_ROOM` and `MC_POST_NEW_LEVEL`, cleared on `MC_POST_NEW_ROOM` + 2 frames) and skip wisps tagged `ApexFusedWisp = true` (**Review Focus #4**). On genuine combat shatter (`MC_POST_ENTITY_REMOVE` / `MC_POST_ENTITY_KILL` when `wisp.Variant == FamiliarVariant.WISP` owned by holder, deduped by `GetEntityKey(wisp)`):
   - Strike `lastWispAttacker` (if still `IsHostileEnemy`) or nearest hostile enemy with a homing Sacred Light Beam (`EntityLaser.ShootAngle(LaserVariant.LIGHT_BEAM, ...)` + `EffectVariant.CRACK_THE_SKY` + `player.Damage * 2.5` damage under `inSeraphimStrike` guard).
   - If wisp was NOT itself a recent split wisp (`ApexSplitWisp ~= true`) and split cooldown (`15` frames) elapsed, roll `35%` chance to spawn 1 replacement wisp (`player:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, wisp.Position, true)`, tagged `ApexSplitWisp = true` — **Review Focus #4**).
3. **≥8 Wisps → Uncapped "Seraphim Grand Wisp" Fusion (`炽天使大鬼火`):**
   - In `MC_POST_PEFFECT_UPDATE` (every `15` frames): count live holder `FamiliarVariant.WISP` entities. While `count >= 8` and `relicData.seraphimCount < 6`:
     - Pick 2 outer wisps, tag both `ApexFusedWisp = true` BEFORE calling `wisp:Remove()` (preventing fake shatter/split — **Review Focus #4**), and increment persisted `relicData.seraphimCount` (capped at `6`, does NOT occupy vanilla orbital wisp cap!).
   - Each **Seraphim Grand Wisp** orbits at outer radius `76` (rendered on `MC_POST_RENDER` via `Utils.GetScreenRenderPos`, skip `RENDER_WATER_REFLECT`):
     - **Micro-Shield:** absorbs 1 nearby hostile projectile (`radius 34`, `proj:Remove()`) per `90`-frame recharge.
     - **Sacred Light Spell:** every `55` frames during combat, fires a homing sacred tear (`Utils.SafeSpawnTear`, `TEAR_HOMING | TEAR_LIGHT_FROM_HEAVEN`, `player.Damage * 1.6`, aimed at nearest hostile enemy).

- [ ] **Step 1: Write failing tests in `tests/test_16_bethany.lua`**

Verify: (a) newly spawned and pre-existing `FamiliarVariant.WISP` HP is doubled strictly once (never 4x), (b) combat wisp shatter fires Sacred Light retaliation damage at attacker (or nearest foe) without recursion and splits at 35% into `ApexSplitWisp` that does NOT loop infinitely (**Review Focus #4**), (c) room-change removal (`MC_PRE_CHANGE_ROOM` -> `MC_POST_ENTITY_REMOVE`) triggers ZERO retaliation beams and ZERO splits (**Review Focus #4**), (d) reaching 8 wisps fuses 2 into 1 persisted Seraphim Grand Wisp (marking fused wisps `ApexFusedWisp` so zero shatter fires) that blocks projectiles on 90-frame micro-shield and fires homing sacred tears, (e) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_16_bethany.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/16_bethany.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_16_bethany.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_16_bethany.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/16_bethany.lua tests/test_16_bethany.lua
git commit -m "feat(items): implement #16 Bethany Codex of Seraphim relic"
```

---

### Task 8: #17 表雅各与以扫 (Jacob & Esau) — *Twinbound Knot / 双子同心结*

**Files:**
- Create: `scripts/items/normal/17_jacob_esau.lua`
- Test: `tests/test_17_jacob_esau.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "jacob_esau", Init = function(mod, ctx) ... end }`, plus testable helpers (`TwinboundKnot.PointToSegmentDistance(p, a, b)`).

**Spec Behavior Pinned:**
1. **Automatic Twin Mirroring on Any Pickup:** On `MC_POST_ADD_COLLECTIBLE` for `jacob_esau` relic ID (covering natural pedestal pickups in addition to Altar pickups), if `otherTwin = player:GetOtherTwin()` lacks the relic, mirror it via `otherTwin:AddCollectible(relicId, 0, false)` (guarded against recursion).
2. **Searing Bond Light Chain (`羁绊光链`):**
   - Run once per twin pair per tick in `MC_POST_PEFFECT_UPDATE` (elected leader = twin with smaller `Utils.GetPtrHash`; skip if `otherTwin == nil` or distance `> 420`).
   - Every `6` frames: check every hostile enemy in room; if `PointToSegmentDistance(enemy.Position, twinA.Position, twinB.Position) <= 26`, deal `(twinA.Damage + twinB.Damage) * 0.45` damage (`inBondChain` recursion guard) + `AddBurn`.
   - Render glowing gold-violet light chain segments between twins on `MC_POST_RENDER` via `Utils.GetScreenRenderPos` skipping `Utils.IsWaterReflectPass`.
3. **50% Shared Tear Effects + Non-Recursive Underdog Stat Equalization:**
   - **Tear Sharing:** On `MC_POST_FIRE_TEAR` (skip `ApexTwinEcho == true` — **Review Focus #5**): if `otherTwin` exists and deterministic roll `< 0.50`, merge `otherTwin.TearFlags` onto `tear` via `Utils.AddTearFlag`.
   - **Stat Equalization (No Ping-Pong — Review Focus #5):** Record each twin's pre-compensation baseline `{ baseDamage, baseTps }` during `MC_EVALUATE_CACHE` BEFORE applying compensation (or snapshot `rawDamage = player.Damage`, `rawTps = 30 / (MaxFireDelay + 1)` cleanly before adding our delta, storing `appliedDmgBonus`/`appliedTpsBonus` per entity key so `otherBase = other.Damage - otherAppliedDmgBonus`). Add `math.max(0, (otherBaseDmg - selfBaseDmg) * 0.50)` to `player.Damage` and `math.max(0, (otherBaseTps - selfBaseTps) * 0.50)` via `Utils.AddFlatTears` — NEVER triggering `otherTwin:EvaluateItems()` inside `MC_EVALUATE_CACHE` (only invalidate once from `MC_POST_PEFFECT_UPDATE` when base delta shifts!).
4. **Twin-Hit Protective Retaliation (`3s` Invincibility + Double Counter-Volley):**
   - On `MC_ENTITY_TAKE_DMG` to either twin (ignore `DAMAGE_FAKE`, `60`-frame cooldown per hurt twin): grant `otherTwin` `90` frames invincibility (`otherTwin:SetMinDamageCooldown(90)`) and set `retaliateUntil[GetEntityKey(otherTwin)] = frameCount + 90`.
   - While `frameCount <= retaliateUntil[key]`, every non-echo tear fired by that twin spawns 1 offset twin echo tear via `Utils.SafeSpawnTear` carrying the same damage/variant/flags and tagged `ApexTwinEcho = true` (**Review Focus #5** — never spawns recursive echoes).

- [ ] **Step 1: Write failing tests in `tests/test_17_jacob_esau.lua`**

Verify: (a) picking up relic on Jacob auto-mirrors to Esau without recursion, (b) hostile enemy standing on segment between Jacob and Esau takes `(jacob.Damage + esau.Damage) * 0.45` burn damage every 6 frames while distant enemies take 0, (c) **Review Focus #5**: underdog equalization lifts Jacob (`Dmg 3.5`, `TPS 2.73`) halfway toward Esau (`Dmg 9.5`, `TPS 5.73`) without inflating Esau or causing infinite cache recursion, (d) 50% tear-flag sharing merges sibling's `TearFlags` onto fired tears, (e) hitting Jacob grants Esau 90-frame invincibility and causes Esau's tears to fire 1 airborne `ApexTwinEcho` tear (`Height == -23.75`) without infinite echo spawning (**Review Focus #5**), (f) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_17_jacob_esau.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/17_jacob_esau.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_17_jacob_esau.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_17_jacob_esau.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/17_jacob_esau.lua tests/test_17_jacob_esau.lua
git commit -m "feat(items): implement #17 Jacob & Esau Twinbound Knot relic"
```

---

### Task 9: Wiring, Phase 2B E2E Regression, Release Build (`v0.3.0`), & Local Game Redeploy

**Files:**
- Modify: `main.lua` (register `10_eden`, `12_lilith`..`17_jacob_esau` in `ITEM_MODULES` -> 20 total; bump `VERSION = "0.3.0"`)
- Modify: `metadata.xml` (`<version>0.3.0</version>`)
- Modify: `tools/validate_mod.py` (expect `version = "0.3.0"`)
- Modify: `tests/test_main_bootstrap.lua` (assert `Version == "0.3.0"` and 20 registered modules)
- Modify: `build.ps1` (output `ApexRelics-v0.3.0-normal-complete.zip`; add `scripts/core/base_stats.lua` + the 7 new Lua files to `$RequiredEntries` -> `80` verified POSIX entries)
- Create: `tests/test_e2e_phase2b.lua`
- Modify: `DEVLOG.md` (single consolidated `<= 5`-line entry after all verifications pass; keep `已知坑与约束 <= 15`)

**Interfaces:**
- Consumes: All 20 active relic modules (all 17 Normal + 3 Phase 1 Tainted), `main.lua`, `build.ps1`, `tools/validate_mod.py`
- Produces: Verified archive `d:\gemini\mods\binding-of-isaac\archives\ApexRelics-v0.3.0-normal-complete.zip` (`80/80` required POSIX entries, `0` forbidden) cleanly deployed to `D:\steam\steamapps\common\The Binding of Isaac Rebirth\mods\ApexRelics\`.

- [ ] **Step 1: Write failing E2E test in `tests/test_e2e_phase2b.lua`**

Verify: (a) `main.lua` boots cleanly with all 20 relic modules registered (all 17 Normal + `t_isaac`, `t_cain`, `t_lost`) on both `1.0.12e` and `repentance_plus`, (b) all 7 new Phase 2B characters resolve valid `itemId > 0`, CN/EN EID entries, and cross-character isolation, (c) Save & Continue JSON round-trip preserves Eden compiled pair/choices, Lilith echo stacks, Keeper `goldMag` + re-applied `COLLECTIBLE_DEEP_POCKETS`, Apollyon `voidCount`/`refinedStats`/`absorbedActives`, Bethany `seraphimCount` with zero userdata leakage.

- [ ] **Step 2: Run test to verify it fails before `main.lua` wiring**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_e2e_phase2b.lua`
Expected: FAIL (7 new modules not yet wired in `main.lua`).

- [ ] **Step 3: Wire `main.lua`, bump `metadata.xml` / `validate_mod.py` / `test_main_bootstrap.lua` / `build.ps1` to `0.3.0`**

- [ ] **Step 4: Run complete verification suite**

Run all 4 commands and confirm ALL exit 0:
- `py -3 tools/validate_mod.py`
- `node tools/test-runner/run_tests.js --profile 1.0.12e --all`
- `node tools/test-runner/run_tests.js --profile repentance_plus --all`
- `powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1`

Expected: All 32 test suites pass on both profiles (0 failures), `validate_mod.py` passes, and `build.ps1` emits `ApexRelics-v0.3.0-normal-complete.zip` with `80/80` required POSIX entries and `0` forbidden entries.

- [ ] **Step 5: Update `DEVLOG.md`, commit, and redeploy `v0.3.0` to local Isaac `mods/ApexRelics`**

Append 1 concise `<= 5`-line entry to `DEVLOG.md` after verification passes (and verify `已知坑与约束 <= 15`), commit cleanly, confirm `isaac-ng.exe` is not running, and deploy `ApexRelics-v0.3.0-normal-complete.zip` cleanly into `D:\steam\steamapps\common\The Binding of Isaac Rebirth\mods\ApexRelics\`.
