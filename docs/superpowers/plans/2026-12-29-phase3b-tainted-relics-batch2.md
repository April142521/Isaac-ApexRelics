# Apex Relics Phase 3B (Final 7 Tainted Relics #27, #29–#34 & v1.0.0 Release) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:executing-plans` (inline execution in this session with strict per-task RED→GREEN TDD, then one fresh independent whole-branch Final Reviewer + targeted Re-Reviewer if fixes are needed).

**Goal:** Extend the dual-profile REPENTOGON mock harness (`tests/mock_isaac.lua`), implement the final 7 Tainted-character Quality 5 relics (**#27 T. Eden, #29 T. Lilith, #30 T. Keeper, #31 T. Apollyon, #32 T. Forgotten, #33 T. Bethany, #34 T. Jacob**) completing all **34/34** characters, wire them in `main.lua`, add comprehensive `tests/test_e2e_phase3b.lua` (covering all 34/34 relics, co-op, twin/transformation boundaries, and Giantbook awakening), and upgrade release artifacts (`main.lua`, `metadata.xml`, `tools/validate_mod.py`, `build.ps1`, `tests/test_main_bootstrap.lua`) to **`v1.0.0`**.

**Architecture:** Each Tainted character relic lives in a self-contained module (`scripts/items/tainted/27_t_eden.lua` .. `34_t_jacob.lua`) exporting `{ Key, Init(mod, ctx) }`, sharing `scripts/core/{compat,registry,save_manager,pool_manager,utils}.lua`, storing only JSON-serializable state in `SaveManager`, resetting `gameStarted = false` in `MC_PRE_GAME_EXIT` for warm Continue safety, and maintaining strict parity across REPENTOGON `1.0.12e` and `Repentance+`. Verified local game callbacks (`MC_PRE_ENTITY_THROW = 1040`, `MC_POST_ENTITY_THROW = 1041`, `MC_POST_PICKUP_SHOP_PURCHASE = 1062`, `MC_PRE_PICKUP_VOIDED_ABYSS = 1266`, `MC_POST_NPC_COLLISION = 1247`, `MC_PLAYER_GRID_COLLISION = 1172`) are mirrored faithfully in `tests/mock_isaac.lua`.

**Tech Stack:** Lua 5.3, REPENTOGON (`1.0.12e` & `Repentance+`), XML, Node.js + `fengari` (`tools/test-runner/run_tests.js`), Python 3 (`tools/validate_mod.py`), PowerShell (`build.ps1`).

**Spec:** `docs/superpowers/specs/2026-12-27-apex-relics-design.md` (§4 & §5.2)

## Global Constraints

- **Dual-version parity:** Every task MUST pass BOTH `node tools/test-runner/run_tests.js --profile 1.0.12e --all` AND `node tools/test-runner/run_tests.js --profile repentance_plus --all`. Never rely on deprecated or Rep+-only callbacks without a safe cross-version path.
- **Engine & fengari invariants (`v1.7.9b.J835` + REPENTOGON `1.0.12e`):**
  - Never write literal bit-shifts `>= 31` in Lua source; always reference enums (`EntityFlag.FLAG_HELD`, `EntityFlag.FLAG_THROWN`, `EntityFlag.FLAG_ICE`, `EntityFlag.FLAG_GLITCH`, `TearFlags.TEAR_GREED_COIN`, `ItemConfig.TAG_NO_EDEN`, `ItemConfig.TAG_QUEST`).
  - Never check `type(_G.EntityRef) == "function"` or `type(_G.BitSet128) == "function"`: LuaBridge exposes constructible C++ types as callable tables (`Utils.MakeEntityRef(entity)` and `_G.BitSet128 ~= nil`).
  - Never persist userdata (`Entity*`, `BitSet128`, `Vector`) into `SaveManager`; key JSON maps with `tostring(...)`; track live entities via `Utils.GetEntityKey(entity)` + `Exists()`.
  - Modify enemy damage in `MC_ENTITY_TAKE_DMG` via native `{ Damage = ... }` return table (never cancel + re-call `TakeDamage`); guard all custom AoE/chain/laser `TakeDamage` calls with a module re-entrancy boolean.
  - `EntityLaser.ShootAngle(..., player)` MUST set `beam.DisableFollowParent = true` and call `beam:RecalculateSamplesNextUpdate()` when anchored at a world/enemy point, and set `CollisionDamage = 0` when paired with controlled `TakeDamage`.
  - Spawned airborne tears MUST use `Utils.SafeSpawnTear` (`Height = -23.75`, `FallingSpeed = 0`); projectile deletion MUST use `proj:Remove()`; custom overlays MUST use `Utils.GetScreenRenderPos(room, pos, renderOffset)` and skip `Utils.IsWaterReflectPass(room)`.
  - `MC_PRE_PLAYER_COLLISION` / `MC_PRE_NPC_COLLISION` / `MC_PRE_FAMILIAR_COLLISION` return `true` to cleanly ignore collision; never mutate player i-frames synchronously inside `MC_PRE_PLAYER_COLLISION` or `MC_ENTITY_TAKE_DMG`.
  - Startup/Continue order is `MC_POST_NEW_ROOM -> MC_POST_NEW_LEVEL -> MC_POST_GAME_STARTED`: reset `gameStarted = false` in `MC_PRE_GAME_EXIT`, never blindly clear room baselines on Continue, and reconcile cached stat deltas in `MC_POST_PEFFECT_UPDATE`.
  - Clean callback teardown when `Init(mod, ctx)` is called repeatedly in tests; never allocate empty `SaveManager` tables for non-holders.

## Review Focus

1. **#27 T. Eden genuine reroll gating, Breakfast-free pool fallback & non-lethal HP lock** — Must trigger ONLY on real hit-induced rerolls (never Blood Bank / Razor Blade / IV Bag self-damage that doesn't reroll), upgrade newly rolled items +1 quality preferring the original pool (`GetHistory():GetCollectiblesHistory()` / `poolType`) and falling back to high-tier pools (`ANGEL`/`DEVIL`/`SECRET`/`PLANETARIUM`/`TREASURE`) without ever returning `COLLECTIBLE_BREAKFAST` or any `ApexRelic`/`TAG_QUEST`/`TAG_NO_EDEN` item, and lock post-reroll HP `>= max(2, preTotalHalf - 2)` (including `MC_PRE_TRIGGER_PLAYER_DEATH` guard against HP-container reroll death on the hit frame) without resurrecting genuinely lethal hits.
2. **#29 T. Lilith Gello (`FamiliarVariant.UMBILICAL_BABY = 240`) whip vs tear discrimination & pull bounds** — Must distinguish Gello's physical whip strike (`source.Entity.Type == ENTITY_FAMILIAR` & `Variant == UMBILICAL_BABY` / `MC_POST_FAMILIAR_COLLISION`) from Gello's fired tears, debounce per-strike so one whip swing never double-counts `MC_ENTITY_TAKE_DMG` + `MC_POST_FAMILIAR_COLLISION`, apply 5th-hit Twin-Whip 2.5× AoE crit with `inWhipSlash` anti-recursion, and clamp pull displacement to safe room interior bounds so enemies/bosses are never shoved into walls or pits.
3. **#30 T. Keeper shop purchase parity, extra slot persistence & cross-version 6-shot barrage** — Must use `MC_POST_PICKUP_SHOP_PURCHASE` (`moneySpent > 0`) for compounding `+5%` dmg / `+0.2` tears + 35% half/free cashback without counting free or heart deals, persist `visitedShops[floor:room]` in `SaveManager` + set `AutoUpdatePrice = false` and `ShopItemId = -1` on the extra Q3–Q4 shop pedestal (wrapped in `PoolManager.WithSuppressedAscension`), preserve `pickup.Timeout` when morphing timed enemy coins into Nickel/Lucky/Dime, and implement the 5s 6-shot piercing golden barrage via `MC_POST_FIRE_TEAR` (`ApexGoldenBarrageExtra` guard) instead of deprecated `MC_POST_PLAYER_GET_MULTI_SHOT_PARAMS`.
4. **#31 T. Apollyon Abyss locust attribution, non-self-damaging mutations & floor worker lifecycle** — Must hook `MC_PRE_PICKUP_VOIDED_ABYSS` (+ `MC_PRE_USE_ITEM`/`MC_USE_ITEM(COLLECTIBLE_ABYSS)` slot binding) to spawn 1–3 quality-scaled mutated `FamiliarVariant.ABYSS_LOCUST (231)` with persisted mutation seeds, ensure Bomb mutation NEVER calls self-damaging `Isaac.Explode` and Arc/Laser mutations set `DisableFollowParent = true` + `RecalculateSamplesNextUpdate()` + `CollisionDamage = 0` under `inLocustMutation`, cap floor worker locusts (`<= 12`), and cleanly reconcile/purge floor workers across Save & Continue and `MC_POST_NEW_LEVEL`.
5. **#32 T. Forgotten twin relic detection & wall-safe ricochet, #33 T. Bethany room-exit shatter guard, and #34 T. Jacob dual-sided Chain Parry** — For `#32`, `hasMeteoricOssuary` MUST check both `PLAYER_THEFORGOTTEN_B` and `PLAYER_THESOUL_B` via `GetOtherTwin()`, never smash `GRID_ROCKB = 3` or walls/doors, and bound Frenzy ricochet to once per throw (`ricocheted = true`); for `#33`, Lemegeton `FamiliarVariant.ITEM_WISP (237)` room-exit/game-exit removals MUST NOT increment shattered wisp fusion count and `MC_PRE_FAMILIAR_COLLISION` ward absorption MUST return `true`; for `#34`, once-per-floor Chain Parry MUST intercept BOTH `MC_PRE_PLAYER_COLLISION` and `MC_PRE_NPC_COLLISION` (`ENTITY_DARK_ESAU = 866`) returning `true` without mutating player i-frames inside collision callbacks, persist `parryUsedFloor` across Continue, and spawn player-owned non-self-damaging `RED_CANDLE_FLAME` hellfire trails.

---

### Task 1: Phase 3B Dual-Profile Mock Parity (`tests/mock_isaac.lua`)

**Files:**
- Modify: `tests/mock_isaac.lua`
- Modify: `tests/test_utils.lua`

**Interfaces:**
- Produces (`tests/mock_isaac.lua`):
  - Verified enums: `EntityType.ENTITY_DARK_ESAU = 866`, `EffectVariant.ANIMA_CHAIN = 193`, `EffectVariant.RED_CANDLE_FLAME = 52`, `EffectVariant.HOT_BOMB_FIRE = 51`, `EffectVariant.ROCK_EXPLOSION = 62`, `EntityFlag.FLAG_GLITCH`, `EntityFlag.FLAG_ICE`, `EntityFlag.FLAG_HELD`, `EntityFlag.FLAG_THROWN`, `SoundEffect.SOUND_EDEN_GLITCH = 595`, `SOUND_STATIC = 81`, `SOUND_WHIP = 494`, `SOUND_WHIP_HIT = 495`, `SOUND_CASH_REGISTER = 274`, `SOUND_ROCK_CRUMBLE = 137`, `SOUND_BONE_BOUNCE = 499`, `SOUND_ANIMA_TRAP = 611`, `SOUND_ANIMA_BREAK = 613`, `SOUND_DARK_ESAU_OPEN = 616`.
  - Verified `1.0.12e` callbacks: `MC_PRE_ENTITY_THROW = 1040`, `MC_POST_ENTITY_THROW = 1041`, `MC_PLAYER_GRID_COLLISION = 1172`, `MC_POST_NPC_COLLISION = 1247`, `MC_PRE_PICKUP_VOIDED_ABYSS = 1266` (and align `MC_POST_PLAYER_GET_MULTI_SHOT_PARAMS = 1251` on `1.0.12e`, `MC_EVALUATE_MULTI_SHOT_PARAMS = 1252` on `Rep+` while keeping `MC_TRY_ADD_TO_BAG_OF_CRAFTING` for profile detection).
  - Player/Entity mock methods & helpers:
    - `player:GetHistory()` -> `{ GetCollectiblesHistory() -> array of { GetItemID(), GetItemPoolType(), IsTrinket(), GetTime() } }` (populated on `AddCollectible` with optional `poolType` / `MockIsaac.AddHistoryItem`), `player:GetHeldEntity()`, `player:SetHeldEntity(ent)`, `player:AddItemWisp(itemId, pos)`, `pickup:IsShopItem()`, `npc:IsCharmed()`/`HasEntityFlags`.
    - `MockIsaac.TriggerEntityThrow(player, heldEntity, velocity)` (runs `MC_PRE_ENTITY_THROW` returning overridden velocity, sets `FLAG_THROWN`, fires `MC_POST_ENTITY_THROW`).
    - `MockIsaac.TriggerShopPurchase(pickup, player, moneySpent)` (fires `MC_POST_PICKUP_SHOP_PURCHASE`).
    - `MockIsaac.TriggerPickupVoidedAbyss(pickup)` (fires `MC_PRE_PICKUP_VOIDED_ABYSS`).
    - `MockIsaac.TriggerNpcCollision(npc, collider, low)` (fires `MC_PRE_NPC_COLLISION` and `MC_POST_NPC_COLLISION`).
    - `MockIsaac.TriggerPlayerGridCollision(player, gridIdx, gridEntity)` (fires `MC_PLAYER_GRID_COLLISION`).
    - `MockIsaac.SpawnDarkEsau(pos, opts)`.

- [ ] **Step 1 (RED):** Add failing tests in `tests/test_utils.lua` covering all new Phase 3B enums, history API, and trigger helpers.
- [ ] **Step 2 (GREEN):** Implement the mock extensions in `tests/mock_isaac.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run both `--profile 1.0.12e --all` and `--profile repentance_plus --all` and commit.

---

### Task 2: #27 里伊甸 (T. Eden) — *Glitch Kernel / 故障核心*

**Files:**
- Create: `scripts/items/tainted/27_t_eden.lua`
- Create: `tests/test_27_t_eden.lua`

**Spec Behavior Pinned (Review Focus #1):**
1. **Soulbound & Reroll Detection:** Track pre-hit HP (`hearts + soulHearts + boneHearts * 2`) and inventory/history (`GetHistory():GetCollectiblesHistory()` fallback `GetCollectiblesList()`) in `MC_ENTITY_TAKE_DMG` (ignoring `DAMAGE_FAKE`, `IsInvincible()`, `GetDamageCooldown() > 0`). Confirm genuine reroll ONLY when `MC_POST_TRIGGER_COLLECTIBLE_REMOVED` fires during that hit frame (so non-rerolling Blood Bank / Razor self-damage never triggers Glitch Kernel).
2. **+1 Quality Ascension (Original Pool First, High-Tier Fallback, Never Breakfast):** During active hit-reroll window, `MC_POST_GET_COLLECTIBLE` pops replaced item quality (`targetQ = min(4, prevQ + 1)`) and upgrades `selectedId` if its quality `< targetQ` or `selectedId == COLLECTIBLE_BREAKFAST`: first searching `poolType` via `GetCollectiblesFromPool`, then high-tier fallback pools (`POOL_ANGEL`, `POOL_DEVIL`, `POOL_SECRET`, `POOL_PLANETARIUM`, `POOL_TREASURE`, `POOL_ULTRA_SECRET`), then global Q3–Q4 `ItemConfig` passives — strictly excluding `ApexRelic`, `TAG_QUEST`, `TAG_NO_EDEN`, `Hidden`, unavailable, owned items, and `COLLECTIBLE_BREAKFAST`.
3. **Room-Wide Bullet-Clearing Data Pulse:** Once per confirmed hit-reroll, clear all enemy projectiles (`Utils.ClearEnemyProjectiles(pos, 1000)`), play glitch SFX, and spawn visual data-pulse poof (`CollisionDamage = 0`).
4. **HP Protection Lock:** On `MC_POST_ENTITY_TAKE_DMG` (and re-verified next `MC_POST_PEFFECT_UPDATE` tick) plus `MC_PRE_TRIGGER_PLAYER_DEATH` for reroll-container death when `preTotalHalf > hitDamageHalf`: guarantee `curTotalHalf >= max(2, preTotalHalf - 2)` by refilling empty red containers first and granting remaining deficit as Soul Hearts. Never resurrect genuine lethal damage when `preTotalHalf <= hitDamageHalf`.

- [ ] **Step 1 (RED):** Write `tests/test_27_t_eden.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/27_t_eden.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 3: #29 里莉莉丝 (T. Lilith) — *Umbilical Scourge / 脐带鞭挞*

**Files:**
- Create: `scripts/items/tainted/29_t_lilith.lua`
- Create: `tests/test_29_t_lilith.lua`

**Spec Behavior Pinned (Review Focus #2):**
1. **Gello Whip Discrimination & Rhythm Stacks:** Detect whip strikes exclusively from holder's `FamiliarVariant.UMBILICAL_BABY (240)` (`MC_ENTITY_TAKE_DMG` with `source.Entity` being `UMBILICAL_BABY`, or `MC_POST_FAMILIAR_COLLISION` fallback, debounced `6`f per strike / `10`f per enemy so tears never count and one strike never double-counts). Stack Whip Rhythm (`1..10`, `180`f decay window).
2. **Whip Damage, Reach & Bullet-Clearing Arc:** Scale whip hit damage via native `{ Damage = amount * (1.0 + stacks * 0.10) }` (up to `2.0x`), boost outward Gello whip velocity by `+6% * stacks` (once per launch pulse, capped) + `+0.35 * stacks` tiles `CACHE_RANGE`, and emit bullet-clearing blood arc (`Utils.ClearEnemyProjectiles(hitPos, 52 + stacks * 4)`).
3. **Every 5th Hit -> Twin-Whip Cross Slash:** On every 5th whip hit (`hitCounter % 5 == 0`), deal `2.5x` crit damage (`inWhipSlash` guard) to primary target + AoE radius `110` px around impact, gently pull enemies within `130` px toward impact clamped to room interior bounds (`TopLeft + 24 .. BottomRight - 24`, reduced pull on bosses), clear projectiles in `110` px, and spawn twin crossed visual `CLEAVER_SLASH` effects (`CollisionDamage = 0`).

- [ ] **Step 1 (RED):** Write `tests/test_29_t_lilith.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/29_t_lilith.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 4: #30 里店长 (T. Keeper) — *Sovereign Black Card / 血汗黑卡*

**Files:**
- Create: `scripts/items/tainted/30_t_keeper.lua`
- Create: `tests/test_30_t_keeper.lua`

**Spec Behavior Pinned (Review Focus #3):**
1. **Purchase Compounding & 35% Cashback:** Hook `MC_POST_PICKUP_SHOP_PURCHASE` (filtering `moneySpent > 0`). Increment persisted `purchaseCount` (cap `100`) granting permanent `1 + purchaseCount * 0.05` damage multiplier and `+0.2 * purchaseCount` flat TPS (`Utils.AddFlatTears`, synced via `CACHE_DAMAGE | CACHE_FIREDELAY` + Continue/Hourglass reconciliation). Roll `35%` cashback: 50/50 split between half refund (`ceil(moneySpent * 0.5)`) and full free refund (`moneySpent`).
2. **Extra High-Tier Shop Pedestal:** On entering `RoomType.ROOM_SHOP` (non-Greed, keyed once per `floorKey:roomIdx` in `SaveManager.visitedShops`), spawn 1 Q3–Q4 non-quest non-Apex collectible inside `PoolManager.WithSuppressedAscension`, priced `15` coins with `AutoUpdatePrice = false` and `ShopItemId = -1`.
3. **Timed Enemy Coin Upgrade & 5-Coin 6-Shot Golden Barrage:** On first seeing timed coins (`pickup.Variant == PICKUP_COIN` and `pickup.Timeout > 0`, deduplicated by `InitSeed`), roll `35%` chance to upgrade Penny/Doublepack into Nickel (55%), Lucky Penny (30%), or Dime (15%) while preserving `pickup.Timeout`. Collecting `5` timed coins (deduplicated per entity key) triggers `150`f (5s) Golden Rain Barrage: `MC_POST_FIRE_TEAR` upgrades tears to piercing golden `TearVariant.COIN` (`TEAR_PIERCING`, `TEAR_GREED_COIN`, `1.15x` dmg/scale) and spawns `+2` flanking golden coin tears (`±18°`, `ApexGoldenBarrageExtra = true`, once per volley frame) for 6-shot shotgun parity across `1.0.12e` & `Rep+`.

- [ ] **Step 1 (RED):** Write `tests/test_30_t_keeper.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/30_t_keeper.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 5: #31 里亚玻伦 (T. Apollyon) — *Plague of the Abyss / 末日蝗灾*

**Files:**
- Create: `scripts/items/tainted/31_t_apollyon.lua`
- Create: `tests/test_31_t_apollyon.lua`

**Spec Behavior Pinned (Review Focus #4):**
1. **Quality-Scaled Mutated Locusts:** Bind Abyss caster via `MC_PRE_USE_ITEM`/`MC_USE_ITEM(COLLECTIBLE_ABYSS)` and intercept pedestals in `MC_PRE_PICKUP_VOIDED_ABYSS`. Spawn total `1` (Q0–Q1), `2` (Q2–Q3), or `3` (Q4) locusts (`extra = total - 1` spawned `FamiliarVariant.ABYSS_LOCUST (231)`), assigning every locust one of 5 persisted Calamity Mutations (`"bomb"`, `"arc"`, `"frost"`, `"split"`, `"laser"`) keyed by `tostring(InitSeed)` in `SaveManager`.
2. **5 Safe Calamity Mutation Procs:** On locust combat hit (`MC_POST_ENTITY_TAKE_DMG` / `MC_POST_FAMILIAR_COLLISION`, `25`f per-locust cooldown, `inLocustMutation` anti-recursion):
   - `bomb`: non-self-damaging radius-`85` blast (`1.4x` dmg, clears shots in `60`, visual `BLOOD_EXPLOSION`).
   - `arc`: electric chain (`LaserVariant.ELECTRIC`, `DisableFollowParent = true`, `RecalculateSamplesNextUpdate()`, `CollisionDamage = 0`) hitting up to `2` foes within `150` px for `0.9x` dmg each.
   - `frost`: `AddFreeze(60)` + `AddSlowing(120, 0.55)` + `FLAG_ICE` + `0.7x` bonus dmg.
   - `split`: `3` homing mini tears (`Utils.SafeSpawnTear`, `0.65x` dmg, `ApexLocustSplit = true`).
   - `laser`: visual homing tech beam (`DisableFollowParent = true`, `RecalculateSamplesNextUpdate()`, `CollisionDamage = 0`) + `1.25x` controlled damage.
3. **Swarm Proliferation:** Every `6` kills attributed to holder's `ABYSS_LOCUST` (tracked via `lastLocustHit` within `15`f of `MC_POST_ENTITY_KILL`), hatch 1 floor-persistent temporary worker locust (cap `12`/floor, persisted count in `SaveManager`, reconciled on Save & Continue, purged cleanly on `MC_POST_NEW_LEVEL`).

- [ ] **Step 1 (RED):** Write `tests/test_31_t_apollyon.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/31_t_apollyon.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 6: #32 里遗骸 / 里骨哥 (T. Forgotten) — *Meteoric Ossuary / 流星骨陨*

**Files:**
- Create: `scripts/items/tainted/32_t_forgotten.lua`
- Create: `tests/test_32_t_forgotten.lua`

**Spec Behavior Pinned (Review Focus #5 — #32):**
1. **Twin-Safe Detection & High-Speed Piercing Throw:** `hasMeteoricOssuary(player)` checks `player` and `GetOtherTwin()`. `MC_PRE_ENTITY_THROW` boosts thrown skeleton velocity by `1.55x` (capped `<= 28.0`) and arms `activeThrow`; `MC_POST_ENTITY_THROW` backs up initialization; `MC_POST_PLAYER_COLLISION` deals piercing bonus impact damage (`1.5 * player.Damage`) to each enemy touched along the trajectory.
2. **Distance-Scaled Bone Meteor Shockwave:** Triggered on landing (`Velocity < 2.2` after `>= 3` flight frames), wall/rock grid impact (`MC_PLAYER_GRID_COLLISION`), or final enemy impact: scales damage with throw distance (`distMult = 1.0 + clamp(dist, 0, 320) / 220.0`, `2.2 * dmg * distMult`, `inMeteorShockwave` guard), clears enemy bullets (`Utils.ClearEnemyProjectiles`), smashes destructible rocks/poops in radius `95` px (strictly skipping `GRID_ROCKB = 3`, walls, doors, pits, pillars, trapdoors), and bursts `4` airborne `TearVariant.BONE` shards.
3. **Catch -> 3s Throw Frenzy & Auto-Ricochet:** Edge-detecting skeleton catch (`GetHeldEntity() == body` or `FLAG_HELD` `false -> true`) grants `90`f (3s) Throw Frenzy. Throws started during Frenzy automatically ricochet ONCE (`not ricocheted`) on first enemy impact toward the nearest other hostile enemy within `280` px (`speed = 18.0`), then detonate the full Meteor Shockwave on subsequent impact/landing.

- [ ] **Step 1 (RED):** Write `tests/test_32_t_forgotten.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/32_t_forgotten.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 7: #33 里伯大尼 (T. Bethany) — *Seal of Solomon / 所罗门封印*

**Files:**
- Create: `scripts/items/tainted/33_t_bethany.lua`
- Create: `tests/test_33_t_bethany.lua`

**Spec Behavior Pinned (Review Focus #5 — #33):**
1. **New-Room Full Heal & 1-Hit Shimmer Ward:** On `MC_POST_NEW_ROOM` and `MC_FAMILIAR_INIT(ITEM_WISP = 237)`, heal holder's item wisps to `MaxHitPoints` and grant `wispWard[wKey] = true`. In `MC_ENTITY_TAKE_DMG` (returning `false`) and `MC_PRE_FAMILIAR_COLLISION` vs hostile projectiles (`proj:Remove()`, returning `true`), consume the ward with `15`f grace i-frames instead of damaging the wisp.
2. **3 Broken Wisps -> Immortal Solomon Core Star:** Guard genuine combat shatters against room transitions (`MC_PRE_CHANGE_ROOM` / `MC_PRE_ROOM_EXIT` / `MC_PRE_GAME_EXIT`, `transitionClearFrame`) and non-lethal removals. Every `3` genuinely shattered `ITEM_WISP`s fuses into `+1` persisted immortal Solomon Core Star (cap `8`), granting permanent `+0.45` damage, `+0.20` flat TPS, and `+0.5` luck per star, orbiting visual render (`Utils.GetScreenRenderPos`, skipping `IsWaterReflectPass`), and periodic `60`f Starlight Laser (`LaserVariant.LIGHT_BEAM`, `DisableFollowParent = true`, `RecalculateSamplesNextUpdate()`, `CollisionDamage = 0` + controlled `1.15 * player.Damage` under `inStarlightLaser`).
3. **Lemegeton Full-Squad Volley:** On `MC_USE_ITEM(COLLECTIBLE_LEMEGETON)`, every owned live `ITEM_WISP` fires a homing starlight tear (`1.1x` dmg) and every Core Star fires a `1.6x` starlight laser burst at the nearest hostile enemy.

- [ ] **Step 1 (RED):** Write `tests/test_33_t_bethany.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/33_t_bethany.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 8: #34 里雅各 (T. Jacob) — *Chains of Reckoning / 断罪铁索*

**Files:**
- Create: `scripts/items/tainted/34_t_jacob.lua`
- Create: `tests/test_34_t_jacob.lua`

**Spec Behavior Pinned (Review Focus #5 — #34):**
1. **Released Dark Esau Hellfire Trail, 2× Charge Damage & Soul Shards:** Detect chained `ENTITY_DARK_ESAU (866)` via `EffectVariant.ANIMA_CHAIN (193)` or active parry bind; when released (`MC_USE_ITEM(COLLECTIBLE_ANIMA_SOLA)` while chained, or chained `true -> false` transition), empower Esau for `150`f (5s): spawn non-self-damaging `EffectVariant.RED_CANDLE_FLAME` (`SpawnerEntity = player`, `Timeout = 45`) every `5`f while charging, multiply Esau's damage against hostile enemies by `2.0x` via `{ Damage = amount * 2.0 }`, and drop magnetic Soul Shards on hits/kills (`max 8/room`, `20`f cooldown). Collecting a shard adds `+25%` `GetActiveMaxCharge` to `COLLECTIBLE_ANIMA_SOLA` (capped at `maxCharge`) and grants `+1` persisted Reckoning stack (`+0.35` dmg, cap `20`).
2. **Chained Speed Boost:** While any live Dark Esau is chained, grant `+0.30` `MoveSpeed` (clamped `<= 2.0`), triggering `EvaluateItems()` strictly on chained state transitions.
3. **Once-Per-Floor Chain Parry:** Persist `parryUsedFloor` (`floorKey`) in `SaveManager`. Intercept BOTH `MC_PRE_PLAYER_COLLISION` and `MC_PRE_NPC_COLLISION` (`ENTITY_DARK_ESAU` vs `PLAYER_JACOB_B` holder), returning `true` to block Lost transformation without mutating player i-frames inside collision callbacks; rebound Esau away (`14.0` velocity), freeze/chain Esau for `90`f (3s) with `parryGraceUntil`, clear nearby enemy shots (`110` px), and grant deferred `30`f grace cooldown on next `MC_POST_PEFFECT_UPDATE`.

- [ ] **Step 1 (RED):** Write `tests/test_34_t_jacob.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Implement `scripts/items/tainted/34_t_jacob.lua`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run dual-profile full suite and commit.

---

### Task 9: Wire All 34/34 Modules, `test_e2e_phase3b.lua`, & Upgrade Release Artifacts to `v1.0.0`

**Files:**
- Modify: `main.lua` (add 7 Phase 3B modules -> 34/34, `VERSION = "1.0.0"`)
- Modify: `metadata.xml` (`<version>1.0.0</version>`)
- Modify: `tools/validate_mod.py` (`version = "1.0.0"`)
- Modify: `build.ps1` (add 7 Phase 3B files -> 94 required entries, `ApexRelics-v1.0.0.zip`)
- Modify: `tests/test_main_bootstrap.lua` (all 34 modules + `Version == "1.0.0"`)
- Create: `tests/test_e2e_phase3b.lua` (full 34/34 boot, all 7 Phase 3B pools/altars/base stats/EID/mechanics, Local Co-op isolation, T. Forgotten twin & T. Jacob transformation boundaries, Giantbook awakening, warm Continue)

- [ ] **Step 1 (RED):** Update `tests/test_main_bootstrap.lua` and create `tests/test_e2e_phase3b.lua`, watch fail.
- [ ] **Step 2 (GREEN):** Update `main.lua`, `metadata.xml`, `tools/validate_mod.py`, and `build.ps1`.
- [ ] **Step 3 (VERIFY & COMMIT):** Run `py -3 tools/validate_mod.py`, BOTH `--profile 1.0.12e --all` AND `--profile repentance_plus --all`, and `powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1`, then commit.
