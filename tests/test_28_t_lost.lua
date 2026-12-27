local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.tainted.28_t_lost"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.pool_manager"] = nil
    package.loaded["scripts.core.q5_vfx"] = nil
end

local function setupEnv(playerOpts, opts)
    opts = opts or {}
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local PoolManager = require("scripts.core.pool_manager")
    local Q5Vfx = require("scripts.core.q5_vfx")
    local TLostRelic = require("scripts.items.tainted.28_t_lost")

    local mod = RegisterMod("Apex Relics", 1)
    if opts.savedData ~= nil then
        mod:SaveData(opts.savedData)
    end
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
    TLostRelic.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, opts.isContinued == true)

    local pOpts = playerOpts or {}
    if pOpts.holyMantle == nil then pOpts.holyMantle = 1 end
    local player = T.CreatePlayer(PlayerType.PLAYER_THELOST_B, pOpts)
    local relicDef = Registry.GetByKey("t_lost")
    player:AddCollectible(relicDef.itemId, 0, true)

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        TLostRelic = TLostRelic,
        player = player,
        relicDef = relicDef,
    }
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

local function evalStats(player, baseDmg, baseDelay)
    player.Damage = baseDmg ~= nil and baseDmg or 3.5
    player.MaxFireDelay = baseDelay ~= nil and baseDelay or 10
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
    player:EvaluateItems()
    return player.Damage, player.MaxFireDelay
end

local function clearRoom(roomType)
    local room = Game():GetRoom()
    room:SetType(roomType or RoomType.ROOM_DEFAULT)
    T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
    T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, RNG(), room:GetCenterPos())
end

local function findHolyCards()
    return Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_TAROTCARD, Card.CARD_HOLY)
end

return {
    test_module_contract_and_zero_stack_baseline = function()
        local env = setupEnv()
        assert(env.TLostRelic.Key == "t_lost", "Expected Key == 't_lost'")
        assert(type(env.TLostRelic.Init) == "function", "Expected Init function")
        assert(type(env.TLostRelic._Internal) == "table", "Expected _Internal table")
        assert(type(env.TLostRelic._Internal.OnRoomClear) == "function", "Expected _Internal.OnRoomClear")
        assert(type(env.TLostRelic._Internal.OnHolyShieldShatter) == "function", "Expected _Internal.OnHolyShieldShatter")

        local dmg, delay = evalStats(env.player, 4.0, 10)
        assert(dmg == 4.0 and delay == 10, "Expected unchanged baseline stats with 0 sanctity stacks")
    end,

    test_no_hit_stacking_normal_and_boss_rooms_scale_cache_stats = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")

        -- 1 normal combat room clear -> +1 stack, +1 streak
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(data.sanctityStacks == 1, "Expected +1 sanctityStack on normal room clear, got " .. tostring(data.sanctityStacks))
        assert(data.noHitStreak == 1, "Expected +1 noHitStreak on normal room clear, got " .. tostring(data.noHitStreak))
        local dmg1, delay1 = evalStats(player, 10.0, 10)
        assert(dmg1 > 10.0, "Expected damage multiplier > 1.0 after 1 stack, got " .. tostring(dmg1))
        assert(delay1 < 10, "Expected subtle fire-rate increase (lower MaxFireDelay) after 1 stack, got " .. tostring(delay1))

        -- 1 Boss room clear -> +3 stacks (total 4), +1 streak (total 2)
        clearRoom(RoomType.ROOM_BOSS)
        assert(data.sanctityStacks == 4, "Expected +3 sanctityStacks on Boss room clear (total 4), got " .. tostring(data.sanctityStacks))
        assert(data.noHitStreak == 2, "Expected +1 noHitStreak on Boss room clear (total 2), got " .. tostring(data.noHitStreak))
        local dmg4, delay4 = evalStats(player, 10.0, 10)
        assert(dmg4 > dmg1, "Expected higher damage multiplier at 4 stacks than 1 stack")
        assert(delay4 < delay1, "Expected faster fire rate at 4 stacks than 1 stack")

        -- DAMAGE_FAKE and zero-damage hits do NOT invalidate hitless credit
        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_DEFAULT)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, DamageFlag.DAMAGE_FAKE, nil, 0)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 0, 0, nil, 0)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, RNG(), room:GetCenterPos())
        assert(data.sanctityStacks == 5 and data.noHitStreak == 3,
            "DAMAGE_FAKE and amount<=0 must not cancel no-hit credit")

        -- Non-holder does not accumulate stacks
        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { holyMantle = 1 })
        env.TLostRelic._Internal.OnRoomClear(other, RoomType.ROOM_BOSS)
        local otherData = env.SaveManager.GetRelicData(other, "t_lost")
        assert((otherData.sanctityStacks or 0) == 0 and (otherData.noHitStreak or 0) == 0,
            "Non-holder must not gain sanctityStacks or noHitStreak")
    end,

    test_five_room_streak_drops_holy_card_on_floor_without_overwriting_held_card = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        player.Position = Vector(200, 260)
        local data = env.SaveManager.GetRelicData(player, "t_lost")

        player:SetCard(0, Card.CARD_FOOL)
        assert(player:GetCard(0) == Card.CARD_FOOL, "Setup failed: expected held CARD_FOOL")

        for i = 1, 4 do
            clearRoom(RoomType.ROOM_DEFAULT)
            assert(data.noHitStreak == i, "Expected streak == " .. i)
            assert(#findHolyCards() == 0, "Expected no Holy Card before 5th consecutive no-hit room")
        end

        -- 5th no-hit room resets streak to 0 and spawns CARD_HOLY on the floor at player position
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(data.noHitStreak == 0, "Expected noHitStreak reset to 0 after dropping Holy Card")
        assert(data.sanctityStacks == 5, "Expected 5 sanctityStacks after 5 normal clears")

        local cards = findHolyCards()
        assert(#cards == 1, "Expected exactly 1 CARD_HOLY dropped on floor, got " .. tostring(#cards))
        assert(cards[1].Type == EntityType.ENTITY_PICKUP
            and cards[1].Variant == PickupVariant.PICKUP_TAROTCARD
            and cards[1].SubType == Card.CARD_HOLY,
            "Expected PICKUP_TAROTCARD with CARD_HOLY subtype")
        assert(cards[1].Position.X == 200 and cards[1].Position.Y == 260,
            "Expected CARD_HOLY spawned at player's floor position")
        assert(player:GetCard(0) == Card.CARD_FOOL,
            "Floor Holy Card drop MUST NOT overwrite player's held card (CARD_FOOL)")

        -- Next 4 rooms do not drop another card; breaking shield at streak 4 resets streak to 0
        for _ = 1, 4 do
            clearRoom(RoomType.ROOM_DEFAULT)
        end
        assert(data.noHitStreak == 4)
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(data.noHitStreak == 0, "Expected shield shatter to reset noHitStreak from 4 to 0")

        setMantle(player, 1)
        for _ = 1, 4 do
            clearRoom(RoomType.ROOM_DEFAULT)
        end
        assert(#findHolyCards() == 1, "Expected no second Holy Card until a fresh 5-room streak completes")
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(#findHolyCards() == 2, "Expected second Holy Card after fresh 5-room streak")
        assert(player:GetCard(0) == Card.CARD_FOOL, "Held CARD_FOOL must remain untouched on second drop")
    end,

    test_shield_shatter_nova_halves_stacks_clears_projectiles_deals_true_damage_and_deduplicates = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")
        local room = Game():GetRoom()

        -- Accumulate 7 stacks (2 boss + 1 normal) and streak 3
        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(data.sanctityStacks == 7 and data.noHitStreak == 3)
        local dmgBefore = evalStats(player, 10.0, 10)

        -- Enter next uncleared combat room with Mantle intact (must NOT false-trigger shatter)
        room:SetType(RoomType.ROOM_DEFAULT)
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(data.sanctityStacks == 7 and data.noHitStreak == 3, "Room entry sync must not false-trigger shatter")

        -- Populate enemy projectiles, player tear, and active enemies
        local proj1 = T.SpawnProjectile(Vector(340, 280), Vector(-4, 0))
        local dieCalls = 0
        local origDie = proj1.Die
        proj1.Die = function(self)
            dieCalls = dieCalls + 1
            return origDie(self)
        end
        local proj2 = T.SpawnProjectile(Vector(290, 240), Vector(2, 4))
        local playerTear = T.SpawnTear(Vector(320, 250), Vector(0, -10), player)
        local enemy1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 5000)
        local enemy2 = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(200, 200), 5000, { isBoss = true })

        -- Same-frame shatter across MC_PRE_PLAYER_TAKE_DMG, MC_ENTITY_TAKE_DMG, and MC_POST_PEFFECT_UPDATE
        -- must execute the nova strictly ONCE!
        T.AdvanceFrames(10)
        T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, player, 1, 0, nil, 0)
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, 0, nil, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        assert(data.noHitStreak == 0, "Expected noHitStreak reset to 0 on shield shatter")
        assert(data.sanctityStacks == 3, "Expected sanctityStacks halved (math.floor(7 / 2) == 3), got " .. tostring(data.sanctityStacks))
        assert(not proj1:Exists() and not proj2:Exists(), "Expected all enemy projectiles removed by shatter nova")
        assert(dieCalls == 0, "Expected enemy projectiles cleared via Remove() directly, not Die()")
        assert(playerTear:Exists(), "Expected player tears NOT removed by shatter nova")

        local dmgTaken1 = 5000 - enemy1.HitPoints
        local dmgTaken2 = 5000 - enemy2.HitPoints
        assert(dmgTaken1 > 0 and dmgTaken1 == dmgTaken2, "Expected identical scaling true damage to all active enemies")
        assert(dmgTaken1 >= 100, "Expected massive true damage from nova consuming 4 stacks, got " .. tostring(dmgTaken1))
        assert(DamageFlag.DAMAGE_IGNORE_ARMOR == (1 << 30),
            "Expected DamageFlag.DAMAGE_IGNORE_ARMOR to equal Repentance bit 1 << 30")
        assert((enemy1._lastDamageFlags & DamageFlag.DAMAGE_IGNORE_ARMOR) == DamageFlag.DAMAGE_IGNORE_ARMOR,
            "Expected shatter nova to deal DAMAGE_IGNORE_ARMOR true damage")
        assert(player:HasInvincibility() and player._invulnFrames >= 90,
            "Expected 90 frames (3s) invincibility after shield shatter, got " .. tostring(player._invulnFrames))

        local dmgAfter = evalStats(player, 10.0, 10)
        assert(dmgAfter < dmgBefore, "Expected cached damage to drop after stacks halved")

        -- Clearing the room where shatter occurred must NOT add stacks or streak
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, RNG(), room:GetCenterPos())
        assert(data.sanctityStacks == 3 and data.noHitStreak == 0,
            "Clearing a room after shield shatter must not award no-hit stacks or streak")

        -- Higher consumed stacks must deal strictly higher nova damage than 0 consumed stacks
        local envZero = setupEnv({ holyMantle = 1 })
        local zeroEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 5000)
        envZero.TLostRelic._Internal.OnHolyShieldShatter(envZero.player)
        local zeroDmg = 5000 - zeroEnemy.HitPoints
        assert(zeroDmg > 0 and dmgTaken1 > zeroDmg,
            "Expected nova damage with 4 consumed stacks (" .. tostring(dmgTaken1) .. ") > 0 consumed stacks (" .. tostring(zeroDmg) .. ")")
    end,

    test_shatter_nova_reentrancy_guard_blocks_recursive_enemy_reflect = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")
        local mod = env.mod

        data.sanctityStacks = 10
        data.noHitStreak = 4

        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 5000)
        local reflectAttempts = 0
        local enemyHitCount = 0

        mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent)
            if ent == enemy then
                enemyHitCount = enemyHitCount + 1
                if reflectAttempts < 3 then
                    reflectAttempts = reflectAttempts + 1
                    -- Attempt recursion through all three shatter paths
                    T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, player, 1, 0, enemy, 0)
                    T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, 0, enemy, 0)
                    local res = env.TLostRelic._Internal.OnHolyShieldShatter(player)
                    assert(type(res) == "table" and res.triggered == false and res.reason == "reentrant",
                        "Expected direct re-entrant OnHolyShieldShatter call to be blocked")
                end
            end
        end, EntityType.ENTITY_GAPER)

        T.AdvanceFrames(5)
        local result = env.TLostRelic._Internal.OnHolyShieldShatter(player)
        assert(result.triggered == true, "Expected outer nova to succeed")
        assert(reflectAttempts == 1, "Expected reflect callback invoked only once during nova, got " .. tostring(reflectAttempts))
        assert(enemyHitCount == 1, "Expected enemy hit exactly once (no recursive nova), got " .. tostring(enemyHitCount))
        assert(data.sanctityStacks == 5, "Expected stacks halved exactly once (10 -> 5), got " .. tostring(data.sanctityStacks))
        assert(data.noHitStreak == 0, "Expected streak reset to 0")

        -- Guard must be cleared after outer nova finishes so a later shatter works normally
        T.AdvanceFrames(100)
        local secondResult = env.TLostRelic._Internal.OnHolyShieldShatter(player)
        assert(secondResult.triggered == true and data.sanctityStacks == 2,
            "Expected re-entrancy guard cleared after nova completes (5 -> 2)")
    end,

    test_save_and_continue_persistence_and_fresh_run_reset = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")

        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(data.sanctityStacks == 4 and data.noHitStreak == 2)

        -- Save & Continue round-trip
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedRaw = env.mod:LoadData()
        assert(type(savedRaw) == "string" and savedRaw ~= "", "Expected non-empty serialized save payload")

        local continued = setupEnv({ holyMantle = 1 }, { savedData = savedRaw, isContinued = true })
        local contData = continued.SaveManager.GetRelicData(continued.player, "t_lost")
        assert(contData.sanctityStacks == 4, "Expected sanctityStacks persisted across Save & Continue")
        assert(contData.noHitStreak == 2, "Expected noHitStreak persisted across Save & Continue")

        -- Sync on first update after continue must NOT false-trigger shatter
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, continued.player)
        assert(contData.sanctityStacks == 4 and contData.noHitStreak == 2)

        -- Reaching 5th streak room after continue drops Holy Card
        clearRoom(RoomType.ROOM_DEFAULT)
        clearRoom(RoomType.ROOM_DEFAULT)
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(contData.sanctityStacks == 7 and contData.noHitStreak == 0)
        assert(#findHolyCards() == 1, "Expected Holy Card drop after continued 5-room streak")

        -- Fresh run resets saved relic data to 0
        local fresh = setupEnv({ holyMantle = 1 }, { savedData = savedRaw, isContinued = false })
        local freshData = fresh.SaveManager.GetRelicData(fresh.player, "t_lost")
        assert((freshData.sanctityStacks or 0) == 0 and (freshData.noHitStreak or 0) == 0,
            "Expected fresh run to reset sanctityStacks and noHitStreak")
    end,

    test_high_tps_max_fire_delay_clamps_and_never_raises_incoming = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")
        data.sanctityStacks = 200

        -- Incoming -0.6 (75 TPS) accelerates cleanly but never drops below -0.75 cap
        local _, clamped = evalStats(player, 3.5, -0.6)
        assert(clamped >= -0.75 and clamped <= -0.6,
            "Expected MaxFireDelay clamped at -0.75 cap, got " .. tostring(clamped))

        -- Incoming -1.0 (already faster than -0.75) MUST NEVER be raised to -0.75
        local _, unraised = evalStats(player, 3.5, -1.0)
        assert(unraised == -1.0,
            "Must never raise incoming MaxFireDelay < -0.75, got " .. tostring(unraised))
    end,

    test_cancelled_and_mantle_bypassing_damage_do_not_trigger_shatter = function()
        local env = setupEnv({ holyMantle = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")
        local room = Game():GetRoom()

        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_BOSS)
        assert(data.sanctityStacks == 6 and data.noHitStreak == 2)

        room:SetType(RoomType.ROOM_DEFAULT)
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        local proj = T.SpawnProjectile(Vector(340, 280), Vector(-4, 0))
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 5000)

        -- Cancelled pre-damage + Mantle-bypassing damage flags where Mantle remains 1
        T.AdvanceFrames(5)
        T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, player, 1, 0, nil, 0)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, DamageFlag.DAMAGE_IV_BAG, nil, 0)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, DamageFlag.DAMAGE_RED_HEARTS, nil, 0)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, DamageFlag.DAMAGE_INVINCIBLE, nil, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        assert(data.sanctityStacks == 6, "Cancelled/bypassing damage must not halve sanctityStacks")
        assert(data.noHitStreak == 2, "Cancelled/bypassing damage must not reset noHitStreak")
        assert(proj:Exists(), "Cancelled/bypassing damage must not clear projectiles")
        assert(enemy.HitPoints == 5000, "Cancelled/bypassing damage must not damage enemies")
        assert(not player:HasInvincibility(), "Cancelled/bypassing damage must not grant shatter i-frames")
    end,

    test_stacked_mantle_decrement_triggers_shatter_once_per_drop = function()
        local env = setupEnv({ holyMantle = 2 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_lost")
        local room = Game():GetRoom()

        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_BOSS)
        clearRoom(RoomType.ROOM_DEFAULT)
        assert(data.sanctityStacks == 10 and data.noHitStreak == 4)

        room:SetType(RoomType.ROOM_DEFAULT)
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 5000)

        -- First Mantle decrement: 2 -> 1 triggers shatter cleanly once
        T.AdvanceFrames(10)
        setMantle(player, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(data.sanctityStacks == 5, "Expected 2->1 Mantle drop to halve stacks (10 -> 5), got " .. tostring(data.sanctityStacks))
        assert(data.noHitStreak == 0, "Expected 2->1 Mantle drop to reset noHitStreak")
        local hpAfterFirst = enemy.HitPoints
        assert(hpAfterFirst < 5000, "Expected 2->1 Mantle drop to damage enemy")
        assert(player:HasInvincibility() and player._invulnFrames >= 90, "Expected 90f invincibility on 2->1 drop")

        -- Steady Mantle == 1 on subsequent tick must NOT re-trigger
        T.AdvanceFrames(10)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(data.sanctityStacks == 5 and enemy.HitPoints == hpAfterFirst,
            "Steady Mantle==1 after 2->1 drop must not re-trigger shatter")

        -- Second Mantle decrement: 1 -> 0 triggers shatter cleanly once
        T.AdvanceFrames(10)
        setMantle(player, 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(data.sanctityStacks == 2, "Expected 1->0 Mantle drop to halve stacks (5 -> 2), got " .. tostring(data.sanctityStacks))
        local hpAfterSecond = enemy.HitPoints
        assert(hpAfterSecond < hpAfterFirst, "Expected 1->0 Mantle drop to damage enemy again")

        -- Steady Mantle == 0 on subsequent tick must NOT re-trigger
        T.AdvanceFrames(10)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(data.sanctityStacks == 2 and enemy.HitPoints == hpAfterSecond,
            "Steady Mantle==0 after 1->0 drop must not re-trigger shatter")
    end,
}
