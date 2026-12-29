# Apex Relics Phase 3A (Tainted Characters #19, #21–#26) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:executing-plans` (inline execution in this session with strict per-task RED→GREEN TDD, then one fresh independent whole-branch Final Reviewer + targeted Re-Reviewer if fixes are needed).

**Goal:** Extend shared geometry/combat helpers (`scripts/core/utils.lua`) and dual-profile REPENTOGON mocks (`tests/mock_isaac.lua`), implement the first batch of 7 Phase 3 Tainted-character Quality 5 relics (**#19 T. Magdalene, #21 T. Judas, #22 T. ???, #23 T. Eve, #24 T. Samson, #25 T. Azazel, #26 T. Lazarus**), wire all 27/34 modules in `main.lua`, add `tests/test_e2e_phase3a.lua`, and bump release artifacts (`metadata.xml`, `tools/validate_mod.py`, `build.ps1`, `tests/test_main_bootstrap.lua`) to `v0.4.0`.

**Architecture:** Add `Utils.PointToSegmentDistance` to `scripts/core/utils.lua` and verified Repentance / REPENTOGON `1.0.12e` enums & mock APIs (`PoopSpellType`, `EntityPoopVariant`, `GridPoopVariant`, `NullItemID`, `DamageFlag.DAMAGE_SPAWN_TEMP_HEART`, `EntityFlag.FLAG_BRIMSTONE_MARKED`, `TearFlags.TEAR_BACKSTAB`, `AddPoopMana`/`GetPoopSpell`, `HasNullEffect`/`AddNullEffect`, `SetFlippedForm`, `TriggerPlayerCollision`, `TriggerFamiliarCollision`, `SpawnEffect`, `SpawnEntityPoop`) to `tests/mock_isaac.lua`. Implement each Tainted character as a self-contained module (`scripts/items/tainted/19_t_magdalene.lua` .. `26_t_lazarus.lua`) adhering to `{ Key, Init(mod, ctx) }`, JSON-only `SaveManager` persistence, warm-Continue `MC_PRE_GAME_EXIT` state resets, and `1.0.12e` ↔ `Repentance+` feature parity.

**Tech Stack:** Lua 5.3, REPENTOGON (`1.0.12e` & Repentance+), XML, Node.js + `fengari` (`tools/test-runner/run_tests.js`), Python 3 (`tools/validate_mod.py`), PowerShell (`build.ps1`).

**Spec:** `docs/superpowers/specs/2026-12-27-apex-relics-design.md` (§4 & §5.2)

## Global Constraints

- **Dual-version parity:** Every task MUST pass BOTH `node tools/test-runner/run_tests.js --profile 1.0.12e --all` AND `node tools/test-runner/run_tests.js --profile repentance_plus --all`. Never require `v1.1.0+` callbacks without `Compat.HasCallback(...)` fallback.
- **Engine & fengari invariants (`v1.7.9b.J835` + REPENTOGON `1.0.12e`):**
  - Never write literal bit-shifts `>= 31` in Lua source; always reference enums (`EntityFlag.FLAG_BRIMSTONE_MARKED`, `EntityFlag.FLAG_BLEED_OUT`, `DamageFlag.DAMAGE_SPAWN_TEMP_HEART`, `TearFlags.TEAR_BACKSTAB`).
  - Never persist userdata (`Entity*`, `BitSet128` `TearFlags`, `Vector`) into `SaveManager`; key JSON maps with `tostring(...)`; track live entities via `Utils.GetEntityKey(entity)` + `Exists()`.
  - Modify enemy damage in `MC_ENTITY_TAKE_DMG` via native `{ Damage = ... }` return table (never cancel + re-call `TakeDamage`).
  - `EntityLaser.ShootAngle(..., player)` MUST immediately set `beam.DisableFollowParent = true` when anchored at an enemy/world point, and check `extraSource` on `DAMAGE_LASER`.
  - Spawned airborne tears MUST set `Height = -23.75` and `FallingSpeed = 0` (`Utils.SafeSpawnTear`); projectile deletion MUST use `proj:Remove()`; custom overlays MUST use `Utils.GetScreenRenderPos(room, pos, renderOffset)` and skip `Utils.IsWaterReflectPass(room)`.
  - Warm Continue & startup order (`MC_POST_NEW_ROOM -> MC_POST_NEW_LEVEL -> MC_POST_GAME_STARTED`): reset `gameStarted = false` in `MC_PRE_GAME_EXIT`, never blindly wipe room baselines on Continue, and reconcile cached deltas in `MC_POST_PEFFECT_UPDATE`.
  - Clean callback teardown when `Init(mod, ctx)` is called repeatedly in tests; skip creating empty `SaveManager` sub-tables on non-holders.

## Review Focus

1. **#21 T. Judas Dark Arts active slot, timed charge refund & shadow contagion bounds** — Dark Arts lives in `ActiveSlot.SLOT_POCKET (2)` (or any active slot holding `COLLECTIBLE_DARK_ARTS = 705`) and uses timed charges (`MaxCharges = 180`), NOT 6-room charges; incremental charge refund MUST read real `GetMaxCharge(slot)` / `ItemConfig` max charge, cap total refund at 100% per dash, never overcharge or double-refund, cancel pending shadow echoes on room change, and cap contagious shadow blasts (depth `<= 2`, visited set) against infinite loops.
2. **#22 T. ??? poop spells, entity/grid/creep classification & reaction anti-recursion** — Must unify `EntityType.ENTITY_POOP (245)` (`EntityPoopVariant`), `GridEntityType.GRID_POOP (14)` (`GridPoopVariant`), poop creep/fart/hallowed effects (`EffectVariant.CREEP_LIQUID_POOP = 195`, `CREEP_SLIPPERY_BROWN = 94`, `HALLOWED_GROUND = 112`, `FART = 34`), and `PoopSpellType` queue transitions; Fire+Poison Magma Burst MUST NEVER self-damage the player; every reaction-spawned effect/creep/tear MUST be tagged `ApexReactionVfx = true` + re-entrancy guarded (`inElementalReaction`) + throttled so reactions can NEVER trigger themselves or infinite-loop.
3. **#23 T. Eve `BLOOD_BABY` armor, Sumptorium overdrive & Royal Guard lifecycle** — Sumptorium (`COLLECTIBLE_SUMPTORIUM = 713`) recall MUST snapshot owned `FamiliarVariant.BLOOD_BABY (238)` count before clots disappear, cap overdrive scaling and tear-split recursion (`ApexCrimsonSplit = true`), persist `pendingRoyalGuards` & `savedRoyalCount` in JSON-only `SaveManager` across rooms and Save & Continue, and prevent armor projectile blocking from hurting clots or mutating non-owner familiars.
4. **#24 T. Samson Berserk state, Jawbone swing/throw detection (`MC_POST_KNIFE_UPDATE`) & poise shield safety** — Because `MC_POST_FIRE_BONE_CLUB` does not fire on every swing/throw, Jawbone (`KnifeVariant.DONKEY_JAWBONE / BERSERK_CLUB = 3`) swings and throws MUST be edge-detected in `MC_POST_KNIFE_UPDATE` (`GetIsSwinging()` / `IsFlying()`) + `MC_POST_KNIFE_INIT` (`CLUB_HITBOX = 4` / `PROJECTILE = 1`) with debounce; poise shield (`MC_PRE_PLAYER_TAKE_DMG`) MUST ignore `DAMAGE_FAKE`, `IsInvincible()`, and `GetDamageCooldown() > 0`; Berserk end MUST convert kills once into persisted permanent stats without double-counting across rooms or Save & Continue.
5. **#25 T. Azazel dual-version Hemoptysis/Brimstone refraction & #26 T. Lazarus non-recursive Flip projection + warm Continue** — For #25, curse detection MUST work identically on `1.0.12e` and `Rep+` via native `EntityFlag.FLAG_BRIMSTONE_MARKED` (+ `COLLECTIBLE_HEMOPTYSIS` + mist/fork tracking), forked beams MUST set `DisableFollowParent = true`, tag `ApexHemoptysisFork = true`, check `extraSource`, and throttle per-target so beams NEVER recursively refract; for #26, 35% inactive-form projection MUST snapshot pre-bonus stats without calling `otherForm:EvaluateItems()` inside `MC_EVALUATE_CACHE` (zero cache ping-pong), NEVER persist `BitSet128` `TearFlags` userdata to JSON, charge `COLLECTIBLE_FLIP` in `ActiveSlot.SLOT_POCKET` without overcharging, and reset `gameStarted` on `MC_PRE_GAME_EXIT` for warm Continue safety.

---

### Task 1: Shared Geometry Helper (`scripts/core/utils.lua`) & Phase 3A Dual-Runtime Mock Parity (`tests/mock_isaac.lua`)

**Files:**
- Modify: `scripts/core/utils.lua` (add `Utils.PointToSegmentDistance(p, a, b)`)
- Modify: `tests/mock_isaac.lua` (add verified Repentance / REPENTOGON `1.0.12e` Phase 3A enums, callbacks, and mock helpers)
- Modify: `tests/test_utils.lua` (unit tests for `Utils.PointToSegmentDistance` and Phase 3A mock helpers)

**Interfaces:**
- Produces (`scripts/core/utils.lua`): `Utils.PointToSegmentDistance(p, a, b) -> number`
- Produces (`tests/mock_isaac.lua`):
  - Verified enums: `EntityType.ENTITY_POOP = 245`, `EntityPoopVariant`, `GridPoopVariant`, `PoopSpellType`, `NullItemID` (`ID_BERSERK_SAMSON = 103`, `ID_DARK_ARTS = 111`, `ID_HEMOPTYSIS = 117`, `ID_HEMOPTYSIS_BOOST = 127`), `CollectibleType.COLLECTIBLE_BERSERK = 704`, `CollectibleType.COLLECTIBLE_HEMOPTYSIS = 726`, `KnifeVariant.DONKEY_JAWBONE = 3`, `DamageFlag.DAMAGE_SPAWN_TEMP_HEART = 1 << 29`, `EntityFlag.FLAG_BRIMSTONE_MARKED`, `TearFlags.TEAR_BACKSTAB`, `EffectVariant` (`FART`, `PLAYER_CREEP_RED/GREEN/HOLYWATER`, `CREEP_SLIPPERY_BROWN`, `CREEP_LIQUID_POOP`, `HALLOWED_GROUND`, `SMOKE_CLOUD`, `FIRE_WAVE`, `CLEAVER_SLASH`, etc.), `SoundEffect` (`SOUND_DEATH_BURST_LARGE`, `SOUND_FART`, `SOUND_MEAT_IMPACTS`, `SOUND_HEARTIN`, `SOUND_SWORD_SPIN`, `SOUND_LAZARUS_FLIP_DEAD/ALIVE`, `SOUND_BERSERK_START/END`, `SOUND_POOPITEM_THROW`, etc.).
  - Callbacks: `MC_POST_LASER_INIT = 47`, `MC_POST_LASER_UPDATE = 48`, `MC_PRE_KNIFE_COLLISION = 53`, `MC_POST_PLAYER_COLLISION = 1231`, `MC_POST_FAMILIAR_COLLISION = 1235`.
  - Player/Entity mock helpers: `SetFlippedForm`, `GetAimDirection`, `GetPoopMana`/`AddPoopMana`/`GetPoopSpell`/`SetPoopSpell`, `GetEffects():HasNullEffect/AddNullEffect/RemoveNullEffect/GetNullEffectNum`, `MockIsaac.SpawnEffect`, `MockIsaac.SpawnEntityPoop`, `MockIsaac.TriggerPlayerCollision`, `MockIsaac.TriggerFamiliarUpdate`, `MockIsaac.TriggerFamiliarCollision`, `MockIsaac.TriggerLaserInit`, `MockIsaac.TriggerLaserUpdate`, and `EntityNPC:TakeDamage` optional 5th `extraSource` forwarding.

- [ ] **Step 1 (RED):** Add failing tests in `tests/test_utils.lua` verifying `Utils.PointToSegmentDistance` and all new mock enums/methods.
- [ ] **Step 2 (GREEN):** Implement `Utils.PointToSegmentDistance` and extend `tests/mock_isaac.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite (`1.0.12e` + `repentance_plus`) and commit.

---

### Task 2: #19 里抹大拉 (T. Magdalene) — *Ardour's Embrace / 炽爱抱拥*

**Files:**
- Create: `scripts/items/tainted/19_t_magdalene.lua`
- Create: `tests/test_19_t_magdalene.lua`

**Spec Behavior Pinned:**
1. **Total Red-Heart Hug Scaling:** On hug melee damage (`MC_ENTITY_TAKE_DMG` where `source.Entity` is holder player and (`DAMAGE_SPAWN_TEMP_HEART` or non-laser/non-explosion/non-fire/non-poison close melee within extended hug reach), guarded by `not inShockwave`), multiply damage via native `{ Damage = amount * mult }` where `mult = 1.0 + math.min(2.5, (totalRedHalfHearts / 2.0) * 0.25)`.
2. **Extended I-Frames & Heartbreak Shockwave:** On hug impact (from `MC_ENTITY_TAKE_DMG` hug OR `MC_PRE_PLAYER_COLLISION` vs hostile enemy, `18`-frame cooldown per slot): extend i-frames via `SetMinDamageCooldown(45)` and unleash a Heartbreak Shockwave (`radius = 75 + min(10, decayingHalfHearts) * 10`, clearing enemy bullets in `radius * 0.85` and dealing `player.Damage * (1.2 + decayingHalfHearts * 0.12)` AoE damage under `inShockwave` guard).
3. **Decaying Hearts Speed & Reach Scaling:** `permanentHalfHearts = HasCollectible(COLLECTIBLE_BIRTHRIGHT) and 6 or 4`; `decayingHalfHearts = max(0, GetHearts() - permanentHalfHearts)`. Sync `CACHE_SPEED` (`+0.04` per decaying half-heart, max `+0.40`, clamped `<= 2.0`) only when `decayingHalfHearts` changes.
4. **Boss / High-HP Enemy Heart Shake (`Boss 震心`):** Track holder-attributed damage in `MC_POST_ENTITY_TAKE_DMG` against bosses (`IsBoss()`) or high-HP enemies (`MaxHitPoints >= 60`). Every threshold chunk (`boss: clamp(maxHp * 0.14, 35, 110)`, `high-HP: max(35, maxHp * 0.45)`, `18`-frame drop cooldown, max 2 drops per single hit), spawn a temporary `PICKUP_HEART` (`HEART_HALF`, `Timeout = 90`).

- [ ] **Step 1 (RED):** Write `tests/test_19_t_magdalene.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/19_t_magdalene.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 3: #21 里犹大 (T. Judas) — *Nightfall Verdict / 夜幕裁决*

**Files:**
- Create: `scripts/items/tainted/21_t_judas.lua`
- Create: `tests/test_21_t_judas.lua`

**Spec Behavior Pinned (Review Focus #1):**
1. **Dark Arts Dash Tracking & 60%–100% Timed Charge Refund:** On `MC_USE_ITEM(COLLECTIBLE_DARK_ARTS)`, resolve exact active slot (`activeSlot` arg or scan `SLOT_POCKET`/`SLOT_PRIMARY`/`SLOT_SECONDARY`/`SLOT_POCKET2`) and real `maxCharge` (timed active default `180`). During the dash (`ID_DARK_ARTS` / `COLLECTIBLE_DARK_ARTS` effect or 30f dash window + 25f post-dash slice grace), count enemy kills and absorbed projectiles within `72` px of player/path. When `kills >= 1` or `absorbedShots >= 5`, incrementally refund `60%–100%` of `maxCharge` via `SetActiveCharge` (capped strictly at `100%` per dash, zero overcharge).
2. **Half-Speed Dark Arts Damage Decay:** Each enemy sliced (`+1.2`) or shot absorbed (`+0.35`) builds Shadow Verdict damage bonus (capped `+15.0`) decaying at half vanilla rate (`360` frames, cache re-evaluated every `15` frames while active).
3. **Shadow Echo Delayed Double-Damage Slash + Contagious Blast:** Record dash waypoints; `30` frames (1s) after dash end (cancelled on `MC_PRE_CHANGE_ROOM` / `MC_POST_NEW_ROOM`), sweep `Utils.PointToSegmentDistance <= 44` along the trajectory dealing `2.0x` delayed slash damage (`inShadowSlash` guard). Kills from the delayed slash trigger a radius-`100` shadow blast (`2.0 * player.Damage`, clears shots within `75`, propagates up to max depth `2` with visited-set anti-loop).

- [ ] **Step 1 (RED):** Write `tests/test_21_t_judas.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/21_t_judas.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 4: #22 里小蓝人 (T. ???) — *Elemental Cesspool / 元素化粪池*

**Files:**
- Create: `scripts/items/tainted/22_t_bluebaby.lua`
- Create: `tests/test_22_t_bluebaby.lua`

**Spec Behavior Pinned (Review Focus #2):**
1. **Unified Poop / Spell Element Classification:** Detect elements (`fire`, `poison`, `holy`, `creep`, `earth`) across `ENTITY_POOP (245)` (`EntityPoopVariant`), `GRID_POOP (14)` (`GridPoopVariant`), poop effects (`CREEP_LIQUID_POOP`, `CREEP_SLIPPERY_BROWN`, `HALLOWED_GROUND`, `FART`, `SMOKE_CLOUD`), and `GetPoopSpell(0)` queue transitions; skip any entity tagged `ApexReactionVfx = true` or in `ignoredReactionEntities`.
2. **Elemental Reactions (Zero Self-Damage, Anti-Recursion):** When two distinct elements appear within `135` px (or cast within `90` frames, `15`-frame slot throttle, `inElementalReaction` guard, nodes marked `reacted = true`):
   - **Fire + Poison:** Non-self-damaging room-wide Magma Burst (`3.5x` damage + Burn + Poison to hostile enemies only, clears shots within `160`, NO self-damaging bomb explosion).
   - **Holy + Any:** Up to `4` `CRACK_THE_SKY` pillars (`3.0x` damage) + `4` empowered blue flies.
   - **Creep/Diarrhea + Any:** Room-wide corrosive slow (`AddSlowing(150, 0.55)`) + Poison + `2.2x` damage + `PLAYER_CREEP_GREEN` + `6` radial airborne corrosive tears (`Height = -23.75`).
   - **Other Distinct Pairs:** Alchemical AoE (`2.0x`, radius `160`) + `2` blue flies.
3. **High-Tier Poop Refill & DPS Surge:** Every reaction calls `AddPoopMana(2)` (fallback spawns 2 `PICKUP_POOP`), adds `+2` persisted `highTierCharges` (cap `8`, auto-promoting next basic poops to rotating elemental tags), and grants `180`-frame Alchemical Surge (`+20%` damage, `+0.6` flat TPS per stack, max `3`).

- [ ] **Step 1 (RED):** Write `tests/test_22_t_bluebaby.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/22_t_bluebaby.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 5: #23 里夏娃 (T. Eve) — *Crimson Brood / 猩红母巢*

**Files:**
- Create: `scripts/items/tainted/23_t_eve.lua`
- Create: `tests/test_23_t_eve.lua`

**Spec Behavior Pinned (Review Focus #3):**
1. **Coagulation Armor over Survival Time:** Each holder `FamiliarVariant.BLOOD_BABY (238)` gains +1 Armor Tier every `60` frames (max `5`): `+5` MaxHP/HP per tier, `12% * tier` (up to `60%`) damage reduction via `{ Damage = ... }` in `MC_ENTITY_TAKE_DMG`, and starting at Tier 2 blocks enemy projectiles on `MC_PRE_FAMILIAR_COLLISION` (`proj:Remove()`, `return false`, cooldown `45 - tier * 6` frames).
2. **Sumptorium Recall -> 8s Crimson Overdrive:** On `MC_USE_ITEM(COLLECTIBLE_SUMPTORIUM)`, snapshot owned live `BLOOD_BABY` count (or recent 5f peak). If `>= 1`, grant `240`-frame (8s) Crimson Overdrive scaled by recalled count (`+10%` dmg & `+0.25` flat TPS per clot, cap `10`), upgrade player tears into giant splitting blood shots (`TearVariant.BLOOD`, `TEAR_SPLIT`, `ApexOverdriveTear = true`) that burst `3` homing mini blood tears (`Height = -23.75`, `ApexCrimsonSplit = true`) on `MC_POST_TEAR_DEATH`, and store `pendingRoyalGuards = clamp(ceil(count * 0.6), 2, 6)` in `SaveManager`.
3. **Royal Blood Guards Promotion & Persistence:** Newly spawned `BLOOD_BABY` clots while `pendingRoyalGuards > 0` upgrade into Royal Guards (`1.65x` scale, `2.5x` HP, `2.0x` `MC_EVALUATE_FAMILIAR_MULTIPLIER`, fired tears gain `TEAR_HOMING`, `1.75x` damage, `1.35x` scale). Persist `savedRoyalCount` in `SaveManager` so Save & Continue re-promotes existing clots cleanly.

- [ ] **Step 1 (RED):** Write `tests/test_23_t_eve.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/23_t_eve.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 6: #24 里参孙 (T. Samson) — *Berserker's Jawbone / 狂战士之骸*

**Files:**
- Create: `scripts/items/tainted/24_t_samson.lua`
- Create: `tests/test_24_t_samson.lua`

**Spec Behavior Pinned (Review Focus #4):**
1. **Every 3rd Berserk Swing/Throw -> Room-Piercing Crimson Wave:** Detect Berserk via `HasCollectibleEffect(COLLECTIBLE_BERSERK) or HasNullEffect(ID_BERSERK_SAMSON)`. Edge-detect `KnifeVariant.DONKEY_JAWBONE / BERSERK_CLUB (3)` swings/throws in `MC_POST_KNIFE_UPDATE` (`GetIsSwinging()` / `IsFlying()`) + `MC_POST_KNIFE_INIT` (`CLUB_HITBOX` / `PROJECTILE`, 8f debounce). Every 3rd strike unleashes a 600px crimson wave clearing bullets (`<= 52` px), dealing `2.8x` damage + `EntityFlag.FLAG_BLEED_OUT` + radius-`65` `0.9x` bleed burst (`inJawboneWave` guard) + airborne piercing visual sword beam (`ApexJawboneWave = true`).
2. **Berserk Poise Shield (1x per activation):** Entering Berserk grants `1` poise shield; `MC_PRE_PLAYER_TAKE_DMG` (ignoring `DAMAGE_FAKE`, `IsInvincible()`, `GetDamageCooldown() > 0`) consumes shield, grants 45f i-frames, clears shots within `80`, and returns `false`.
3. **Non-Berserk Piercing Jawbone Shards:** Outside Berserk, every 2nd normal tear launches an airborne piercing `TearVariant.BONE` shard (`TEAR_PIERCING`, `0.55x` damage, `ApexJawboneShard = true`).
4. **Permanent Rage Retention & Lower Next Threshold:** Track hostile kills during Berserk; on Berserk exit, bank permanent `permDamage (+0.18/kill, cap 18)`, `permTps (+0.06/kill, cap 3.5)`, and `rageAccelerateStacks (cap 10)` in `SaveManager`. Outside Berserk, non-berserk holder damage builds an accelerated meter (`threshold = max(25, 110 - stacks * 8)`) that auto-triggers `COLLECTIBLE_BERSERK` (`USE_NOANIM | USE_NOCOSTUME`).

- [ ] **Step 1 (RED):** Write `tests/test_24_t_samson.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/24_t_samson.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 7: #25 里阿撒泻勒 (T. Azazel) — *Covenant of Hemoptysis / 瘟疫血契*

**Files:**
- Create: `scripts/items/tainted/25_t_azazel.lua`
- Create: `tests/test_25_t_azazel.lua`

**Spec Behavior Pinned (Review Focus #5):**
1. **Dual-Version Blood Curse Tracking (`1.0.12e` & `Rep+`):** Detect cursed foes via native `EntityFlag.FLAG_BRIMSTONE_MARKED`, `MC_USE_ITEM(COLLECTIBLE_HEMOPTYSIS)` nearby mark, and module-tracked `cursedEnemies` (300f expiry, updated on hit/mist/refraction).
2. **Forked Brimstone Refraction (2–3 Nearby Enemies) + Curse Spread:** On non-fork player Brimstone laser hit (`MC_POST_LASER_COLLISION` + `MC_ENTITY_TAKE_DMG` `DAMAGE_LASER` with `extraSource` & `ApexHemoptysisFork` checks, `15`-frame cooldown per hit target, `inRefraction` guard) against a cursed enemy: shoot up to `3` forked `LaserVariant.THICK_RED` beams (`beam.DisableFollowParent = true`, `beam.Position = hitPos`, `beam.MaxDistance = dist + 16`, `beam:GetData().ApexHemoptysisFork = true`) toward nearest hostile enemies within `280` px, dealing `0.85x` burst damage and spreading `EntityFlag.FLAG_BRIMSTONE_MARKED`.
3. **Corrosive Blood Mist on Cursed Kill:** When a cursed enemy dies (`MC_POST_NPC_DEATH`, deduped by `GetEntityKey`), spawn a `210`-frame corrosive blood mist zone (`radius 88`, max `8` per room, visual `SMOKE_CLOUD`/`PLAYER_CREEP_RED` tagged `ApexHemoptysisMist = true`) that every `10` frames re-applies `EntityFlag.FLAG_BRIMSTONE_MARKED` + `AddPoison(30, 1.0)` + `0.35x` corrosive damage to passing hostile enemies.

- [ ] **Step 1 (RED):** Write `tests/test_25_t_azazel.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/25_t_azazel.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 8: #26 里拉撒路 (T. Lazarus) — *Hourglass of Duality / 命运沙漏*

**Files:**
- Create: `scripts/items/tainted/26_t_lazarus.lua`
- Create: `tests/test_26_t_lazarus.lua`

**Spec Behavior Pinned (Review Focus #5):**
1. **Automatic Dual-Form Mirroring:** On `MC_POST_ADD_COLLECTIBLE` for `t_lazarus` relic ID, mirror to `GetFlippedForm()` / `GetOtherTwin()` safely (`isMirroringForm` guard).
2. **Non-Recursive 35% Inactive Form Stat Projection:** Record each form's (`"alive"` / `"dead"`) pre-bonus `rawDamage` and `rawTps` inside `MC_EVALUATE_CACHE` BEFORE applying `+35%` projection of the inactive form's raw stats (`CACHE_DAMAGE`, `CACHE_FIREDELAY` via `Utils.AddFlatTears`); NEVER invoke `otherForm:EvaluateItems()` inside `MC_EVALUATE_CACHE`; persist ONLY numeric `{ damage, tps }` snapshots in `SaveManager` (never `BitSet128` userdata); gate `MC_POST_PEFFECT_UPDATE` sync with `gameStarted` (reset on `MC_PRE_GAME_EXIT` for warm Continue) and `0.01` epsilon.
3. **Active Flip Burst (2s Invincibility + Room Slow + 6s Inherited Tear Effects):** On `MC_USE_ITEM(COLLECTIBLE_FLIP)` or form transition (`10`-frame debounce): grant `60` frames invincibility (`SetMinDamageCooldown(60)`), slow all hostile enemies in the room (`AddSlowing(150, 0.55)`), clear nearby bullets (`radius 100`), and store previous form's `TearFlags` in runtime memory for `180` frames (6s) applied to all tears fired by the new form via `Utils.AddTearFlag`.
4. **Strong Enemy / Boss Kills Accelerate Flip Charge:** On `MC_POST_NPC_DEATH` (deduped by `GetEntityKey`), grant `+2` charge for Bosses or `+1` for strong enemies (`MaxHitPoints >= 45`) to the active slot holding `COLLECTIBLE_FLIP` (`SLOT_POCKET` prioritized, never overcharging).

- [ ] **Step 1 (RED):** Write `tests/test_26_t_lazarus.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/26_t_lazarus.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 9: Wiring, Phase 3A E2E Regression, Release Bump (`v0.4.0`), Review, Merge, Deploy & Push

**Files:**
- Modify: `main.lua` (register 7 new Tainted modules -> 27 total; bump `VERSION = "0.4.0"`)
- Modify: `metadata.xml` (`<version>0.4.0</version>`)
- Modify: `tools/validate_mod.py` (expect `version = "0.4.0"`)
- Modify: `tests/test_main_bootstrap.lua` (assert `Version == "0.4.0"` and 27 modules)
- Modify: `build.ps1` (output `ApexRelics-v0.4.0-phase3a.zip`; add 7 new Tainted Lua files to `$RequiredEntries` -> `87` verified POSIX entries)
- Create: `tests/test_e2e_phase3a.lua`
- Modify: `DEVLOG.md` (single consolidated `<= 5`-line entry after final review & merge; keep top known-pitfalls `<= 15`)

- [ ] **Step 1 (RED):** Write `tests/test_e2e_phase3a.lua`, watch fail before `main.lua` wiring.
- [ ] **Step 2 (GREEN):** Wire `main.lua`, update `metadata.xml`, `tools/validate_mod.py`, `tests/test_main_bootstrap.lua`, and `build.ps1` to `v0.4.0`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run `validate_mod.py` + dual-profile full test suite (`1.0.12e` & `repentance_plus`) and commit.
- [ ] **Step 4 (WHOLE-BRANCH FINAL REVIEW):** Dispatch fresh Final Reviewer subagent against `git diff main..HEAD`, local game scripts `{enums.lua,enums_ex.lua,main_ex.lua,rgon_changelog.txt}`, and all 5 Review Focus items. Fix any Critical/Important findings via TDD in one pass, then dispatch a fresh Re-Reviewer to confirm clean sign-off.
- [ ] **Step 5 (MERGE, DEVLOG, PACKAGE, DEPLOY, PUSH):** Merge `feat/phase3a-tainted-relics` into `main`, update `DEVLOG.md`, run `validate_mod.py` + dual-profile full tests + `build.ps1`, deploy to `D:\steam\steamapps\common\The Binding of Isaac Rebirth\mods\ApexRelics`, and push `origin/main`.
