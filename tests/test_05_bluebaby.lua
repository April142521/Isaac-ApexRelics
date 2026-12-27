local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.05_bluebaby"] = nil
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
    local CrownOfAsphyxia = require("scripts.items.normal.05_bluebaby")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    CrownOfAsphyxia.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    local player = T.CreatePlayer(playerType or PlayerType.PLAYER_BLUEBABY, opts)
    local relic = Registry.GetByKey("bluebaby")
    assert(relic ~= nil and relic.itemId > 0, "Expected Registry entry for bluebaby")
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
        Crown = CrownOfAsphyxia,
        player = player,
        relic = relic,
    }
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function forceRng(player, itemId, floatSeq)
    local idx = 0
    local fakeRng = {
        RandomFloat = function()
            idx = idx + 1
            return floatSeq[idx] ~= nil and floatSeq[idx] or floatSeq[#floatSeq] or 0.99
        end,
        RandomInt = function(_, max)
            idx = idx + 1
            local f = floatSeq[idx] ~= nil and floatSeq[idx] or floatSeq[#floatSeq] or 0
            if max <= 0 then
                return 0
            end
            return math.floor(f * max) % max
        end,
        Next = function()
            idx = idx + 1
            return idx
        end,
        GetSeed = function() return 55555 end,
        SetSeed = function() end,
    }
    player._itemRngs[itemId] = fakeRng
    player._dropRng = fakeRng
end

local function countHalfSoulHearts()
    return #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF_SOUL)
end

local function countCreepEffects()
    return #Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.PLAYER_CREEP_HOLYWATER_TRAIL, -1)
end

local function getFrostShards()
    local all = Isaac.FindByType(EntityType.ENTITY_TEAR, -1, -1)
    local shards = {}
    for _, tear in ipairs(all) do
        local data = tear:GetData()
        if data and data.ApexFrostShard == true then
            shards[#shards + 1] = tear
        end
    end
    return shards
end

local function spawnBlueFly(player, pos)
    return player:AddBlueFlies(1, pos or player.Position, nil)
end

local function assertPlainSaveData(tbl)
    for k, v in pairs(tbl) do
        assert(type(k) == "string" or type(k) == "number", "Non-plain save key type: " .. type(k))
        local tv = type(v)
        assert(tv == "number" or tv == "string" or tv == "boolean",
            "Save data field '" .. tostring(k) .. "' must be plain primitive, got " .. tv)
    end
end

local function captureRenderText(fn)
    local origRenderText = Isaac.RenderText
    local calls = {}
    Isaac.RenderText = function(text, x, y, r, g, b, a)
        calls[#calls + 1] = { text = text, x = x, y = y, r = r, g = g, b = b, a = a }
    end
    fn()
    Isaac.RenderText = origRenderText
    return calls
end

return {
    test_pure_helpers_soul_hearts_and_frost_chance = function()
        local env = setupEnv({ soulHearts = 0 })
        local p = env.player
        local C = env.Crown

        assert(C.GetSoulHeartCount(nil) == 0, "nil player must yield 0 soul hearts")
        assert(C.GetSoulHeartCount(p) == 0, "0 soul halves must yield 0")

        p:AddSoulHearts(1)
        assert(C.GetSoulHeartCount(p) == 0, "1 soul half must floor to 0")

        p:AddSoulHearts(1) -- 2
        assert(C.GetSoulHeartCount(p) == 1, "2 soul halves must yield 1")

        p:AddSoulHearts(3) -- 5
        assert(C.GetSoulHeartCount(p) == 2, "5 soul halves must floor to 2")

        p:AddSoulHearts(11) -- 16
        assert(C.GetSoulHeartCount(p) == 8, "16 soul halves must yield 8")

        assert(approxEqual(C.GetFrostSplitChance(nil), 0.0))
        assert(approxEqual(C.GetFrostSplitChance(-3), 0.0))
        assert(approxEqual(C.GetFrostSplitChance(0), 0.0))
        assert(approxEqual(C.GetFrostSplitChance(3), 0.24))
        assert(approxEqual(C.GetFrostSplitChance(7), 0.56))
        assert(approxEqual(C.GetFrostSplitChance(8), 0.60))
        assert(approxEqual(C.GetFrostSplitChance(20), 0.60))
    end,

    test_poop_spawn_and_destroy_latch_strictly_once = function()
        local env = setupEnv({ soulHearts = 6, damage = 4.0 })
        local p = env.player

        -- Room-gen poop before MC_POST_NEW_ROOM (via AddPoop) must NOT trigger
        local roomGenPoop = T.AddPoop(Vector(160, 200))
        -- Baseline already-destroyed poop
        local oldDestroyedPoop = T.SetGridEntity(20, GridEntityType.GRID_POOP, { state = 1000 })
        oldDestroyedPoop.ToPoop = function(self) return self end
        oldDestroyedPoop.Destroy = function() return false end

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(p:GetNumBlueFlies() == 0, "Room entry baseline poops must not spawn blue flies")
        assert(countCreepEffects() == 0, "Room entry baseline poops must not spawn asphyxia zones")

        -- Re-updating baseline intact & already-destroyed poops must NOT trigger
        T.TriggerPoopUpdate(roomGenPoop)
        T.TriggerPoopUpdate(oldDestroyedPoop)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        assert(p:GetNumBlueFlies() == 0, "Baseline updates must not trigger spawn or destroy")
        assert(countCreepEffects() == 0, "Baseline updates must not spawn zones")

        -- Review Focus #4: mid-room poop spawn triggers ONCE even with follow-up updates
        local midPoop = T.AddPoop(Vector(280, 240))
        assert(p:GetNumBlueFlies() == 2, "Mid-room poop spawn must summon exactly 2 blue flies")
        assert(countCreepEffects() == 1, "Mid-room poop spawn must create 1 asphyxia zone")

        T.TriggerPoopUpdate(midPoop)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        T.FireCallback(ModCallbacks.MC_POST_GRID_ENTITY_SPAWN, GridEntityType.GRID_POOP, midPoop)
        assert(p:GetNumBlueFlies() == 2, "Duplicate spawn/update events must NOT re-trigger spawned latch")
        assert(countCreepEffects() == 1, "Duplicate spawn/update events must NOT spawn extra zones")

        local data = env.SaveManager.GetRelicData(p, "bluebaby")
        assert((data.poopsDestroyed or 0) == 0, "Spawning poop must NOT increment poopsDestroyed")

        -- Destroying mid-room poop triggers ONCE even across POOP_UPDATE + POST_UPDATE repeats
        midPoop:Destroy(true)
        T.TriggerPoopUpdate(midPoop)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        T.TriggerPoopUpdate(midPoop)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        assert(p:GetNumBlueFlies() == 4, "Destroying poop must summon 2 more blue flies (total 4)")
        assert(countCreepEffects() == 2, "Destroying poop must spawn 1 more asphyxia zone (total 2)")
        assert(data.poopsDestroyed == 1, "Destroying poop must increment poopsDestroyed to 1 strictly once")

        -- Leaving and re-entering room with already-destroyed poop (State >= 1000) must NOT re-trigger
        T.FireCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, nil)
        T.ClearRoomEntities()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.TriggerPoopUpdate(midPoop)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        assert(p:GetNumBlueFlies() == 0, "Room re-entry with State >= 1000 poop must NOT re-trigger")
        assert(countCreepEffects() == 0, "Room re-entry with State >= 1000 poop must NOT spawn zones")
        assert(data.poopsDestroyed == 1, "Room re-entry must NOT re-increment poopsDestroyed")

        -- Mid-room poop placed directly without MC_POST_GRID_ENTITY_SPAWN is caught by MC_POST_UPDATE scan once
        local scanPoop = T.SetGridEntity(50, GridEntityType.GRID_POOP, { state = 0 })
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        assert(p:GetNumBlueFlies() == 2, "MC_POST_UPDATE scan must catch new mid-room poop once")
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        assert(p:GetNumBlueFlies() == 2, "Repeated MC_POST_UPDATE scan must stay latched")
        assert(scanPoop.State == 0)
    end,

    test_asphyxia_zone_damage_slow_expiry_no_recursion_and_render = function()
        local env = setupEnv({ soulHearts = 4, damage = 10.0 })
        local p = env.player
        p.Position = Vector(280, 240)

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        local zonePos = Vector(280, 240)
        T.AddPoop(zonePos)

        local creeps = Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.PLAYER_CREEP_HOLYWATER_TRAIL, -1)
        assert(#creeps == 1, "Expected 1 PLAYER_CREEP_HOLYWATER_TRAIL visual effect")
        assert(creeps[1].CollisionDamage == 0, "Visual creep must have CollisionDamage = 0 so zone owns damage ticks")
        assert(creeps[1].Timeout == 150, "Visual creep Timeout must be 150 frames")

        local inside = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280 + 50, 240), 100)
        local outside = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280 + 100, 240), 100)

        local insideHits = 0
        local playerHits = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            if ent == inside then
                insideHits = insideHits + 1
            elseif ent == p then
                playerHits = playerHits + 1
            end
        end)

        -- Run 14 frames: no tick yet
        for _ = 1, 14 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        end
        assert(approxEqual(inside.HitPoints, 100), "Zone must wait until frame 15 for first tick")

        -- Frame 15: 1 tick of 10.0 * 0.45 = 4.5 + slowing
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        assert(approxEqual(inside.HitPoints, 95.5), "Expected HP 95.5 after 1st tick, got " .. tostring(inside.HitPoints))
        assert(insideHits == 1, "Tick must apply exactly 1 non-recursive hit")
        assert(inside:HasEntityFlags(EntityFlag.FLAG_SLOW), "Zone must apply AddSlowing to enemy inside radius")
        assert(approxEqual(outside.HitPoints, 100), "Enemy outside radius 78 must be unharmed")
        assert(not outside:HasEntityFlags(EntityFlag.FLAG_SLOW), "Enemy outside radius 78 must not be slowed")
        assert(playerHits == 0, "Asphyxia Zone must never hurt the player")

        -- Verify render skips RENDER_WATER_REFLECT and applies scroll offset subtraction
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        local reflectCalls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        assert(#reflectCalls == 0, "Asphyxia Zone overlay must skip RENDER_WATER_REFLECT")

        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.SetRenderScrollOffset(Vector(25, 10))
        local normalCalls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        assert(#normalCalls >= 1, "Asphyxia Zone overlay must render on RENDER_NORMAL")
        assert(math.abs(normalCalls[1].x - (zonePos.X - 25)) < 40, "Zone render X must subtract scroll offset")
        assert(math.abs(normalCalls[1].y - (zonePos.Y - 10)) < 40, "Zone render Y must subtract scroll offset")

        -- Advance remaining 135 frames (total 150 frames = 10 ticks of 4.5 = 45.0 damage)
        for _ = 1, 135 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        end
        assert(approxEqual(inside.HitPoints, 55.0), "Expected HP 55.0 after 10 ticks (150 frames), got " .. tostring(inside.HitPoints))
        assert(insideHits == 10, "Expected 10 total ticks over 150 frames, got " .. tostring(insideHits))

        -- Advance 30 more frames past expiry: no additional damage
        for _ = 1, 30 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
        end
        assert(approxEqual(inside.HitPoints, 55.0), "Expired zone must deal no further damage")
    end,

    test_every_3_poops_reward_and_eternal_guardian_cap_and_behavior = function()
        local env = setupEnv({ soulHearts = 6, damage = 4.0 })
        local p = env.player
        p.Position = Vector(320, 280)
        local data = env.SaveManager.GetRelicData(p, "bluebaby")

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)

        local function destroyOnePoop(gridIdx)
            local poop = T.SetGridEntity(gridIdx, GridEntityType.GRID_POOP, { state = 0 })
            poop.ToPoop = function(self) return self end
            poop.Destroy = function() return Game():GetRoom():DestroyGrid(gridIdx, true) end
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil) -- latch spawn
            poop:Destroy(true)
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil) -- latch destroy
        end

        -- 1st & 2nd poop destroyed: no reward yet
        destroyOnePoop(10)
        destroyOnePoop(11)
        assert(data.poopsDestroyed == 2)
        assert(countHalfSoulHearts() == 0)
        assert((data.eternalGuardians or 0) == 0)

        -- 3rd poop destroyed with soulHearts = 6 (<16) and RNG < 0.60 -> Half Soul Heart
        forceRng(p, env.relic.itemId, { 0.30 })
        destroyOnePoop(12)
        assert(data.poopsDestroyed == 3)
        assert(countHalfSoulHearts() == 1, "3rd poop with soulHearts < 16 and rng < 0.60 must spawn HEART_HALF_SOUL")
        assert((data.eternalGuardians or 0) == 0)

        -- 6th poop destroyed with soulHearts = 6 (<16) and RNG >= 0.60 -> Eternal Guardian #1
        forceRng(p, env.relic.itemId, { 0.75 })
        destroyOnePoop(13)
        destroyOnePoop(14)
        destroyOnePoop(15)
        assert(data.poopsDestroyed == 6)
        assert(countHalfSoulHearts() == 1, "rng >= 0.60 must summon guardian instead of heart")
        assert(data.eternalGuardians == 1, "Expected 1 eternal guardian")

        -- Verify guardian orbits, blocks enemy projectile, leaves friendly/CANT_HIT_PLAYER, hits on 20-frame cooldown, renders
        T.ClearRoomEntities()
        local enemyProj = T.SpawnProjectile(Vector(320 + 42, 280), Vector(-3, 0), nil)
        local cantHitProj = T.SpawnProjectile(Vector(320 + 42, 280), Vector(0, 3), nil, { projectileFlags = ProjectileFlags.CANT_HIT_PLAYER })
        local friendlyProj = T.SpawnProjectile(Vector(320 + 42, 280), Vector(0, -3), nil, { entityFlags = EntityFlag.FLAG_FRIENDLY })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320 + 42, 280), 100)

        local foeHits = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            if ent == foe then
                foeHits = foeHits + 1
            end
        end)

        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(not enemyProj:Exists(), "Eternal Guardian must Remove() nearby hostile enemy projectile")
        assert(cantHitProj:Exists(), "Eternal Guardian must leave CANT_HIT_PLAYER projectile alone")
        assert(friendlyProj:Exists(), "Eternal Guardian must leave FLAG_FRIENDLY projectile alone")
        assert(approxEqual(p.Damage, 4.75), "3 soul hearts should scale damage 4.0 -> 4.75, got " .. tostring(p.Damage))
        assert(approxEqual(foe.HitPoints, 100 - p.Damage * 2.5),
            "Guardian must deal player.Damage * 2.5 (11.875) contact damage, got HP " .. tostring(foe.HitPoints))
        assert(foeHits == 1, "Guardian contact hit must be non-recursive")

        -- Cooldown check: next 19 frames must NOT hit again even with foe directly on the guardian
        for _ = 1, 19 do
            local calls = captureRenderText(function()
                T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
            end)
            if #calls > 0 then
                foe.Position = Vector(calls[1].x, calls[1].y)
            end
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        end
        assert(foeHits == 1, "Guardian must respect 20-frame contact cooldown")

        -- Render check for guardian
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end) == 0, "Eternal Guardian must skip RENDER_WATER_REFLECT")
        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end) >= 1, "Eternal Guardian must render on RENDER_NORMAL")

        -- 9th poop destroyed with soulHearts = 16 (>=16) and RNG < 0.60 -> Eternal Guardian #2
        p:AddSoulHearts(10) -- 6 -> 16
        forceRng(p, env.relic.itemId, { 0.05 })
        destroyOnePoop(16)
        destroyOnePoop(17)
        destroyOnePoop(18)
        assert(data.eternalGuardians == 2, "soulHearts >= 16 must summon Eternal Guardian even when rng < 0.60")
        assert(countHalfSoulHearts() == 0, "No extra half soul heart when soulHearts >= 16 and guardians < 6")

        -- Reach cap of 6 guardians, then verify next 3rd poop forces HEART_HALF_SOUL and stays capped at 6
        local nextIdx = 20
        for target = 3, 6 do
            forceRng(p, env.relic.itemId, { 0.90 })
            for _ = 1, 3 do
                destroyOnePoop(nextIdx)
                nextIdx = nextIdx + 1
            end
            assert(data.eternalGuardians == target, "Expected guardian count " .. tostring(target))
        end

        forceRng(p, env.relic.itemId, { 0.95 }) -- even with rng >= 0.60 and soulHearts == 16
        for _ = 1, 3 do
            destroyOnePoop(nextIdx)
            nextIdx = nextIdx + 1
        end
        assert(data.eternalGuardians == 6, "Eternal Guardians must cap at 6")
        assert(countHalfSoulHearts() == 1, "At max 6 guardians, 3rd poop must spawn HEART_HALF_SOUL")

        -- Persistence: only plain primitives in SaveManager, survives Save & Continue, resets on fresh run
        assertPlainSaveData(data)
        local expectedDestroyed = data.poopsDestroyed
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local loaded = env.SaveManager.GetRelicData(p, "bluebaby")
        assert(loaded.poopsDestroyed == expectedDestroyed, "Save & Continue must preserve poopsDestroyed")
        assert(loaded.eternalGuardians == 6, "Save & Continue must preserve eternalGuardians")

        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local fresh = env.SaveManager.GetRelicData(p, "bluebaby")
        assert((fresh.poopsDestroyed or 0) == 0, "Fresh run must reset poopsDestroyed")
        assert((fresh.eternalGuardians or 0) == 0, "Fresh run must reset eternalGuardians")
    end,

    test_soul_heart_scaling_piercing_frost_shards_no_resplit_and_blue_fly_bonus = function()
        local env = setupEnv({ soulHearts = 0, damage = 4.0 })
        local p = env.player

        -- 0 soul hearts: no piercing, no bonus damage
        p.Damage = 4.0
        p.TearFlags = 0
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_TEARFLAG)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 4.0), "0 soul hearts must grant +0 damage")
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == 0, "0 soul hearts must not grant TEAR_PIERCING")

        -- 8 soul halves (4 soul hearts): TEAR_PIERCING + 1.0 damage (0.25 * 4)
        p:AddSoulHearts(8)
        p.Damage = 4.0
        p.TearFlags = 0
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_TEARFLAG)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 5.0), "4 soul hearts must grant +1.0 damage, got " .. tostring(p.Damage))
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == TearFlags.TEAR_PIERCING, "soulCount >= 1 must grant TEAR_PIERCING")

        -- Tear hit spawns 2 airborne frost shards (Height == -23.75) when rng < 0.32
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 200)
        local mainTear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 5.0 })
        forceRng(p, env.relic.itemId, { 0.10 })
        foe:TakeDamage(5.0, 0, { Entity = mainTear }, 0)

        local shards = getFrostShards()
        assert(#shards == 2, "Player tear hit must spawn 2 frost shards, got " .. tostring(#shards))
        for _, s in ipairs(shards) do
            assert(approxEqual(s.Height, -23.75), "Frost shard must be airborne with Height == -23.75, got " .. tostring(s.Height))
            assert(approxEqual(s.FallingSpeed, 0), "Frost shard FallingSpeed must be 0")
            assert(s:HasTearFlags(TearFlags.TEAR_FREEZE), "Frost shard must have TEAR_FREEZE")
            assert(s:HasTearFlags(TearFlags.TEAR_PIERCING), "Frost shard must have TEAR_PIERCING")
            assert(approxEqual(s.CollisionDamage, p.Damage * 0.55), "Frost shard damage must be 0.55 * player.Damage")
            assert(s:GetData().ApexFrostShard == true, "Frost shard must be tagged ApexFrostShard = true")
        end

        -- Review Focus #1: frost shard hitting enemy with rng = 0.0 MUST NEVER re-split!
        forceRng(p, env.relic.itemId, { 0.0 })
        foe:TakeDamage(shards[1].CollisionDamage, 0, { Entity = shards[1] }, 0)
        assert(#getFrostShards() == 2, "Frost shard must NEVER recursively re-split into more shards!")

        -- Player BLUE_FLY hit: +12% * 4 = +48% damage (10 -> 14.8) in 1 non-recursive hit + frost burst (rng < 0.24)
        local fly = spawnBlueFly(p, foe.Position)
        local flyHits = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent, _, _, source)
            if ent == foe and source and source.Entity == fly then
                flyHits = flyHits + 1
            end
        end)
        local hpBefore = foe.HitPoints
        forceRng(p, env.relic.itemId, { 0.10 })
        foe:TakeDamage(10.0, 0, { Entity = fly }, 0)
        assert(flyHits == 1, "BLUE_FLY bonus damage must apply in 1 non-recursive hit, got " .. tostring(flyHits))
        assert(approxEqual(hpBefore - foe.HitPoints, 14.8),
            "Expected 14.8 damage from BLUE_FLY at 4 soul hearts, got " .. tostring(hpBefore - foe.HitPoints))
        assert(#getFrostShards() == 4, "BLUE_FLY frost burst must spawn 2 additional frost shards (total 4)")

        -- 28 soul halves (14 soul hearts): caps at 12 -> +3.0 damage, +144% (2.44x) fly damage
        p:AddSoulHearts(20) -- 8 -> 28
        p.Damage = 4.0
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 7.0), "14 soul hearts damage bonus must cap at +3.0 (12 souls), got " .. tostring(p.Damage))

        local hpBeforeCap = foe.HitPoints
        forceRng(p, env.relic.itemId, { 0.99 })
        foe:TakeDamage(10.0, 0, { Entity = fly }, 0)
        assert(approxEqual(hpBeforeCap - foe.HitPoints, 24.4),
            "BLUE_FLY damage mult must cap at 2.44x (12 souls), got " .. tostring(hpBeforeCap - foe.HitPoints))

        -- In-place REPENTOGON table return: single MC_ENTITY_TAKE_DMG dispatch & later cancel stops damage
        local flyPreHits = 0
        local cancelFly = true
        env.mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent)
            if ent == foe then
                flyPreHits = flyPreHits + 1
                if cancelFly then
                    return false
                end
            end
            return nil
        end)
        local hpBeforeCancel = foe.HitPoints
        assert(foe:TakeDamage(10.0, 0, { Entity = fly }, 0) == false, "Later cancel must stop blue-fly scaled damage")
        assert(flyPreHits == 1, "BLUE_FLY scaling must NOT re-dispatch MC_ENTITY_TAKE_DMG, got " .. tostring(flyPreHits))
        assert(approxEqual(foe.HitPoints, hpBeforeCancel), "Cancelled blue-fly hit must deal 0 damage")
    end,

    test_guardian_rehits_after_20_frame_cooldown = function()
        local env = setupEnv({ soulHearts = 16, damage = 4.0 })
        local p = env.player
        p.Position = Vector(320, 280)
        local data = env.SaveManager.GetRelicData(p, "bluebaby")
        data.eternalGuardians = 1

        -- Test across exact orbit progression on frame 1 and frame 21
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320 + 42, 280), 200)
        local hits = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            if ent == foe then
                hits = hits + 1
            end
        end)

        -- First update (frame 1): hits enemy near orbit
        T.AdvanceFrames(1)
        foe.Position = Vector(320 + math.cos(math.rad(4)) * 42, 280 + math.sin(math.rad(4)) * 42)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        -- Fallback tolerant check if orbit starts at angle 0 before increment or after:
        if hits == 0 then
            foe.Position = Vector(320 + 42, 280)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        end
        assert(hits == 1, "Guardian must hit enemy on initial contact")

        -- Advance 20 frames (on 20th frame after hit, guardian can hit again!)
        T.AdvanceFrames(20)
        -- Place enemy right on player's orbit circle around any angle? Better: read exact screen pos via render or check distance <= 42
        local lastRender = nil
        captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        local calls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        if #calls > 0 then
            lastRender = calls[1]
        end
        assert(lastRender ~= nil, "Expected guardian render position")
        -- Advance 1 more update with foe placed at guardian's predicted position (step around small offset)
        foe.Position = Vector(lastRender.x, lastRender.y)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        if hits == 1 then
            -- One step later in case orbit stepped just past 24px or render glyph offset
            calls = captureRenderText(function()
                T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
            end)
            foe.Position = Vector(calls[1].x, calls[1].y)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        end
        assert(hits == 2, "Guardian must hit again after 20-frame cooldown expires")
    end,

    test_non_holder_unaffected_and_idempotent_init = function()
        local env = setupEnv({ soulHearts = 10, damage = 4.0 }, true) -- skipRelic
        local p = env.player

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.AddPoop(Vector(280, 240))
        assert(p:GetNumBlueFlies() == 0, "Non-holder must not spawn blue flies on poop spawn")
        assert(countCreepEffects() == 0, "Non-holder must not spawn asphyxia zones")

        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_TEARFLAG)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 4.0), "Non-holder must not receive soul heart damage scaling")
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == 0, "Non-holder must not receive TEAR_PIERCING")

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 100)
        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 4.0 })
        forceRng(p, env.relic.itemId, { 0.0 })
        foe:TakeDamage(4.0, 0, { Entity = tear }, 0)
        assert(#getFrostShards() == 0, "Non-holder tears must not spawn frost shards")

        local fly = spawnBlueFly(p, foe.Position)
        local hpBefore = foe.HitPoints
        foe:TakeDamage(10.0, 0, { Entity = fly }, 0)
        assert(approxEqual(hpBefore - foe.HitPoints, 10.0), "Non-holder BLUE_FLY must not get bonus damage")
        assert(#getFrostShards() == 0, "Non-holder BLUE_FLY must not spawn frost shards")

        -- Idempotent Init check with relic equipped
        T.ClearRoomEntities()
        p:AddCollectible(env.relic.itemId, 0, true)
        env.Crown.Init(env.mod, env.ctx)
        env.Crown.Init(env.mod, env.ctx)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.AddPoop(Vector(200, 200))
        assert(p:GetNumBlueFlies() == 2, "Idempotent Init must not duplicate poop blue flies")
        assert(countCreepEffects() == 1, "Idempotent Init must not duplicate asphyxia zones")
    end,

    test_real_engine_new_room_before_post_game_started_preserves_baseline = function()
        local function setupWithoutGameStart()
            clearModules()
            T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
            local Compat = require("scripts.core.compat")
            local Registry = require("scripts.core.registry")
            local SaveManager = require("scripts.core.save_manager")
            local Utils = require("scripts.core.utils")
            local CrownOfAsphyxia = require("scripts.items.normal.05_bluebaby")
            local mod = RegisterMod("ApexRelics", 1)
            Registry.ResolveItemIds()
            SaveManager.Init(mod)
            CrownOfAsphyxia.Init(mod, {
                Compat = Compat,
                Registry = Registry,
                SaveManager = SaveManager,
                Utils = Utils,
            })
            local relic = Registry.GetByKey("bluebaby")
            local player = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY, { soulHearts = 6, damage = 4.0 })
            player:AddCollectible(relic.itemId, 0, true)
            return player, SaveManager
        end

        for _, isContinued in ipairs({ false, true }) do
            local label = isContinued and "Save & Continue (true)" or "Fresh run (false)"
            local p, SaveManager = setupWithoutGameStart()

            -- Baseline room poops (one intact, one already destroyed) present on room entry
            local baseIntact = T.SetGridEntity(18, GridEntityType.GRID_POOP, { state = 0 })
            baseIntact.ToPoop = function(self) return self end
            baseIntact.Destroy = function() return Game():GetRoom():DestroyGrid(18, true) end
            local baseDestroyed = T.SetGridEntity(19, GridEntityType.GRID_POOP, { state = 1000 })
            baseDestroyed.ToPoop = function(self) return self end
            baseDestroyed.Destroy = function() return false end

            -- Real Isaac startup/continue order: MC_POST_NEW_ROOM BEFORE MC_POST_GAME_STARTED
            T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
            T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, isContinued)

            -- Baseline poops must still NOT trigger on updates
            T.TriggerPoopUpdate(baseIntact)
            T.TriggerPoopUpdate(baseDestroyed)
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
            assert(p:GetNumBlueFlies() == 0, label .. ": baseline poops must not spawn flies")
            assert(countCreepEffects() == 0, label .. ": baseline poops must not spawn zones")

            -- Mid-room poop spawn in starting/continued room MUST trigger immediately (no room transition needed)
            local midPoop = T.AddPoop(Vector(280, 240))
            assert(p:GetNumBlueFlies() == 2, label .. ": mid-room poop spawn must summon 2 blue flies")
            assert(countCreepEffects() == 1, label .. ": mid-room poop spawn must create 1 asphyxia zone")

            -- Mid-room poop destroy MUST trigger immediately and increment poopsDestroyed
            midPoop:Destroy(true)
            T.TriggerPoopUpdate(midPoop)
            T.FireCallback(ModCallbacks.MC_POST_UPDATE, nil)
            assert(p:GetNumBlueFlies() == 4, label .. ": poop destroy must summon 2 more blue flies")
            assert(countCreepEffects() == 2, label .. ": poop destroy must create 1 more asphyxia zone")
            local data = SaveManager.GetRelicData(p, "bluebaby")
            assert(data.poopsDestroyed == 1, label .. ": poop destroy must increment poopsDestroyed to 1")
        end
    end,
}
