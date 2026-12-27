local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.11_lost"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.pool_manager"] = nil
    package.loaded["scripts.core.q5_vfx"] = nil
end

local function setupEnv(playerOpts)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local PoolManager = require("scripts.core.pool_manager")
    local Q5Vfx = require("scripts.core.q5_vfx")
    local LostRelic = require("scripts.items.normal.11_lost")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)
    Q5Vfx.Init(mod)
    PoolManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Q5Vfx = Q5Vfx,
    }
    LostRelic.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    if opts.holyMantle == nil then opts.holyMantle = 1 end
    local player = T.CreatePlayer(PlayerType.PLAYER_THELOST, opts)
    local lantern = Registry.GetByKey("lost")
    player:AddCollectible(lantern.itemId, 0, true)

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        LostRelic = LostRelic,
        player = player,
        lantern = lantern,
    }
end

local function countShards()
    local count = 0
    local shards = {}
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
        local data = ent:GetData()
        if data and data.ApexLostShard == true then
            count = count + 1
            shards[#shards + 1] = ent
        end
    end
    return count, shards
end

local function evalStats(player, baseDmg, baseDelay, baseSpeed)
    player.Damage = baseDmg or 3.5
    player.MaxFireDelay = baseDelay ~= nil and baseDelay or 10
    player.MoveSpeed = baseSpeed or 1.0
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_SPEED)
    player:EvaluateItems()
    return player.Damage, player.MaxFireDelay, player.MoveSpeed
end

local function setMantle(player, count)
    local effects = player:GetEffects()
    local cur = effects:GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE)
    if cur > count then
        effects:RemoveCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE, cur - count)
    elseif count > cur then
        effects:AddCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE, true, count - cur)
    end
end

return {
    test_module_contract_and_spectral_grant = function()
        local env = setupEnv()
        assert(env.LostRelic.Key == "lost", "Expected Key == 'lost'")
        assert(type(env.LostRelic.Init) == "function", "Expected Init function")
        assert(type(env.LostRelic._Internal) == "table", "Expected _Internal table")
        assert(type(env.LostRelic._Internal.OnTearPassThrough) == "function", "Expected _Internal.OnTearPassThrough")
        assert(type(env.LostRelic._Internal.OnMantleBreak) == "function", "Expected _Internal.OnMantleBreak")

        local player = env.player
        player.TearFlags = 0
        player:AddCacheFlags(CacheFlag.CACHE_TEARFLAG)
        player:EvaluateItems()
        assert((player.TearFlags & TearFlags.TEAR_SPECTRAL) == TearFlags.TEAR_SPECTRAL,
            "Expected Lantern of the Beyond to grant TEAR_SPECTRAL via CACHE_TEARFLAG")
    end,

    test_pass_through_rock_and_pit_escalate_and_spawn_non_recursive_shards = function()
        local env = setupEnv({ holyMantle = 0 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)

        local rockPos = room:GetGridPosition(32)
        local pitPos = room:GetGridPosition(33)
        local brokenRockPos = room:GetGridPosition(34)
        T.SetGridEntity(32, GridEntityType.GRID_ROCK, { state = 1 })
        T.SetGridEntity(33, GridEntityType.GRID_PIT, { state = 0 })
        T.SetGridEntity(34, GridEntityType.GRID_ROCK, { state = 2 })

        local tear = T.SpawnTear(rockPos, Vector(8, 0), player, {
            damage = 4.0,
            scale = 1.0,
            tearFlags = TearFlags.TEAR_SPECTRAL,
        })

        -- First pass over solid rock escalates damage, scale, homing, and spawns spectral homing shards
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, tear)
        local dmg1, scale1 = tear.CollisionDamage, tear.Scale
        local shards1, shardList1 = countShards()
        assert(dmg1 > 4.0, "Expected CollisionDamage to escalate over rock")
        assert(scale1 > 1.0, "Expected Scale to escalate over rock")
        assert(tear:HasTearFlags(TearFlags.TEAR_HOMING), "Expected TEAR_HOMING after rock pass-through")
        assert(shards1 >= 1, "Expected spectral shard sub-tears spawned on rock pass-through")
        for _, sh in ipairs(shardList1) do
            assert(sh:HasTearFlags(TearFlags.TEAR_SPECTRAL), "Expected shard to have TEAR_SPECTRAL")
            assert(sh:HasTearFlags(TearFlags.TEAR_HOMING), "Expected shard to have TEAR_HOMING")
            assert(sh.Height <= -20, "Expected spawned shard Height <= -20 (non-floor), got " .. tostring(sh.Height))
            assert(sh.FallingSpeed <= 0, "Expected spawned shard FallingSpeed <= 0, got " .. tostring(sh.FallingSpeed))
            -- Passing shards over rock must NOT spawn recursive shards
            T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, sh)
        end
        local shardsAfterShardTick = countShards()
        assert(shardsAfterShardTick == shards1, "Shard sub-tears must not spawn recursive shards")

        -- Low-height parent tear (Height=-5, positive FallingSpeed) still spawns airborne shards (Height=-23.75, FallingSpeed=0)
        local lowTear = T.SpawnTear(rockPos, Vector(8, 0), player, {
            damage = 4.0,
            scale = 1.0,
            height = -5,
            fallingSpeed = 4.0,
            tearFlags = TearFlags.TEAR_SPECTRAL,
        })
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, lowTear)
        local _, allShardsAfterLow = countShards()
        assert(#allShardsAfterLow == shards1 + 2, "Expected 2 shards from low-height parent tear")
        for i = shards1 + 1, #allShardsAfterLow do
            assert(allShardsAfterLow[i].Height <= -20, "Expected low-parent shard Height <= -20 (-23.75), got " .. tostring(allShardsAfterLow[i].Height))
            assert(allShardsAfterLow[i].FallingSpeed == 0, "Expected positive parent FallingSpeed clamped to 0")
        end
        shards1 = #allShardsAfterLow

        -- Same rock grid index on next tick must NOT re-escalate
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, tear)
        assert(tear.CollisionDamage == dmg1 and tear.Scale == scale1 and countShards() == shards1,
            "Same grid index must not escalate the same tear twice")

        -- Moving over a pit (distinct grid index) escalates again
        tear.Position = pitPos
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, tear)
        local dmg2, scale2 = tear.CollisionDamage, tear.Scale
        local shards2 = countShards()
        assert(dmg2 > dmg1, "Expected CollisionDamage to escalate further over pit")
        assert(scale2 > scale1, "Expected Scale to escalate further over pit")
        assert(shards2 > shards1, "Expected additional shards on pit pass-through")

        -- Destroyed rock (State == 2) must NOT trigger escalation
        tear.Position = brokenRockPos
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, tear)
        assert(tear.CollisionDamage == dmg2 and tear.Scale == scale2 and countShards() == shards2,
            "Destroyed rock must not trigger pass-through escalation")
    end,

    test_pass_through_enemies_deduplicates_and_caps_escalations = function()
        local env = setupEnv({ holyMantle = 0 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)

        local tear = T.SpawnTear(Vector(100, 200), Vector(10, 0), player, {
            damage = 5.0,
            scale = 1.0,
            tearFlags = TearFlags.TEAR_SPECTRAL | TearFlags.TEAR_PIERCING,
        })

        local enemies = {}
        for i = 1, 6 do
            enemies[i] = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(140 + i * 40, 200), 100)
        end

        -- Hit enemy #1 twice: only first hit escalates
        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, enemies[1], false)
        local dmgAfter1 = tear.CollisionDamage
        local shardsAfter1 = countShards()
        assert(dmgAfter1 > 5.0 and shardsAfter1 >= 1, "Expected escalation on enemy #1")

        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, enemies[1], false)
        assert(tear.CollisionDamage == dmgAfter1 and countShards() == shardsAfter1,
            "Same enemy must not escalate the same tear twice")

        -- Hit enemies #2..#4 (reaches cap of 4 total escalations)
        local prevDmg = dmgAfter1
        local prevShards = shardsAfter1
        for i = 2, 4 do
            T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, enemies[i], false)
            assert(tear.CollisionDamage > prevDmg, "Expected escalation on enemy #" .. i)
            assert(countShards() > prevShards, "Expected shards on enemy #" .. i)
            prevDmg = tear.CollisionDamage
            prevShards = countShards()
        end

        -- Enemies #5 and #6 must hit the per-tear escalation cap cleanly
        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, enemies[5], false)
        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, enemies[6], false)
        assert(tear.CollisionDamage == prevDmg and countShards() == prevShards,
            "Expected per-tear escalation cap to stop further damage/shard spawning after 4 escalations")

        -- Pre-oversized tear (> 3.0) must never be shrunk by clamping
        local bigTear = T.SpawnTear(Vector(100, 240), Vector(10, 0), player, {
            damage = 5.0,
            scale = 3.6,
            tearFlags = TearFlags.TEAR_SPECTRAL | TearFlags.TEAR_PIERCING,
        })
        env.LostRelic._Internal.OnTearPassThrough(bigTear, enemies[1], "enemy")
        assert(bigTear.Scale == 3.6, "Expected oversized tear scale >= 3.0 never to be shrunk")
        local shardsBeforeOther = countShards()
        assert(shardsBeforeOther == prevShards + 2, "Expected oversized holder tear to still spawn 2 shards")

        -- Non-holder tear must not escalate
        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local otherTear = T.SpawnTear(room:GetGridPosition(40), Vector(8, 0), other, {
            damage = 3.5,
            scale = 1.0,
            tearFlags = TearFlags.TEAR_SPECTRAL | TearFlags.TEAR_PIERCING,
        })
        T.SetGridEntity(40, GridEntityType.GRID_ROCK, { state = 1 })
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, otherTear)
        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, otherTear, enemies[1], false)
        assert(otherTear.CollisionDamage == 3.5 and otherTear.Scale == 1.0 and countShards() == shardsBeforeOther,
            "Non-holder tears must not escalate or spawn shards")

        -- Removal callback cleans tear tracking without error
        T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, tear.Type, tear)
    end,

    test_intact_mantle_opening_wave_fires_once_per_room_and_respects_direction = function()
        local env = setupEnv({ holyMantle = 1, damage = 6.0 })
        local player = env.player
        player.Position = Vector(320, 280)
        local room = Game():GetRoom()
        room:SetClear(false)

        local ahead = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 200)
        local behind = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(220, 280), 200)

        -- Enter uncleared room with Mantle intact -> armed
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)

        -- Shard tear must not consume or trigger the opening wave
        local shard = T.SpawnTear(player.Position, Vector(10, 0), player)
        shard:GetData().ApexLostShard = true
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, shard)
        assert(ahead.HitPoints == 200, "Shard sub-tear must not trigger or consume opening wave")

        -- First real fired tear releases opening spectral shockwave forward
        local tear1 = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear1)
        assert(ahead.HitPoints < 200, "Expected opening spectral wave to damage enemy ahead")
        assert(behind.HitPoints == 200, "Expected opening spectral wave to respect forward direction")
        assert(tear1:HasTearFlags(TearFlags.TEAR_SPECTRAL), "Expected fired tear to carry TEAR_SPECTRAL")

        -- Second fired tear in same room must NOT fire another wave
        local hpAfterWave = ahead.HitPoints
        local tear2 = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear2)
        assert(ahead.HitPoints == hpAfterWave, "Expected opening wave disarmed after first fired tear")

        -- Entering a cleared room does NOT arm opening wave
        room:SetClear(true)
        ahead.HitPoints = 200
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local tearClear = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tearClear)
        assert(ahead.HitPoints == 200, "Cleared room must not arm opening wave")

        -- Entering an uncleared room WITHOUT Mantle does NOT arm opening wave
        room:SetClear(false)
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local tearNoMantle = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tearNoMantle)
        assert(ahead.HitPoints == 200, "Room entry without Mantle must not arm opening wave")

        -- Breaking Mantle before firing first tear disarms opening wave
        setMantle(player, 1)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        local tearAfterBreak = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tearAfterBreak)
        assert(ahead.HitPoints == 200, "Breaking Mantle before first shot must disarm opening wave")

        -- Entering next uncleared room with Mantle restored via temp-effects callback re-arms once
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        setMantle(player, 1)
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS, nil, player)
        local tearRearmed = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tearRearmed)
        assert(ahead.HitPoints < 200, "Expected MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS to arm opening wave when Mantle restores")
    end,

    test_mantle_break_triggers_120_frame_nether_fury_and_clamps_stats = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)

        -- Baseline stats (no fury)
        local baseDmg, baseDelay, baseSpeed = evalStats(player, 5.0, 10, 0.9)
        assert(baseDmg == 5.0 and baseDelay == 10 and baseSpeed == 0.9, "Expected unchanged stats while Mantle intact")

        -- Break Mantle: 1 -> 0 detected on MC_POST_PEFFECT_UPDATE
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        local furyDmg, furyDelay, furySpeed = evalStats(player, 5.0, 10, 0.9)
        assert(math.abs(furyDmg - 10.0) < 1e-6, "Expected 2x damage during Nether Fury, got " .. tostring(furyDmg))
        assert(math.abs(furyDelay - 4.5) < 1e-6, "Expected 2x fire rate (MaxFireDelay 10 -> 4.5), got " .. tostring(furyDelay))
        assert(furySpeed > 0.9 and furySpeed <= 2.0, "Expected boosted MoveSpeed <= 2.0 during Nether Fury, got " .. tostring(furySpeed))

        -- Clamp checks: MaxFireDelay never above -0.75 cap violation or raised above incoming; MoveSpeed > 2.0 never shrunk
        local _, clampedDelay, cappedSpeed = evalStats(player, 5.0, -0.6, 1.5)
        assert(clampedDelay >= -0.75 and clampedDelay <= -0.6, "Expected MaxFireDelay clamped at -0.75 cap, got " .. tostring(clampedDelay))
        assert(cappedSpeed == 2.0, "Expected MoveSpeed capped at 2.0 when boosted from 1.5, got " .. tostring(cappedSpeed))

        local _, unraisedDelay, unshrunkSpeed = evalStats(player, 5.0, -1.0, 2.25)
        assert(unraisedDelay == -1.0, "Must never raise incoming MaxFireDelay < -0.75, got " .. tostring(unraisedDelay))
        assert(unshrunkSpeed == 2.25, "Must never shrink incoming MoveSpeed > 2.0, got " .. tostring(unshrunkSpeed))

        -- Still active after 119 ticks
        for _ = 1, 119 do
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end
        local stillFuryDmg = evalStats(player, 5.0, 10, 0.9)
        assert(math.abs(stillFuryDmg - 10.0) < 1e-6, "Expected Nether Fury still active at frame 119")

        -- Expires on 120th tick
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        local endDmg, endDelay, endSpeed = evalStats(player, 5.0, 10, 0.9)
        assert(endDmg == 5.0 and endDelay == 10 and endSpeed == 0.9,
            "Expected stats restored after 120-frame Nether Fury expires")

        -- Direct _Internal.OnMantleBreak also enters Nether Fury cleanly
        env.LostRelic._Internal.OnMantleBreak(player)
        local directDmg = evalStats(player, 4.0, 10, 1.0)
        assert(math.abs(directDmg - 8.0) < 1e-6, "Expected _Internal.OnMantleBreak to activate 2x Nether Fury")

        -- Non-holder Mantle break must not trigger Nether Fury
        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { holyMantle = 1 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, other)
        setMantle(other, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, other)
        local otherDmg = evalStats(other, 3.5, 10, 1.0)
        assert(otherDmg == 3.5, "Non-holder must not enter Nether Fury")
    end,

    test_three_kills_during_fury_reforges_mantle_once_per_room_and_resets_next_room = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)

        -- Break Mantle -> Nether Fury
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 0,
            "Expected Mantle at 0 after break")

        -- Kill 2 enemies (each Kill() fires both MC_POST_NPC_DEATH and MC_POST_ENTITY_KILL -> must dedup)
        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 280), 1)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(360, 280), 1)
        e1:Kill()
        e2:Kill()
        -- Duplicate kill event for e2 must not count as 3rd kill
        T.FireCallback(ModCallbacks.MC_POST_ENTITY_KILL, e2.Type, e2)
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 0,
            "Expected no Mantle reforge after only 2 unique kills (duplicate death ignored)")

        -- 3rd unique kill reforges 1 Holy Mantle shield + grants i-frames
        local e3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(370, 280), 1)
        e3:Kill()
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 1,
            "Expected Holy Mantle reforged after 3 kills during Nether Fury")
        assert(player:HasInvincibility() and player._invulnFrames >= 30,
            "Expected SetMinDamageCooldown(30) on Mantle reforge")

        -- Next tick must NOT false-trigger a Mantle break after reforge
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 1,
            "Expected reforged Mantle to stay intact on next tick")

        -- Second Mantle break in SAME room enters Nether Fury again, but cannot reforge even after 4 kills
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        local fury2Dmg = evalStats(player, 5.0, 10, 1.0)
        assert(math.abs(fury2Dmg - 10.0) < 1e-6, "Expected second Mantle break to still enter Nether Fury")

        for i = 1, 4 do
            local extra = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(380 + i * 10, 280), 1)
            extra:Kill()
        end
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 0,
            "Expected cap of 1 Mantle reforge per room")

        -- Entering a new room resets reforgedThisRoom and fury state cleanly
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local resetDmg = evalStats(player, 5.0, 10, 1.0)
        assert(resetDmg == 5.0, "Expected Nether Fury cleared on MC_POST_NEW_ROOM")

        setMantle(player, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        for i = 1, 3 do
            local nextRoomEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300 + i * 10, 220), 1)
            nextRoomEnemy:Kill()
        end
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 1,
            "Expected Mantle reforge available again after entering a new room")
    end,

    test_reused_ptr_hash_with_new_init_seed_counts_for_fury_kills_and_enemy_escalation = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)

        -- Break Mantle -> Nether Fury
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        -- Enemy #1 dies with _ptrHash = 7777, InitSeed = 2001
        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 280), 1, { seed = 2001 })
        e1._ptrHash = 7777
        e1:Kill()
        -- Duplicate death callback for enemy #1 (same _ptrHash + InitSeed) must still deduplicate
        T.FireCallback(ModCallbacks.MC_POST_ENTITY_KILL, e1.Type, e1)

        -- Enemy #2 reuses freed _ptrHash = 7777 with a new InitSeed = 2002
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(360, 280), 1, { seed = 2002 })
        e2._ptrHash = 7777
        e2:Kill()
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 0,
            "Expected no Mantle reforge after 2 unique kills")

        -- Enemy #3 completes the 3-kill reforge
        local e3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(370, 280), 1, { seed = 2003 })
        e3:Kill()
        assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == 1,
            "Expected enemy reusing freed _ptrHash with distinct InitSeed to count toward 3-kill Mantle reforge")

        -- Same composite identity key behavior applies to st.visitedEnemies during tear escalation
        local tear = T.SpawnTear(Vector(100, 200), Vector(10, 0), player, {
            damage = 4.0,
            scale = 1.0,
            tearFlags = TearFlags.TEAR_SPECTRAL | TearFlags.TEAR_PIERCING,
        })
        local hit1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(140, 200), 100, { seed = 3001 })
        hit1._ptrHash = 8888
        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, hit1, false)
        local dmg1 = tear.CollisionDamage
        local shards1 = countShards()
        assert(dmg1 > 4.0, "Expected first enemy hit to escalate tear")

        local hit2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(180, 200), 100, { seed = 3002 })
        hit2._ptrHash = 8888
        T.FireCallback(ModCallbacks.MC_PRE_TEAR_COLLISION, nil, tear, hit2, false)
        assert(tear.CollisionDamage > dmg1 and countShards() > shards1,
            "Expected second enemy reusing freed _ptrHash with distinct InitSeed to escalate tear")
    end,

    test_bridged_filled_pit_does_not_escalate_while_open_pit_does = function()
        local env = setupEnv({ holyMantle = 0 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)

        local filledPitPos = room:GetGridPosition(35)
        local openPitPos = room:GetGridPosition(36)
        T.SetGridEntity(35, GridEntityType.GRID_PIT, {
            state = 1,
            collisionClass = GridCollisionClass.COLLISION_NONE,
        })
        T.SetGridEntity(36, GridEntityType.GRID_PIT, {
            state = 0,
            collisionClass = GridCollisionClass.COLLISION_PIT,
        })

        local tear = T.SpawnTear(filledPitPos, Vector(8, 0), player, {
            damage = 4.0,
            scale = 1.0,
            tearFlags = TearFlags.TEAR_SPECTRAL,
        })

        -- Filled/bridged pit must NOT escalate or spawn shards
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, tear)
        assert(tear.CollisionDamage == 4.0 and tear.Scale == 1.0 and countShards() == 0,
            "Filled/bridged pit (State=1, COLLISION_NONE) must not escalate tear or spawn shards")

        -- Open pit must still escalate normally
        tear.Position = openPitPos
        T.FireCallback(ModCallbacks.MC_POST_TEAR_UPDATE, nil, tear)
        assert(tear.CollisionDamage > 4.0 and tear.Scale > 1.0 and countShards() == 2,
            "Open pit (State=0, COLLISION_PIT) must escalate tear and spawn shards")
    end,
}
