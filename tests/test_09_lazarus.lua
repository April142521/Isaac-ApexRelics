local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.09_lazarus"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
end

local function setupEnv(playerOpts, skipRelic, playerType)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local ShroudOfRebirth = require("scripts.items.normal.09_lazarus")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    ShroudOfRebirth.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = {}
    if playerOpts ~= nil then
        for k, v in pairs(playerOpts) do
            if k == "pos" then
                opts.position = Vector(v[1], v[2])
            else
                opts[k] = v
            end
        end
    end
    local player = T.CreatePlayer(playerType or PlayerType.PLAYER_LAZARUS, opts)
    local relic = Registry.GetByKey("lazarus")
    assert(relic ~= nil and relic.itemId > 0, "Expected Registry entry for lazarus")
    if not skipRelic then
        player:AddCollectible(relic.itemId, 0, true)
    end

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
        Shroud = ShroudOfRebirth,
        player = player,
        relic = relic,
    }
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function countSound(soundId)
    local count = 0
    for _, entry in ipairs(T.GetSfxPlayed()) do
        if entry.id == soundId then
            count = count + 1
        end
    end
    return count
end

local function getTps(player)
    return 30.0 / math.max(0.01, player.MaxFireDelay + 1.0)
end

local function evalAllStats(player, base)
    player.Damage = base.damage or 3.5
    player.MaxFireDelay = base.maxFireDelay or 10
    player.MoveSpeed = base.moveSpeed or 1.0
    player.TearRange = base.tearRange or 260
    player.Luck = base.luck or 0
    player:AddCacheFlags(CacheFlag.CACHE_ALL)
    player:EvaluateItems()
end

return {
    test_pure_helpers_pick_highest_stat_and_effective_total_hp = function()
        local env = setupEnv()
        local Shroud = env.Shroud

        assert(Shroud.PickHighestStat(nil) == "damage", "nil snapshot must default to damage")
        assert(Shroud.PickHighestStat({
            damage = 3.5, tps = 2.73, speed = 1.0, range = 6.5, luck = 0,
        }) == "damage", "Tied baselines must pick damage")
        assert(Shroud.PickHighestStat({
            damage = 5.0, tps = 5.0, speed = 1.0, range = 6.5, luck = 0,
        }) == "tps", "Expected tps (5.0/2.73) to win")
        assert(Shroud.PickHighestStat({
            damage = 5.0, tps = 3.0, speed = 1.8, range = 6.5, luck = 1.0,
        }) == "speed", "Expected speed (1.8/1.0) to win")
        assert(Shroud.PickHighestStat({
            damage = 5.0, tps = 3.0, speed = 1.2, range = 13.0, luck = 1.0,
        }) == "range", "Expected range (13.0/6.5) to win")
        assert(Shroud.PickHighestStat({
            damage = 5.0, tps = 3.0, speed = 1.2, range = 9.0, luck = 5.0,
        }) == "luck", "Expected luck (5.0/2.0) to win")

        assert(Shroud.GetEffectiveTotalHp(nil) == 0, "nil player must have 0 effective HP")

        local pRedSoul = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { maxHearts = 4, hearts = 3, soulHearts = 2, boneHearts = 0 })
        assert(Shroud.GetEffectiveTotalHp(pRedSoul) == 5, "Expected 3 red + 2 soul = 5")

        local pEmptyBone = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, { maxHearts = 0, hearts = 0, soulHearts = 0, boneHearts = 2 })
        assert(Shroud.GetEffectiveTotalHp(pEmptyBone) == 2, "Expected 2 empty bone hearts to equal 2 hits")

        local pSingleEmptyBone = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, { maxHearts = 0, hearts = 0, soulHearts = 0, boneHearts = 1 })
        assert(Shroud.GetEffectiveTotalHp(pSingleEmptyBone) == 1, "Expected 1 empty bone heart to equal 1 hit")

        local pFilledBone = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, { maxHearts = 0, hearts = 2, soulHearts = 0, boneHearts = 1 })
        assert(Shroud.GetEffectiveTotalHp(pFilledBone) == 3, "Expected 1 filled bone heart (hearts=2, bone=1) to equal 3 (non-lethal on 2 dmg)")

        local pMixedBone = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { maxHearts = 4, hearts = 5, soulHearts = 1, boneHearts = 2 })
        -- hearts (5) + soulHearts (1) + boneHearts (2) = 8 survival buffer against single hits
        assert(Shroud.GetEffectiveTotalHp(pMixedBone) == 8, "Expected 5 hearts + 1 soul + 2 bone = 8")
    end,

    test_non_lethal_fake_and_holy_mantle_hits_do_not_consume_shield = function()
        local env = setupEnv({ pos = { 200, 200 }, maxHearts = 6, hearts = 2, soulHearts = 0, damage = 4.0 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "lazarus")
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 200), 100)
        local proj = T.SpawnProjectile(Vector(250, 200), Vector(0, 0), nil)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(data.shroudShieldReady == true, "Shroud Shield must start ready on pickup")

        -- Non-lethal hit (1 < 2)
        local resNonLethal = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 1, 0, { Entity = foe }, 0)
        assert(resNonLethal == nil, "Non-lethal hit must not be cancelled")
        assert(data.shroudShieldReady == true, "Non-lethal hit must NOT consume Shroud Shield")
        assert(proj:Exists() == true and foe.HitPoints == 100, "Non-lethal hit must NOT trigger Death Ring")

        -- DAMAGE_FAKE lethal hit
        local resFake = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, DamageFlag.DAMAGE_FAKE, { Entity = foe }, 0)
        assert(resFake == nil, "DAMAGE_FAKE hit must be ignored")
        assert(data.shroudShieldReady == true, "DAMAGE_FAKE must NOT consume Shroud Shield")

        -- Holy Mantle active blocks lethal hit
        p:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE, false, 1)
        local resMantle = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, { Entity = foe }, 0)
        assert(resMantle == nil, "Holy Mantle-blocked lethal hit must NOT be intercepted by Shroud Shield")
        assert(data.shroudShieldReady == true, "Holy Mantle must preserve Shroud Shield")
        assert(proj:Exists() == true and foe.HitPoints == 100, "Holy Mantle block must NOT trigger Death Ring")
        assert(countSound(SoundEffect.SOUND_SUPERHOLY) == 0, "No SUPERHOLY sound when shield is unused")
        assert(data.rebirthBonuses.damage == 0, "No stat absorption when shield is unused")
        p:GetEffects():RemoveCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE, 1)

        -- Invincibility / active damage cooldown must preserve Shroud Shield
        p._invincible = true
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, { Entity = foe }, 0) == nil,
            "Invincible player hit must NOT trigger Shroud Shield")
        assert(data.shroudShieldReady == true, "IsInvincible() must preserve Shroud Shield")
        p._invincible = false

        p._damageCooldown = 30
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, { Entity = foe }, 0) == nil,
            "Hit during damage cooldown must NOT trigger Shroud Shield")
        assert(data.shroudShieldReady == true, "GetDamageCooldown() > 0 must preserve Shroud Shield")
        p._damageCooldown = nil

        p:SetMinDamageCooldown(30)
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, { Entity = foe }, 0) == nil,
            "Hit during SetMinDamageCooldown i-frames must NOT trigger Shroud Shield")
        assert(data.shroudShieldReady == true, "i-frames must preserve Shroud Shield")
        p._invulnFrames = 0

        -- Filled bone heart taking 2 damage empties bone fill and survives -> must NOT misfire Shroud Shield
        local boneEnv = setupEnv({ maxHearts = 0, hearts = 2, soulHearts = 0, boneHearts = 1 }, false, PlayerType.PLAYER_THEFORGOTTEN)
        local bp = boneEnv.player
        local bData = boneEnv.SaveManager.GetRelicData(bp, "lazarus")
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bp)
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, bp, 2, 0, nil, 0) == nil,
            "Filled bone heart taking 2 damage must NOT misfire Shroud Shield")
        assert(bData.shroudShieldReady == true, "Filled bone heart must preserve Shroud Shield on 2 dmg")

        -- Emptied bone heart taking 1 damage IS lethal -> triggers Shroud Shield
        bp._hearts = 0
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, bp, 1, 0, nil, 0) == false,
            "Empty bone heart taking 1 damage IS lethal and must trigger Shroud Shield")
        assert(bData.shroudShieldReady == false, "Empty bone heart lethal hit must consume Shroud Shield")
    end,

    test_lethal_hit_triggers_shroud_shield_death_ring_stat_absorption_and_no_recursion = function()
        local env = setupEnv({ pos = { 200, 200 }, maxHearts = 4, hearts = 1, soulHearts = 0, damage = 6.0 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "lazarus")

        local nearFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 200), 200) -- exact dist 220
        local farFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(421, 200), 200)  -- dist 221
        local friendly = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(240, 200), 200)
        friendly:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        local nearProj = T.SpawnProjectile(Vector(200, 420), Vector(0, 0), nil) -- exact dist 220
        local farProj = T.SpawnProjectile(Vector(200, 421), Vector(0, 0), nil)  -- dist 221
        local friendlyProj = T.SpawnProjectile(Vector(220, 200), Vector(0, 0), nil)
        friendlyProj:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        -- Record pre-hit snapshot (damage ratio 6.0/3.5 wins)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        -- Simulate enemy TakeDamage synchronously re-entering MC_PRE_PLAYER_TAKE_DMG & MC_POST_PLAYER_REVIVE
        local origTakeDmg = nearFoe.TakeDamage
        local reentered = false
        nearFoe.TakeDamage = function(self, ...)
            if not reentered then
                reentered = true
                T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 99, 0, { Entity = self }, 0)
                T.TriggerPlayerRevive(p)
            end
            return origTakeDmg(self, ...)
        end

        local expectedRingDmg = 6.0 * 3.5 + 25 -- 46.0
        local res = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 1, 0, { Entity = nearFoe }, 0)
        assert(res == false, "Lethal hit with Shroud Shield ready must return false")
        assert(data.shroudShieldReady == false, "Shroud Shield must be consumed")
        assert(p._invulnFrames >= 90, "Must grant >= 90 frames invincibility, got " .. tostring(p._invulnFrames))
        assert(p:GetHearts() == 3, "Expected +2 red hearts survival restore (1 -> 3), got " .. tostring(p:GetHearts()))

        assert(nearProj:Exists() == false, "Hostile projectile within 220 must be cleared")
        assert(farProj:Exists() == true, "Hostile projectile beyond 220 must be spared")
        assert(friendlyProj:Exists() == true, "Friendly projectile must be spared")

        assert(approxEqual(nearFoe.HitPoints, 200 - expectedRingDmg),
            "Expected single Death Ring hit (" .. tostring(expectedRingDmg) .. "), got hp " .. tostring(nearFoe.HitPoints))
        assert(farFoe.HitPoints == 200, "Enemy beyond 220 must be spared")
        assert(friendly.HitPoints == 200, "Friendly NPC must be spared")
        assert(countSound(SoundEffect.SOUND_SUPERHOLY) == 1, "SOUND_SUPERHOLY must play once (no recursion)")

        -- Damage ratio dominated -> +1 damage bonus (1.15x)
        assert(data.rebirthBonuses.damage == 1, "Expected 1 damage rebirth bonus")
        assert(approxEqual(p.Damage, 6.0 * 1.15), "Expected damage scaled to 1.15x (" .. tostring(6.0 * 1.15) .. "), got " .. tostring(p.Damage))

        -- Second lethal hit on the same floor is NOT cancelled
        local res2 = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 10, 0, { Entity = nearFoe }, 0)
        assert(res2 == nil, "Spent Shroud Shield must not cancel a second lethal hit on same floor")

        -- Soul-heart-only character gets +2 soul hearts instead of red hearts
        local soulEnv = setupEnv({ pos = { 200, 200 }, maxHearts = 0, hearts = 0, soulHearts = 1, boneHearts = 0, damage = 3.5 }, false, PlayerType.PLAYER_BLUEBABY)
        local sp = soulEnv.player
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, sp)
        local sRes = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, sp, 1, 0, nil, 0)
        assert(sRes == false, "Soul-heart-only holder must be saved by Shroud Shield")
        assert(sp:GetSoulHearts() == 3, "Expected +2 soul hearts (1 -> 3), got " .. tostring(sp:GetSoulHearts()))
    end,

    test_floor_refresh_and_all_five_stat_bonuses_in_cache = function()
        local env = setupEnv({ maxHearts = 4, hearts = 1, damage = 3.5, maxFireDelay = 10, moveSpeed = 1.0, tearRange = 260, luck = 0 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "lazarus")

        -- Spend shield on Floor 1
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, nil, 0) == false)
        assert(data.shroudShieldReady == false)

        -- New floor refreshes shield
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        assert(data.shroudShieldReady == true, "MC_POST_NEW_LEVEL must refresh shroudShieldReady")

        -- Another lethal hit on Floor 2 succeeds (previous floor i-frames have expired)
        p._invulnFrames = 0
        p._hearts = 1
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, nil, 0) == false)
        assert(data.shroudShieldReady == false)

        -- Verify all 5 stat formulas applied in MC_EVALUATE_CACHE
        data.rebirthBonuses = { damage = 2, tps = 1, speed = 2, range = 2, luck = 3 }
        evalAllStats(p, { damage = 4.0, maxFireDelay = 10, moveSpeed = 1.8, tearRange = 260, luck = 1.0 })
        assert(approxEqual(p.Damage, 4.0 * 1.30), "damage bonus mismatch: " .. tostring(p.Damage))
        assert(approxEqual(getTps(p), (30.0 / 11.0) + 0.75, 0.01), "tps bonus mismatch: " .. tostring(getTps(p)))
        assert(approxEqual(p.MoveSpeed, 2.0), "speed bonus must clamp at 2.0, got " .. tostring(p.MoveSpeed))
        assert(approxEqual(p.TearRange, 260 + 2 * 1.5 * 40), "range bonus mismatch: " .. tostring(p.TearRange))
        assert(approxEqual(p.Luck, 1.0 + 6.0), "luck bonus mismatch: " .. tostring(p.Luck))
    end,

    test_native_lazarus_revival_restores_container_once_via_callback_and_fallback = function()
        -- Path 1: explicit MC_POST_PLAYER_REVIVE + same-frame/next-frame MC_POST_PEFFECT_UPDATE
        local env1 = setupEnv({ pos = { 200, 200 }, maxHearts = 6, hearts = 6, damage = 3.5, luck = 6.0 }, false, PlayerType.PLAYER_LAZARUS)
        local p1 = env1.player
        local foe1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 200), 200)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p1)

        -- Engine performs native Lazarus revival (-2 MaxHearts, PLAYER_LAZARUS -> PLAYER_LAZARUS2)
        p1:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)
        p1:AddMaxHearts(-2)
        p1._hearts = 2
        T.TriggerPlayerRevive(p1)
        -- Duplicate callback on same frame + peffect update on same & next frames
        T.TriggerPlayerRevive(p1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p1)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p1)

        assert(p1:GetMaxHearts() == 6, "Sacrificed container must restore strictly once (4 -> 6), got " .. tostring(p1:GetMaxHearts()))
        assert(p1:GetHearts() == 4, "Restored container must grant +2 hearts (2 -> 4), got " .. tostring(p1:GetHearts()))
        assert(approxEqual(foe1.HitPoints, 200 - (3.5 * 3.5 + 25)), "Revival must trigger Death Ring once")
        assert(countSound(SoundEffect.SOUND_SUPERHOLY) == 1, "Revival SFX must play strictly once")
        local d1 = env1.SaveManager.GetRelicData(p1, "lazarus")
        assert(d1.rebirthBonuses.luck == 1, "Pre-death dominant stat (luck=6.0) must be absorbed once")

        -- Path 2: fallback detection WITHOUT MC_POST_PLAYER_REVIVE
        local env2 = setupEnv({ pos = { 200, 200 }, maxHearts = 6, hearts = 6, damage = 3.5, moveSpeed = 1.6 }, false, PlayerType.PLAYER_LAZARUS)
        local p2 = env2.player
        local foe2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280, 200), 200)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p2)

        p2:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)
        p2:AddMaxHearts(-2)
        p2._hearts = 2
        T.AdvanceFrames(2)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p2)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p2)

        assert(p2:GetMaxHearts() == 6, "Fallback revival must restore container once, got " .. tostring(p2:GetMaxHearts()))
        assert(p2:GetHearts() == 4, "Fallback revival must restore +2 hearts once, got " .. tostring(p2:GetHearts()))
        assert(approxEqual(foe2.HitPoints, 200 - (3.5 * 3.5 + 25)), "Fallback revival must trigger Death Ring once")
        local d2 = env2.SaveManager.GetRelicData(p2, "lazarus")
        assert(d2.rebirthBonuses.speed == 1, "Fallback revival must absorb speed once")
    end,

    test_persistence_roundtrip_dual_form_idempotent_init_and_error_recovery = function()
        local env = setupEnv({ pos = { 200, 200 }, maxHearts = 4, hearts = 1, damage = 5.0 }, false, PlayerType.PLAYER_LAZARUS)
        local p = env.player
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        -- Spend shield + absorb 1 damage bonus + swap to PLAYER_LAZARUS2
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 1, 0, nil, 0) == false)
        p:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)

        -- Save & Continue round-trip (real startup order: MC_POST_NEW_ROOM -> MC_POST_GAME_STARTED(true))
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        p.Damage = 5.0
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        local loadedData = env.SaveManager.GetRelicData(p, "lazarus")
        assert(loadedData.shroudShieldReady == false, "Spent shroudShieldReady=false must survive Save & Continue")
        assert(loadedData.rebirthBonuses.damage == 1, "rebirthBonuses must survive Save & Continue")

        -- First peffect update after continue resyncs CACHE_ALL without spurious revival
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.Damage, 5.0 * 1.15), "Loaded rebirthBonuses must resync CACHE_ALL on continue")

        -- Non-holder and puppet player are ignored
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_LAZARUS, { maxHearts = 2, hearts = 1 })
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, nonHolder, 1, 0, nil, 0) == nil)
        local puppet = T.CreatePlayer(PlayerType.PLAYER_LAZARUS, { maxHearts = 2, hearts = 1, parent = p })
        puppet:AddCollectible(env.relic.itemId, 0, true)
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, puppet, 1, 0, nil, 0) == nil)

        -- Double Init idempotency + error recovery for inDeathRing
        env.Shroud.Init(env.mod, env.ctx)
        env.Shroud.Init(env.mod, env.ctx)
        assert(env.SaveManager.GetRelicData(p, "lazarus").shroudShieldReady == false,
            "Double Init must not reset persisted spent shield")
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        local boomFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 200), 200)
        local origTakeDmg = boomFoe.TakeDamage
        local threw = false
        boomFoe.TakeDamage = function(self, ...)
            if not threw then
                threw = true
                error("simulated death ring error")
            end
            return origTakeDmg(self, ...)
        end
        p._invulnFrames = 0
        p._hearts = 1
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, nil, 0) == false)
        assert(threw == true, "Expected simulated error inside Death Ring")

        -- After new floor, shield refreshes and Death Ring executes again (proving inDeathRing reset)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        p._invulnFrames = 0
        p._hearts = 1
        boomFoe.HitPoints = 200
        assert(T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, p, 2, 0, nil, 0) == false)
        assert(boomFoe.HitPoints < 200, "inDeathRing must reset after pcall error so future Death Rings fire")
    end,

    test_dying_animation_preserves_pre_death_snapshot_before_revive = function()
        local env = setupEnv({ pos = { 200, 200 }, maxHearts = 6, hearts = 6, damage = 3.5, luck = 6.0 }, false)
        local p = env.player
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        -- Player enters dying animation (IsDead() == true) and peffect update ticks multiple frames before revive
        p._dead = true
        p:AddMaxHearts(-2)
        p._hearts = 0
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        -- Revive completes into PLAYER_LAZARUS2 with sacrificed container (-2 MaxHearts)
        p._dead = false
        p:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)
        p._hearts = 2
        T.TriggerPlayerRevive(p)

        assert(p:GetMaxHearts() == 6,
            "Pre-death maxHearts snapshot must survive dying animation ticks (4 -> 6), got " .. tostring(p:GetMaxHearts()))
        assert(p:GetHearts() == 4, "Restored container must grant +2 hearts (2 -> 4), got " .. tostring(p:GetHearts()))
        local data = env.SaveManager.GetRelicData(p, "lazarus")
        assert(data.rebirthBonuses.luck == 1, "Pre-death dominant stat (luck) must be absorbed once")
    end,

    test_cross_frame_revive_then_lazarus2_flip_does_not_double_fire = function()
        local env = setupEnv({ pos = { 200, 200 }, maxHearts = 6, hearts = 6, damage = 3.5, luck = 6.0 }, false)
        local p = env.player
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280, 200), 200)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        -- Frame F: MC_POST_PLAYER_REVIVE fires while GetPlayerType() still reports PLAYER_LAZARUS
        p:AddMaxHearts(-2)
        p._hearts = 2
        T.TriggerPlayerRevive(p)

        -- Frame F+1: PlayerType flip to PLAYER_LAZARUS2 becomes visible on MC_POST_PEFFECT_UPDATE
        T.AdvanceFrames(1)
        p:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        -- Frame F+2: steady update must remain silent
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        assert(p:GetMaxHearts() == 6,
            "Cross-frame revive + form flip must restore container strictly once (4 -> 6), got " .. tostring(p:GetMaxHearts()))
        assert(approxEqual(foe.HitPoints, 200 - (3.5 * 3.5 + 25)),
            "Cross-frame revive + form flip must trigger Death Ring strictly once, hp=" .. tostring(foe.HitPoints))
        assert(countSound(SoundEffect.SOUND_SUPERHOLY) == 1,
            "SOUND_SUPERHOLY must play strictly once across cross-frame revive + flip")
        local data = env.SaveManager.GetRelicData(p, "lazarus")
        assert(data.rebirthBonuses.luck == 1,
            "Cross-frame revive + form flip must absorb stat strictly once, got " .. tostring(data.rebirthBonuses.luck))
    end,

    test_jacob_and_esau_twin_isolation_preserves_snapshot_and_avoids_cache_churn = function()
        local env = setupEnv({ pos = { 200, 200 }, maxHearts = 6, hearts = 6, damage = 5.0, luck = 6.0 }, true)
        local jacob = env.player
        jacob:ChangePlayerType(PlayerType.PLAYER_JACOB)
        local esau = T.CreatePlayer(PlayerType.PLAYER_ESAU, { controllerIndex = 0, position = Vector(240, 200), maxHearts = 4, hearts = 4, damage = 3.5 })
        jacob._otherTwin = esau
        esau._otherTwin = jacob

        -- Only Jacob holds Shroud of Rebirth; both twins share SaveManager slotKey ("p0")
        jacob:AddCollectible(env.relic.itemId, 0, true)
        assert(env.SaveManager.GetPlayerSlotKey(jacob) == env.SaveManager.GetPlayerSlotKey(esau),
            "Test setup requires Jacob and Esau to share SaveManager slotKey")

        local data = env.SaveManager.GetRelicData(jacob, "lazarus")
        data.rebirthBonuses.damage = 1

        local cacheEvals = 0
        env.mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, player, flag)
            if player == jacob and flag == CacheFlag.CACHE_DAMAGE then
                cacheEvals = cacheEvals + 1
            end
        end)

        -- First tick syncs Jacob's CACHE_ALL once and records Jacob's pre-death snapshot
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, jacob)
        assert(cacheEvals == 1, "Initial sync must evaluate Jacob CACHE_DAMAGE once, got " .. tostring(cacheEvals))

        -- Esau's peffect update (non-holder sharing slotKey) must NOT wipe Jacob's state or churn CACHE_ALL
        for _ = 1, 3 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, esau)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, jacob)
        end
        assert(cacheEvals == 1, "Esau update must NOT trigger per-frame CACHE_ALL churn on Jacob, got " .. tostring(cacheEvals))

        -- Verify Jacob's pre-death snapshot survived Esau's update by reviving Jacob with -2 MaxHearts
        jacob:AddMaxHearts(-2)
        jacob._hearts = 2
        T.TriggerPlayerRevive(jacob)
        assert(jacob:GetMaxHearts() == 6,
            "Jacob's pre-death maxHearts snapshot must survive Esau's update (4 -> 6), got " .. tostring(jacob:GetMaxHearts()))
        assert(data.rebirthBonuses.luck == 1,
            "Jacob's pre-death dominant stat (luck=6.0) must survive Esau's update")
    end,
}