# Apex Relics Phase 2A (Normal Characters #3–#9) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement shared core helpers (`scripts/core/utils.lua`), expand offline dual-profile mocks (`1.0.12e` & `repentance_plus`), and deliver the first 7 Phase 2 Normal-character Quality 5 relics (**#3 Cain, #4 Judas, #5 ???, #6 Eve, #7 Samson, #8 Azazel, #9 Lazarus**) with full bilingual EID/registry integration, offline TDD suites, and verified `v0.2.0` release packaging.

**Architecture:** Extract shared, recursion-safe entity/render/tears/projectile helpers into `scripts/core/utils.lua` (exposed on `ctx.Utils` in `main.lua`), then implement each of the 7 Normal characters as a self-contained module in `scripts/items/normal/03_cain.lua` through `09_lazarus.lua` following the `Key` + `Init(mod, ctx)` contract established in Phase 1. All modules persist run state exclusively as JSON-safe primitives in `SaveManager.GetRelicData(player, key)` and run identically under REPENTOGON `1.0.12e` (pure Repentance `v1.7.9b`) and Repentance+.

**Tech Stack:** Lua 5.3, REPENTOGON (`1.0.12e` & Repentance+ dual-compatible API), XML (`metadata.xml`, `content/items.xml`, `content/itempools.xml`), Node.js + `fengari` (`tools/test-runner/run_tests.js`), Python 3 (`tools/validate_mod.py`), PowerShell (`build.ps1`).

**Spec:** `docs/superpowers/specs/2026-12-27-apex-relics-design.md`

## Global Constraints

- Dual-version compatibility: Every task MUST pass under BOTH `node tools/test-runner/run_tests.js --profile 1.0.12e --all` AND `node tools/test-runner/run_tests.js --profile repentance_plus --all`. Never require `v1.1.0+` callbacks unconditionally without `Compat.HasCallback(...)` fallback.
- Engine & fengari safety: Avoid bitwise shifts `>= 31` in Lua literals; key JSON-persisted ID maps with `tostring(id)`; never persist userdata/Entity references in `SaveManager`; use `Utils.GetPtrHash` / `Utils.GetEntityKey` (`hash:InitSeed`) + `Exists()` for entity tracking.
- Real engine invariants (verified on `v1.7.9b.J835` + REPENTOGON `1.0.12e`): `content/itempools.xml` stays `<ItemPools></ItemPools>` (PascalCase); projectile deletion MUST call `proj:Remove()` (never `proj:Die()`); spawned airborne tears MUST set `Height = -23.75` and `FallingSpeed = 0`; custom screen overlays MUST use `WorldToScreen(pos) + renderOffset - room:GetRenderScrollOffset()` and skip `RenderMode.RENDER_WATER_REFLECT`; tears-up math MUST clamp `MaxFireDelay` at `-0.75` and never slow faster builds; `TearVariant.SCHYTHE` uses vanilla's `SCHYTHE` spelling; `EntityFlag.FLAG_FRIENDLY` is `1 << 29`.
- Cross-character isolation & dual-form sharing: Each relic activates only for players holding its `relicDef.itemId`; dual-form pairs (`PLAYER_JUDAS`/`PLAYER_BLACKJUDAS`, `PLAYER_LAZARUS`/`PLAYER_LAZARUS2`) share one `SaveManager.GetRelicData` slot via logical key.
- Module contract: Every relic module returns `{ Key = "<registry_key>", Init = function(mod, ctx) ... end }` and cleans up/idempotently re-initializes if `Init` is called in tests.

## Review Focus

1. **Callback recursion & infinite shard/beam/damage loops** — Combat damage modifiers (Judas crits, Samson vulnerability), AoE blasts (Samson shockwave, Azazel cross-Brimstone, Lazarus Purifying Ring, Blue Baby asphyxia zone, Eve ravens), and split shards (Blue Baby frost shards, Samson stone shards) run inside `MC_ENTITY_TAKE_DMG` / `MC_POST_FIRE_TEAR` / `MC_POST_LASER_COLLISION`. Each MUST guard against re-entrancy (`inEffectDamage` flag + entity tags like `ApexFrostShard`, `ApexStoneShard`, `ApexGehennaChain`) so effects never recursively trigger themselves.
2. **Judas dual-track Devil Deal dynamic price restoration** — Buying one 15/30-coin Devil Deal reduces Judas's coins mid-room; any remaining Devil/Black Market pedestal whose coin price is no longer affordable MUST immediately revert to its exact saved original heart price without corrupting `Price` to `0` or locking out heart deals.
3. **Lazarus Shroud Shield non-interference & container-restore idempotency** — Shroud Shield MUST NOT consume itself when Holy Mantle absorbs the hit or when damage is non-lethal / `DAMAGE_FAKE`, and revival red-heart restoration MUST only restore a lost container once per revival without duplicating containers on repeated frames or non-shrinking revives.
4. **Single-trigger latching for continuous-state entities** — Slot machine payouts (Cain), chest openings (Cain), poop spawn/destroy transitions (Blue Baby), and Brimstone beam-release detonations (Azazel) span multiple frames; each MUST latch on state transitions keyed by `GetEntityKey(entity)` so it fires strictly once per event.
5. **Dual-form & Save/Continue JSON round-trip resilience** — `PLAYER_JUDAS ↔ PLAYER_BLACKJUDAS` and `PLAYER_LAZARUS ↔ PLAYER_LAZARUS2` form switches and Save & Continue reloads MUST preserve banked permanent stats (`betrayalDeals`, `permRegicideDmg`, `poopsDestroyed`, `floorRavens`, `permRageDmg`, `rebirthStatBonuses`, `shroudShieldReady`) cleanly with zero userdata leakage.

---

### Task 1: Shared Core Utility Module (`scripts/core/utils.lua`) & Mock Parity Extensions

**Files:**
- Create: `scripts/core/utils.lua`
- Modify: `main.lua` (expose `ctx.Utils = Utils`)
- Modify: `tests/mock_isaac.lua` (fix `EntityFlag.FLAG_FRIENDLY = 1 << 29`; add verified `enums.lua`/`enums_ex.lua` enums, callbacks, and Laser/Slot/Poop/Shop/Revive/Status mock helpers)
- Test: `tests/test_utils.lua`

**Interfaces:**
- Consumes: `SaveManager.GetPlayerSlotKey(player)`, `Registry.GetByKey(key)`
- Produces (`scripts/core/utils.lua`):
  - `Utils.GetPtrHash(entity) -> string|number`
  - `Utils.GetEntityKey(entity) -> string` (composite `ptrHash:initSeed`)
  - `Utils.IsHostileEnemy(entity) -> boolean`
  - `Utils.ClearEnemyProjectiles(center, radius) -> integer` (deletes via `proj:Remove()`, skips `CANT_HIT_PLAYER` / friendly)
  - `Utils.AddFlatTears(player, flatTps) -> nil` (`30 / (MaxFireDelay + 1)` formula, `-0.75` floor, never slows faster builds)
  - `Utils.GetScreenRenderPos(room, worldPos, renderOffset) -> Vector`
  - `Utils.IsWaterReflectPass(room) -> boolean`
  - `Utils.SafeSpawnTear(player, variant, pos, vel, damage, scale) -> EntityTear|nil` (sets `Height = -23.75`, `FallingSpeed = 0`)
  - `Utils.PlaySound(soundId, volume, pitch) -> nil`
  - `Utils.HasRelic(player, relicKey, Registry) -> boolean, table|nil`
- Produces (`tests/mock_isaac.lua`):
  - Corrected `EntityFlag` (`FLAG_FREEZE=1<<5`, `FLAG_POISON=1<<6`, `FLAG_SLOW=1<<7`, `FLAG_CHARM=1<<8`, `FLAG_CONFUSION=1<<9`, `FLAG_MIDAS_FREEZE=1<<10`, `FLAG_FEAR=1<<11`, `FLAG_BURN=1<<12`, `FLAG_FRIENDLY=1<<29`, `FLAG_WEAKNESS=1<<28`, `FLAG_BLEED_OUT=1<<27`), `PickupPrice`, `LaserVariant`, `TearVariant` (with `SCHYTHE=8`, `COIN=20`, `STONE=22`, `BLOOD=1`, `BLUE=0`), `FamiliarVariant` (`BLUE_FLY=43`, `DEAD_BIRD=14`, `FLY_ORBITAL=33`), `PillEffect`, `SlotVariant`, `EffectVariant` (`POOF01=15`, `BLOOD_EXPLOSION=2`, `ROCK_PARTICLE=4`, `CRACK_THE_SKY=19`, `CREEP_RED=22`, `PLAYER_CREEP_HOLYWATER_TRAIL=54`, `DICE_FLOOR=76`).
  - Verified `1.0.12e` callbacks in `ModCallbacks`: `MC_POST_ENTITY_TAKE_DMG`, `MC_POST_PLAYER_ADD_HEARTS`, `MC_PRE_USE_PILL`, `MC_GET_SHOP_ITEM_PRICE`, `MC_POST_PICKUP_SHOP_PURCHASE`, `MC_POST_DEVIL_CALCULATE`, `MC_POST_SLOT_UPDATE`, `MC_POST_GRID_ENTITY_POOP_UPDATE`, `MC_POST_GRID_ENTITY_SPAWN`, `MC_POST_FIRE_BRIMSTONE`, `MC_POST_LASER_COLLISION`, `MC_PRE_LASER_UPDATE`, `MC_PRE_PLAYER_REVIVE`, `MC_TRIGGER_PLAYER_DEATH_POST_CHECK_REVIVES`, `MC_POST_TEAR_DEATH`.
  - Mock helpers: `MockIsaac.SpawnLaser(...)`, `MockIsaac.SpawnSlot(...)`, `MockIsaac.AddPoop(...)`, `MockIsaac.TriggerSlotUpdate(...)`, `MockIsaac.TriggerBrimstone(...)`, `MockIsaac.TriggerLaserCollision(...)`, `MockIsaac.TriggerPoopUpdate(...)`, `MockIsaac.TriggerPlayerRevive(...)`, `MockIsaac.TriggerShopPurchase(...)`, `MockIsaac.TriggerDevilCalculate(...)`, `EntityLaser.ShootAngle(...)`, `player:AddBlueFlies(...)`, `npc:AddFreeze/AddConfusion/AddSlowing/AddBurn/AddPoison/AddFear/AddCharmed(...)`, `room:DestroyGrid(idx, immediate)`.

- [ ] **Step 1: Write failing tests in `tests/test_utils.lua`**

Cover: `GetEntityKey` composite uniqueness, `IsHostileEnemy` filtering dead/friendly/non-vulnerable entities, `ClearEnemyProjectiles` removing hostile projectiles via `Remove()` while sparing `CANT_HIT_PLAYER`, `AddFlatTears` clamping at `-0.75` without slowing >30 TPS builds, `SafeSpawnTear` setting `Height = -23.75` and `FallingSpeed = 0`, `GetScreenRenderPos` subtracting `GetRenderScrollOffset()`, `IsWaterReflectPass`, and new mock helpers (`SpawnLaser`, `SpawnSlot`, `AddPoop`, `EntityFlag.FLAG_FRIENDLY == 1 << 29`, `TearVariant.SCHYTHE == 8`).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_utils.lua`
Expected: FAIL (`module 'scripts.core.utils' not found`).

- [ ] **Step 3: Implement `scripts/core/utils.lua`, extend `tests/mock_isaac.lua`, and wire `ctx.Utils` in `main.lua`**

Ensure all existing 14 test suites remain green after fixing `EntityFlag.FLAG_FRIENDLY = 1 << 29` in `tests/mock_isaac.lua`.

- [ ] **Step 4: Run full dual-profile test suite**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e --all`
- `node tools/test-runner/run_tests.js --profile repentance_plus --all`
Expected: ALL suites PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/utils.lua main.lua tests/mock_isaac.lua tests/test_utils.lua
git commit -m "feat(core): add shared utils module and Phase 2A mock parity"
```

---

### Task 2: #3 表该隐 (Cain) — *Loaded Signet / 千王指环*

**Files:**
- Create: `scripts/items/normal/03_cain.lua`
- Test: `tests/test_03_cain.lua`

**Interfaces:**
- Consumes: `ctx.Compat`, `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "cain", Init = function(mod, ctx) ... end }`, plus testable pure helpers (`LoadedSignet.GetGoldenChance(luck)`, `LoadedSignet.MapNegativePill(pillEffect)`, `LoadedSignet.GetOwnedProcFlags(player)`).

**Spec Behavior Pinned:**
1. **Double luck-proc chances & luck scaling:** In `MC_EVALUATE_CACHE(CACHE_LUCK)`, add bonus luck scaling (`+math.max(1, math.floor(math.max(0, baseLuck) * 0.5))` or clean flat `+2` luck + doubled proc math without infinite cache feedback loop). On `MC_POST_FIRE_TEAR`, iterate the player's owned luck-proc collectible table (e.g., `TOUGH_LOVE`, `SPIDER_BITE`, `COMMON_COLD`, `MOMS_CONTACT`, `FIRE_MIND`, `IRON_BAR`, `MOMS_PERFUME`, `MOMS_EYESHADOW`, `DARK_MATTER`, `EXPLOSIVO`, `HEAD_OF_THE_KEEPER`, `GHOST_PEPPER`, `HOLY_LIGHT`, `APPLE`, `OCULAR_RIFT`, `KNOCKOUT_DROPS`) and roll a doubled-probability bonus proc (base + `2x` luck scaling) to apply the corresponding tear flag/effect (`TEAR_SLOW`, `TEAR_POISON`, `TEAR_FREEZE`, `TEAR_BURN`, `TEAR_CONFUSION`, `TEAR_FEAR`, `TEAR_CHARM`, `TEAR_EXPLOSIVE`, `TEAR_GREED_COIN`, etc.).
2. **Negative pills/gambles/cards/chests turned positive + boosted jackpots:**
   - `MC_PRE_USE_PILL`: rewrite negative `PillEffect`s (`HEALTH_DOWN -> HEALTH_UP`, `RANGE_DOWN -> RANGE_UP`, `SPEED_DOWN -> SPEED_UP`, `TEARS_DOWN -> TEARS_UP`, `LUCK_DOWN -> LUCK_UP`, `BAD_TRIP -> FULL_HEALTH`, `AMNESIA -> SEE_FOREVER`, `PARALYSIS -> BALLS_OF_STEEL`, `ADDICTED -> PERCS`, `WIZARD -> POWER_PILL`, `QUESTIONMARK -> 48HOUR_ENERGY`, `BAD_GAS -> PHEROMONES`) and spawn a luck-scaled bonus pickup on positive pill use.
   - `MC_PRE_USE_CARD`: intercept negative-prone cards (`CARD_TOWER`, `CARD_HIGH_PRIESTESS`, `CARD_REVERSE_WHEEL_OF_FORTUNE`) into positive payouts (coin/key/chest jackpot) and boost jackpot drops on gamble/tarot cards.
   - `MC_POST_SLOT_UPDATE`: latch once per `GetEntityKey(slot)` + `"Prize"`/`"Death"` animation transition to drop bonus jackpot coins/pickups scaled by luck.
   - `MC_POST_PICKUP_UPDATE`: latch once per `GetEntityKey(pickup)` when a chest (`PICKUP_CHEST`, `PICKUP_LOCKEDCHEST`, `PICKUP_REDCHEST`, `PICKUP_SPIKEDCHEST`, `PICKUP_MIMICCHEST`, `PICKUP_OLDCHEST`, `PICKUP_WOODENCHEST`) opens (`SubType == 0`), spawning a luck-scaled bonus pickup and neutralizing newly spawned nearby troll bombs (`BOMB_TROLL`/`BOMB_SUPERTROLL` -> penny/nickel).
3. **Golden Signet Tears ("千王金泪"):** Chance `clamp(0.10 + math.max(0, player.Luck) * 0.04, 0.10, 0.65)` on `MC_POST_FIRE_TEAR`. Sets `TearVariant.COIN`, golden color, `CollisionDamage * 2.5`, `Scale * 1.25`, applies ALL tear flags from the player's owned luck-proc items simultaneously, tags `ApexGoldenSignet = true`, and on enemy hit (`MC_ENTITY_TAKE_DMG`) pops a coin/golden pickup (`clamp(0.15 + math.max(0, luck) * 0.02, 0.15, 0.45)`, capped at max `2` drops per `GetEntityKey(enemy)`).

- [ ] **Step 1: Write failing tests in `tests/test_03_cain.lua`**

Tests must verify: (a) negative pills rewrite to positive counterparts via `MC_PRE_USE_PILL`, (b) slot machine `"Prize"` latches strictly once per payout frame (Review Focus #4) and spawns bonus loot, (c) chest open latches once and upgrades troll bombs to coins, (d) Golden Signet tear applies `2.5x` damage, `TearVariant.COIN`, ALL owned luck-proc tear flags, and caps coin drops at 2 per enemy, (e) non-holder players are unaffected, (f) dual-profile pass.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_03_cain.lua`
Expected: FAIL (`module 'scripts.items.normal.03_cain' not found`).

- [ ] **Step 3: Implement `scripts/items/normal/03_cain.lua`**

Keep state clean, reset room latch tables on `MC_POST_NEW_ROOM` and `MC_POST_GAME_STARTED`, and ensure zero recursion on coin/pill/card hooks.

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_03_cain.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_03_cain.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/03_cain.lua tests/test_03_cain.lua
git commit -m "feat(items): implement #3 Cain Loaded Signet relic"
```

---

### Task 3: #4 表犹大 (Judas / 黑犹大) — *Thirty Pieces / 三十银币*

**Files:**
- Create: `scripts/items/normal/04_judas.lua`
- Test: `tests/test_04_judas.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "judas", Init = function(mod, ctx) ... end }`, plus pure helpers (`ThirtyPieces.GetCoinPriceForHeartPrice(origPrice)`, `ThirtyPieces.GetCritStats(betrayalDeals)`).

**Spec Behavior Pinned:**
1. **Combat Room Traitors (1–3 marked enemies):** On `MC_POST_NEW_ROOM` (uncleared room with hostile enemies), mark `1` (≤2 foes), `2` (3–5 foes), or `3` (≥6 foes) random hostile enemies keyed by `GetEntityKey(npc)`. Render subtle crimson-silver Traitor emblem above marked foes on `MC_POST_NPC_RENDER` using `Utils.GetScreenRenderPos` and skipping `Utils.IsWaterReflectPass`. On Traitor death (`MC_POST_NPC_DEATH`, deduped by `GetEntityKey`): spawn cursed silver coins (`2` pennies, or `1` nickel if boss), add `+1` floor Regicide stack (`+8%` damage multiplier for current floor), and bank `+0.12` permanent Regicide damage in `SaveManager.GetRelicData(player, "judas").permRegicideDmg`.
2. **Dual-Track Devil Room & Black Market Deals (15 / 30 coins if affordable, else hearts):** In `ROOM_DEVIL` and `ROOM_BLACK_MARKET`, snapshot each collectible pedestal's original negative heart `Price` in a room map keyed by `tostring(pickup.InitSeed)`. Map 1-heart prices (`PRICE_ONE_HEART`, `PRICE_ONE_SOUL_HEART`) to `15` coins and 2-heart/3-soul/mixed prices (`PRICE_TWO_HEARTS`, `PRICE_THREE_SOULHEARTS`, `PRICE_ONE_HEART_AND_TWO_SOULHEARTS`, `PRICE_TWO_SOUL_HEARTS`, `PRICE_ONE_HEART_AND_ONE_SOUL_HEART`) to `30` coins via `MC_GET_SHOP_ITEM_PRICE` AND live `MC_POST_PEFFECT_UPDATE` / `MC_POST_PICKUP_UPDATE` sync: if holder has `>= coinPrice` coins, set `pickup.Price = coinPrice`; as soon as holder's coins drop `< coinPrice` (e.g., after buying another deal in the same room!), immediately restore `pickup.Price = origPrice`. Never alter `PRICE_FREE` or non-heart deals.
3. **Betrayal Deal Permanent Crit & Devil Chance:** On `MC_POST_PICKUP_SHOP_PURCHASE` in `ROOM_DEVIL` or `ROOM_BLACK_MARKET` (coin OR heart payment!), increment `betrayalDeals` in `relicData`:
   - Crit chance `min(0.60, 0.10 + deals * 0.08)`, crit multiplier `min(3.0, 1.50 + deals * 0.15)` applied in `MC_ENTITY_TAKE_DMG` with `inCritDamage` recursion guard (Review Focus #1).
   - Devil chance bonus in `MC_POST_DEVIL_CALCULATE`: `min(1.0, baseChance + min(0.60, deals * 0.12))`.
4. **Black Judas (`PLAYER_BLACKJUDAS`) continuity:** Both `PLAYER_JUDAS` and `PLAYER_BLACKJUDAS` share `"judas"` `relicData` across form change and Save & Continue (Review Focus #5).

- [ ] **Step 1: Write failing tests in `tests/test_04_judas.lua`**

Tests must verify: (a) 1–3 Traitors marked on entering uncleared room, killing drops silver coins and banks both temporary + permanent damage (deduped against duplicate death events), (b) dual-track Devil/Black Market pricing: 1-heart -> 15c and 2-heart -> 30c when affordable, AND **Review Focus #2**: buying the first 15c deal drops coins from 20 to 5, immediately reverting the second Devil pedestal back to its original `-2` heart price, (c) `MC_POST_PICKUP_SHOP_PURCHASE` increments `betrayalDeals`, increases crit multiplier without recursion (**Review Focus #1**), and boosts `MC_POST_DEVIL_CALCULATE`, (d) `PLAYER_JUDAS -> PLAYER_BLACKJUDAS` + Save/Continue preserves `betrayalDeals` and `permRegicideDmg` (**Review Focus #5**).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_04_judas.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/04_judas.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_04_judas.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_04_judas.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/04_judas.lua tests/test_04_judas.lua
git commit -m "feat(items): implement #4 Judas Thirty Pieces relic"
```

---

### Task 4: #5 表小蓝人 (???) — *Crown of Asphyxia / 窒息王冠*

**Files:**
- Create: `scripts/items/normal/05_bluebaby.lua`
- Test: `tests/test_05_bluebaby.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "bluebaby", Init = function(mod, ctx) ... end }`, plus pure helpers (`CrownOfAsphyxia.GetSoulHeartCount(player)`, `CrownOfAsphyxia.GetFrostSplitChance(soulCount)`).

**Spec Behavior Pinned:**
1. **Poop Spawn & Destroy → Spectral Asphyxia Zone + 2 Empowered Blue Flies:** Track room `GRID_POOP` states by grid index (`MC_POST_NEW_ROOM` baseline snapshot; `MC_POST_GRID_ENTITY_SPAWN`, `MC_POST_GRID_ENTITY_POOP_UPDATE`, and `MC_POST_UPDATE` scan). Latch each grid index's `"spawned"` (mid-room creations, not initial room entry baseline) and `"destroyed"` (`State >= 1000` transition) strictly once (Review Focus #4). On either event: spawn a Spectral Asphyxia Zone at poop world position (duration `150` frames, radius `78`, ticking every `15` frames for `player.Damage * 0.45` damage + `AddSlowing` with recursion guard) and call `player:AddBlueFlies(2, pos, nil)`.
2. **Every 3 Poops Destroyed → Half Soul Heart or Eternal Fly Guardian:** Persist `poopsDestroyed` in `relicData`. On `poopsDestroyed % 3 == 0`: if `player:GetSoulHearts() < 16` and RNG `< 0.60` (or Eternal Guardians already at max `6`), spawn `HEART_HALF_SOUL` at safe free position; otherwise summon an **Eternal Blue Fly Guardian** (persisted count `eternalGuardians` capped at `6`, orbiting player in `MC_POST_PEFFECT_UPDATE`, blocking nearby enemy projectiles via `proj:Remove()` and dealing `player.Damage * 2.5` contact damage on `20`-frame cooldown, rendered with `Utils.GetScreenRenderPos` skipping `RENDER_WATER_REFLECT`).
3. **Soul Heart Scaling — Piercing & Frost-Split for Tears & Blue Flies:** `soulCount = math.floor(player:GetSoulHearts() / 2)`. `MC_EVALUATE_CACHE`: add `TEAR_PIERCING` when `soulCount >= 1`, plus `+0.25 * math.min(12, soulCount)` damage. Player tears (non-shard) hitting enemies have `min(0.60, soulCount * 0.08)` chance to spawn 2 airborne frost shards via `Utils.SafeSpawnTear` (`TEAR_FREEZE | TEAR_PIERCING`, `0.55 * player.Damage`, tagged `ApexFrostShard = true` — NEVER re-splits, Review Focus #1). Player `BLUE_FLY` hits gain `+12% * math.min(12, soulCount)` bonus damage (recursion-guarded) and `min(0.50, soulCount * 0.06)` frost-shard burst chance.

- [ ] **Step 1: Write failing tests in `tests/test_05_bluebaby.lua`**

Tests must verify: (a) spawning a poop mid-room AND destroying a poop each trigger Asphyxia Zone + 2 blue flies strictly once per transition (**Review Focus #4**), (b) Asphyxia Zone damages & slows enemies in radius without hurting player or recursing, (c) every 3rd destroyed poop yields half soul heart or Eternal Blue Fly Guardian (respecting max 6 cap), (d) soul hearts grant `TEAR_PIERCING`, damage scaling, blue-fly damage amplification, and airborne frost shards (`Height == -23.75`) that NEVER infinitely re-split (**Review Focus #1**).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_05_bluebaby.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/05_bluebaby.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_05_bluebaby.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_05_bluebaby.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/05_bluebaby.lua tests/test_05_bluebaby.lua
git commit -m "feat(items): implement #5 Blue Baby Crown of Asphyxia relic"
```

---

### Task 5: #6 表夏娃 (Eve) — *Core of the Forbidden / 禁果之核*

**Files:**
- Create: `scripts/items/normal/06_eve.lua`
- Test: `tests/test_06_eve.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "eve", Init = function(mod, ctx) ... end }`, plus pure helpers (`CoreOfTheForbidden.IsVoluntaryRedHeartSpend(flags, roomType)`).

**Spec Behavior Pinned:**
1. **Voluntary Half-Red-Heart Spend → Floor-Persistent Crimson Raven:** Detect voluntary red-heart expenditure: (a) `MC_ENTITY_TAKE_DMG` on holder with `DAMAGE_RED_HEARTS`, `DAMAGE_IV_BAG`, `DAMAGE_DEVIL`, `DAMAGE_CURSED_DOOR`, or (`DAMAGE_SPIKES` inside `ROOM_SACRIFICE`), excluding `DAMAGE_FAKE`, OR (b) `MC_POST_PLAYER_ADD_HEARTS` reducing red hearts during Razor Blade / Devil Deal / Blood Bank (deduped within same frame so one spend doesn't double-count!). Each half red heart spent (`amount` half-hearts) spawns that many **Crimson Ravens** (floor-persistent count `floorRavens` in `relicData`, capped at `12`, reset to `0` on `MC_POST_NEW_LEVEL`). Normal combat hits from enemies do NOT spawn ravens!
2. **Crimson Raven Autonomous Combat + Fire Rate Scaling:** Each active Crimson Raven autonomously hunts the nearest hostile enemy in `MC_POST_PEFFECT_UPDATE`, dealing `0.60 * player.Damage` every `18` frames (`inRavenDamage` recursion guard, Review Focus #1) and smoothly orbiting Eve when clear; rendered on `MC_POST_RENDER` with `Utils.GetScreenRenderPos` skipping `RENDER_WATER_REFLECT`. In `MC_EVALUATE_CACHE(CACHE_FIREDELAY)`, add `+0.25 * floorRavens` flat TPS via `Utils.AddFlatTears`.
3. **≥5 Ravens Blood Scythe Transformation:** When `floorRavens >= 5`: grant `TEAR_PIERCING` in `CACHE_TEARFLAG`; on `MC_POST_FIRE_TEAR`, convert fired tears into **Blood Scythes** (`TearVariant.SCHYTHE`, crimson tint, `Scale * 1.2`, `CollisionDamage * 1.25`, `TEAR_PIERCING`).
4. **Every 12 Kills Refunds Half Red Heart:** On hostile enemy death (`MC_POST_NPC_DEATH`, deduped by `GetEntityKey`), increment persisted `killCounter`; every 12 kills subtract 12 and heal `1` half red heart (`player:AddHearts(1)` if `GetHearts() < GetEffectiveMaxHearts()`, else spawn `HEART_HALF` at feet).

- [ ] **Step 1: Write failing tests in `tests/test_06_eve.lua`**

Tests must verify: (a) Razor Blade / IV Bag / Devil / Sacrifice spend spawns 1 Crimson Raven per half-heart (capped at 12), while regular enemy damage does NOT spawn ravens, (b) ravens persist across rooms, reset on `MC_POST_NEW_LEVEL`, boost TPS via `AddFlatTears`, and attack hostile enemies for `0.60 * player.Damage` without recursion (**Review Focus #1**), (c) at 5+ ravens tears become `TearVariant.SCHYTHE` with `TEAR_PIERCING` and `1.25x` damage, (d) 12 hostile kills refund half a red heart (or drop `HEART_HALF` when full).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_06_eve.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/06_eve.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_06_eve.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_06_eve.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/06_eve.lua tests/test_06_eve.lua
git commit -m "feat(items): implement #6 Eve Core of the Forbidden relic"
```

---

### Task 6: #7 表参孙 (Samson) — *Pillars of Gaza / 锁链断柱*

**Files:**
- Create: `scripts/items/normal/07_samson.lua`
- Test: `tests/test_07_samson.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "samson", Init = function(mod, ctx) ... end }`, plus pure helpers (`PillarsOfGaza.GetMaxRage(player)`, `PillarsOfGaza.IsBreakableGrid(gridType)`).

**Spec Behavior Pinned:**
1. **Damage Taken → Room-Wide Pillar Shockwave:** On real damage to holder (`MC_ENTITY_TAKE_DMG`, ignoring `DAMAGE_FAKE`), fire once per hit:
   - Clear all hostile `ENTITY_PROJECTILE` in room via `Utils.ClearEnemyProjectiles(player.Position, 9999)` (`proj:Remove()`).
   - Destroy breakable grid obstacles (`GRID_ROCK`, `GRID_ROCKB`, `GRID_ROCKT`, `GRID_ROCK_ALT`, `GRID_ROCK_ALT2`, `GRID_ROCK_SS`, `GRID_ROCK_GOLD`, `GRID_ROCK_SPIKED`, `GRID_POOP`, `GRID_TNT` — never walls/doors/pits/trapdoors!) within radius `260` via `room:DestroyGrid(idx, true)`.
   - Deal `player.Damage * 2.5 + 15` shockwave damage to all hostile enemies in room (`inShockwave` recursion guard, Review Focus #1) and apply `75`-frame stun (`AddFreeze` for regular enemies; `AddSlowing` + `AddConfusion` for bosses so boss AI doesn't freeze-lock!).
   - Increment floor `rageStacks` up to `GetMaxRage(player)` (`10` if player has `COLLECTIBLE_BIRTHRIGHT`, else `6`).
2. **Bloody Lust Stacks → Splitting Stone-Shard Tears:** Effective rage = `math.min(maxRage, math.max(rageStacks, bloodyLustEffectNum))`. On enemy hit by player's non-shard tear, roll `min(0.85, rage * 0.14)` to split into 2 airborne stone shards (`Utils.SafeSpawnTear` with `TearVariant.STONE`, `0.50 * player.Damage`, tagged `ApexStoneShard = true`, never re-splitting — Review Focus #1).
3. **Full Rage Room Entry → +50% Vulnerability (Armor Break):** Entering an uncleared combat room (`MC_POST_NEW_ROOM`) at `effectiveRage >= maxRage` stamps every hostile enemy in the room as Armor-Broken (`armorBroken[GetEntityKey(npc)] = true`). In `MC_ENTITY_TAKE_DMG`, incoming damage to Armor-Broken enemies is amplified by `1.5x` (`return nil` after applying `+0.5x` extra damage under `inVulnBonus` guard, or returning modified damage safely without recursing!).
4. **New Floor Permanent Damage Compound:** On `MC_POST_NEW_LEVEL`, convert half of `rageStacks` into permanent base damage (`permRageDmg = permRageDmg + rageStacks * 0.35`), reset `rageStacks = 0`, and re-evaluate `CACHE_DAMAGE`.

- [ ] **Step 1: Write failing tests in `tests/test_07_samson.lua`**

Tests must verify: (a) taking damage triggers Pillar Shockwave: deletes enemy projectiles via `Remove()`, destroys nearby rocks/poops while sparing walls/doors/pits, damages & stuns enemies without recursion (**Review Focus #1**), (b) Bloody Lust rage spawns airborne `TearVariant.STONE` shards (`Height == -23.75`) that never re-split, (c) entering a room at full rage (6 normal, 10 with Birthright) applies `+50%` vulnerability to all enemies, (d) `MC_POST_NEW_LEVEL` banks half of rage (`rageStacks * 0.35`) into permanent `CACHE_DAMAGE` and resets floor rage.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_07_samson.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/07_samson.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_07_samson.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_07_samson.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/07_samson.lua tests/test_07_samson.lua
git commit -m "feat(items): implement #7 Samson Pillars of Gaza relic"
```

---

### Task 7: #8 表阿撒泻勒 (Azazel) — *Wings of Gehenna / 炼狱折翼*

**Files:**
- Create: `scripts/items/normal/08_azazel.lua`
- Test: `tests/test_08_azazel.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "azazel", Init = function(mod, ctx) ... end }`, plus pure helpers (`WingsOfGehenna.GetMarkedCount()`).

**Spec Behavior Pinned:**
1. **Active Brimstone Dash Momentum + Close-Range Bullet-Burning Aura:** Detect active Brimstone firing via `MC_POST_FIRE_BRIMSTONE` (ignoring chain beams tagged `ApexGehennaChain = true`) plus scanning player-owned non-chain Brimstone lasers (`LaserVariant.THICK_RED`, `THIN_RED`, `GIANT_RED`, `THICKER_RED`, `BRIM_TECH`) in `MC_POST_PEFFECT_UPDATE`. While firing:
   - Apply demonic wing dash momentum (`+0.35` temporary speed bonus via `CACHE_SPEED` + subtle velocity dash burst along movement vector on beam start).
   - Burn & delete hostile projectiles within radius `85` (`Utils.ClearEnemyProjectiles(player.Position, 85)`) and apply `AddBurn` to hostile enemies within radius `75`.
2. **Brimstone Hits Apply Infernal Mark (`炼狱烙印`):** On `MC_POST_LASER_COLLISION` (non-chain laser owned by holder) AND `MC_ENTITY_TAKE_DMG` (`flags & DAMAGE_LASER ~= 0`, when not inside chain detonation): mark hostile enemy in room table `markedEnemies[GetEntityKey(npc)]` (`expiresFrame = frame + 300`). Render ember rune marker above marked foes on `MC_POST_NPC_RENDER` using `Utils.GetScreenRenderPos` skipping `RENDER_WATER_REFLECT`.
3. **Brimstone Release → Synchronized Room-Wide Cross-Brimstone Chain Detonation:** Detect `wasFiring == true` → `isFiring == false` transition (latched with `15`-frame cooldown, Review Focus #4). Snapshot & clear all marked enemies FIRST (preventing infinite chain loops, Review Focus #1), then for each live marked enemy:
   - Fire 4 cardinal cross-room Brimstone beams (`0°, 90°, 180°, 270°`) via `EntityLaser.ShootAngle(LaserVariant.THICK_RED, enemy.Position, angle, 12, Vector.Zero, player)`, tagging every spawned laser with `ApexGehennaChain = true` and `CollisionDamage = player.Damage * 1.15`.
   - Deal `player.Damage * 1.5` core blast damage (under `inDetonation` guard) and clear enemy bullets within radius `70`.

- [ ] **Step 1: Write failing tests in `tests/test_08_azazel.lua`**

Tests must verify: (a) firing Brimstone activates dash speed boost and bullet-burning aura (deleting projectiles within `85` while sparing distant bullets), (b) Brimstone hits stamp Infernal Marks on enemies, (c) releasing Brimstone detonates all marked enemies ONCE (**Review Focus #4**), spawns 4 cardinal `ApexGehennaChain` Brimstone beams per marked enemy, clears marks before firing so chain beams NEVER re-mark or re-detonate (**Review Focus #1**), (d) non-holder Azazel/other players are unaffected.

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_08_azazel.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/08_azazel.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_08_azazel.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_08_azazel.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/08_azazel.lua tests/test_08_azazel.lua
git commit -m "feat(items): implement #8 Azazel Wings of Gehenna relic"
```

---

### Task 8: #9 表拉撒路 (Lazarus / 复活形态) — *Shroud of Rebirth / 裹尸布契约*

**Files:**
- Create: `scripts/items/normal/09_lazarus.lua`
- Test: `tests/test_09_lazarus.lua`

**Interfaces:**
- Consumes: `ctx.Registry`, `ctx.SaveManager`, `ctx.Utils`
- Produces: `{ Key = "lazarus", Init = function(mod, ctx) ... end }`, plus pure helpers (`ShroudOfRebirth.PickHighestStat(snapshot)`, `ShroudOfRebirth.GetEffectiveTotalHp(player)`).

**Spec Behavior Pinned:**
1. **Pre-Death Snapshot & Revival Engine:** Record per-player `lastSnapshot = { maxHearts, damage, tps, speed, range, luck }` in `MC_POST_PEFFECT_UPDATE`. On `MC_POST_PLAYER_REVIVE` (plus fallback detection when `PLAYER_LAZARUS -> PLAYER_LAZARUS2` occurs without explicit callback, deduped per `frameCount` so a revival NEVER double-fires — Review Focus #3):
   - **Restore sacrificed red heart container:** If `player:GetMaxHearts() < lastSnapshot.maxHearts`, call `player:AddMaxHearts(2, true)` and `player:AddHearts(2)` (strictly capped to restoring 1 lost container per revival, never duplicating containers!).
   - **Purifying Death Ring:** Clear enemy projectiles within radius `220` via `Utils.ClearEnemyProjectiles`, deal `player.Damage * 3.5 + 25` AoE damage to hostile enemies within `220` (`inDeathRing` recursion guard, Review Focus #1), play `SOUND_SUPERHOLY`.
   - **Permanent Highest-Stat Absorption:** Pick dominant stat from `lastSnapshot` via normalized ratios (`damage / 3.5`, `tps / 2.73`, `speed / 1.0`, `range / 6.5`, `luck / 2.0`) and increment persisted `rebirthBonuses[stat]` in `SaveManager.GetRelicData(player, "lazarus")` (`damage: +0.15x`, `tps: +0.75`, `speed: +0.20`, `range: +1.5`, `luck: +2.0`), applied in `MC_EVALUATE_CACHE`.
2. **Per-Floor Non-Lethal "Undying Shroud Shield" (`不死裹尸护盾`):** Persist `shroudShieldReady` in `relicData` (`true` on first pickup and reset to `true` on every `MC_POST_NEW_LEVEL`). In `MC_PRE_PLAYER_TAKE_DMG`:
   - Skip if `flags & DAMAGE_FAKE ~= 0`, or player has active Holy Mantle (`GetCollectibleEffectNum(COLLECTIBLE_HOLY_MANTLE) > 0`), or `amount < GetEffectiveTotalHp(player)` (non-lethal!) — Review Focus #3.
   - If hit IS lethal and `shroudShieldReady == true`: consume `shroudShieldReady = false`, grant `90` frames invincibility (`SetMinDamageCooldown(90)`), ensure survival HP (`AddHearts(2)` if `GetMaxHearts() > 0` else `AddSoulHearts(2)`), trigger **Purifying Death Ring** + **Permanent Highest-Stat Absorption**, and `return false` to cancel death!
3. **Dual-form continuity (`PLAYER_LAZARUS ↔ PLAYER_LAZARUS2`):** Persisted `rebirthBonuses` and `shroudShieldReady` remain intact across revival form swap and Save & Continue JSON round-trip (Review Focus #5).

- [ ] **Step 1: Write failing tests in `tests/test_09_lazarus.lua`**

Tests must verify: (a) non-lethal damage and Holy Mantle-blocked lethal damage do NOT consume Shroud Shield (**Review Focus #3**), (b) lethal hit with Shroud Shield active returns `false`, grants survival HP + invincibility, triggers Purifying Death Ring (clearing bullets + damaging enemies without recursion, **Review Focus #1**), and permanently absorbs highest stat, (c) Shroud Shield refreshes on `MC_POST_NEW_LEVEL`, (d) native Lazarus revival (`PLAYER_LAZARUS -> PLAYER_LAZARUS2` with `-2` `MaxHearts`) immediately restores the lost container once (not twice on subsequent frames, **Review Focus #3**), triggers Purifying Death Ring + stat absorption, and persists across Save & Continue (**Review Focus #5**).

- [ ] **Step 2: Run test to verify it fails**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_09_lazarus.lua`
Expected: FAIL.

- [ ] **Step 3: Implement `scripts/items/normal/09_lazarus.lua`**

- [ ] **Step 4: Run dual-profile tests**

Run:
- `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_09_lazarus.lua`
- `node tools/test-runner/run_tests.js --profile repentance_plus tests/test_09_lazarus.lua`
Expected: PASS on both profiles.

- [ ] **Step 5: Commit**

```bash
git add scripts/items/normal/09_lazarus.lua tests/test_09_lazarus.lua
git commit -m "feat(items): implement #9 Lazarus Shroud of Rebirth relic"
```

---

### Task 9: Wiring, Phase 2A E2E Regression, Release Build (`v0.2.0`), & Local Game Redeploy

**Files:**
- Modify: `main.lua` (register `03_cain`..`09_lazarus` in `ITEM_MODULES`; bump `VERSION = "0.2.0"`)
- Modify: `metadata.xml` (`<version>0.2.0</version>`)
- Modify: `tools/validate_mod.py` (expect `version = "0.2.0"`)
- Modify: `build.ps1` (output `ApexRelics-v0.2.0-phase2a.zip`; add `scripts/core/utils.lua` + `scripts/items/normal/03_cain.lua`..`09_lazarus.lua` to `$RequiredEntries` → `72` verified entries)
- Create: `tests/test_e2e_phase2a.lua`
- Modify: `DEVLOG.md` (single consolidated entry after all verifications pass)

**Interfaces:**
- Consumes: All 13 active relic modules (6 Phase 1 + 7 Phase 2A), `main.lua`, `build.ps1`, `tools/validate_mod.py`
- Produces: Verified release archive `d:\gemini\mods\binding-of-isaac\archives\ApexRelics-v0.2.0-phase2a.zip` (72 POSIX entries, 0 forbidden) cleanly deployed to `D:\steam\steamapps\common\The Binding of Isaac Rebirth\mods\ApexRelics\`.

- [ ] **Step 1: Write failing E2E test in `tests/test_e2e_phase2a.lua`**

Verify: (a) `main.lua` boots cleanly with all 13 relic modules registered (`isaac`, `magdalene`, `cain`, `judas`, `bluebaby`, `eve`, `samson`, `azazel`, `lazarus`, `lost`, `t_isaac`, `t_cain`, `t_lost`) on both `1.0.12e` and `repentance_plus`, (b) all 7 new Phase 2A characters resolve valid `itemId > 0`, EID CN/EN entries, and cross-character isolation guards, (c) Save & Continue JSON round-trip preserves Phase 2A `relicData` across `SaveManager` reload with zero userdata errors.

- [ ] **Step 2: Run test to verify it fails before `main.lua` wiring**

Run: `node tools/test-runner/run_tests.js --profile 1.0.12e tests/test_e2e_phase2a.lua`
Expected: FAIL (7 new modules not yet wired in `main.lua`).

- [ ] **Step 3: Wire `main.lua`, bump metadata/validator/build script to `0.2.0`**

- [ ] **Step 4: Run complete verification suite**

Run all 4 commands and confirm ALL exit 0:
- `py -3 tools/validate_mod.py`
- `node tools/test-runner/run_tests.js --profile 1.0.12e --all`
- `node tools/test-runner/run_tests.js --profile repentance_plus --all`
- `powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1`

Expected: All 23 test suites pass on both profiles (0 failures), `validate_mod.py` passes, and `build.ps1` emits `ApexRelics-v0.2.0-phase2a.zip` with 72/72 required POSIX entries and 0 forbidden entries.

- [ ] **Step 5: Update `DEVLOG.md`, commit, and redeploy `v0.2.0` to local Isaac `mods/ApexRelics`**

Append 1 concise `<= 5`-line entry to `DEVLOG.md` after verification passes, commit cleanly, and extract `ApexRelics-v0.2.0-phase2a.zip` cleanly into `D:\steam\steamapps\common\The Binding of Isaac Rebirth\mods\ApexRelics\` (checking `isaac-ng.exe` is not running first).
