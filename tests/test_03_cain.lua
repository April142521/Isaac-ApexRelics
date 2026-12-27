local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.03_cain"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
end

local function setupEnv(playerOpts, skipRelic)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local LoadedSignet = require("scripts.items.normal.03_cain")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    LoadedSignet.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    local player = T.CreatePlayer(PlayerType.PLAYER_CAIN, opts)
    local signet = Registry.GetByKey("cain")
    assert(signet ~= nil and signet.itemId > 0, "Expected Registry entry for cain")
    if not skipRelic then
        player:AddCollectible(signet.itemId, 0, true)
    end

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
        LoadedSignet = LoadedSignet,
        player = player,
        signet = signet,
    }
end

local function countPickups(variant, subType)
    return #Isaac.FindByType(EntityType.ENTITY_PICKUP, variant or -1, subType or -1)
end

local function countNonChestPickups()
    local total = 0
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, -1, -1)) do
        if e.Variant == PickupVariant.PICKUP_COIN
            or e.Variant == PickupVariant.PICKUP_HEART
            or e.Variant == PickupVariant.PICKUP_KEY
            or e.Variant == PickupVariant.PICKUP_BOMB
            or e.Variant == PickupVariant.PICKUP_LIL_BATTERY then
            total = total + 1
        end
    end
    return total
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function forceRng(player, signetId, floatSeq)
    local idx = 0
    local fakeRng = {
        RandomFloat = function()
            idx = idx + 1
            return floatSeq[idx] ~= nil and floatSeq[idx] or floatSeq[#floatSeq] or 0.99
        end,
        RandomInt = function(_, max)
            idx = idx + 1
            local f = floatSeq[idx] ~= nil and floatSeq[idx] or floatSeq[#floatSeq] or 0
            if max <= 0 then return 0 end
            return math.floor(f * max) % max
        end,
        Next = function()
            idx = idx + 1
            return idx
        end,
        GetSeed = function() return 12345 end,
        SetSeed = function() end,
    }
    player._itemRngs[signetId] = fakeRng
    player._dropRng = fakeRng
end

return {
    test_pure_helpers_golden_chance_pill_map_and_owned_flags = function()
        local env = setupEnv({ luck = 0 })
        local L = env.LoadedSignet

        assert(approxEqual(L.GetGoldenChance(-5), 0.10), "Negative luck must clamp golden chance to 0.10")
        assert(approxEqual(L.GetGoldenChance(0), 0.10), "Zero luck golden chance must be 0.10")
        assert(approxEqual(L.GetGoldenChance(5), 0.30), "Luck 5 golden chance must be 0.30")
        assert(approxEqual(L.GetGoldenChance(14), 0.65), "Luck 14 must cap golden chance at 0.65")
        assert(approxEqual(L.GetGoldenChance(100), 0.65), "High luck must cap golden chance at 0.65")

        -- All 12 pinned negative pill mappings
        local expected = {
            [PillEffect.PILLEFFECT_HEALTH_DOWN] = PillEffect.PILLEFFECT_HEALTH_UP,
            [PillEffect.PILLEFFECT_RANGE_DOWN] = PillEffect.PILLEFFECT_RANGE_UP,
            [PillEffect.PILLEFFECT_SPEED_DOWN] = PillEffect.PILLEFFECT_SPEED_UP,
            [PillEffect.PILLEFFECT_TEARS_DOWN] = PillEffect.PILLEFFECT_TEARS_UP,
            [PillEffect.PILLEFFECT_LUCK_DOWN] = PillEffect.PILLEFFECT_LUCK_UP,
            [PillEffect.PILLEFFECT_BAD_TRIP] = PillEffect.PILLEFFECT_FULL_HEALTH,
            [PillEffect.PILLEFFECT_AMNESIA] = PillEffect.PILLEFFECT_SEE_FOREVER,
            [PillEffect.PILLEFFECT_PARALYSIS] = PillEffect.PILLEFFECT_BALLS_OF_STEEL,
            [PillEffect.PILLEFFECT_ADDICTED] = PillEffect.PILLEFFECT_PERCS,
            [PillEffect.PILLEFFECT_WIZARD] = PillEffect.PILLEFFECT_POWER,
            [PillEffect.PILLEFFECT_QUESTIONMARK] = PillEffect.PILLEFFECT_48HOUR_ENERGY,
            [PillEffect.PILLEFFECT_BAD_GAS] = PillEffect.PILLEFFECT_PHEROMONES,
        }
        for neg, pos in pairs(expected) do
            assert(L.MapNegativePill(neg) == pos, "Expected pill " .. tostring(neg) .. " -> " .. tostring(pos))
            assert(L.MapNegativePill(pos) == nil, "Positive pill " .. tostring(pos) .. " must map to nil")
        end

        -- Owned proc flags combine all owned luck-proc items
        local p = env.player
        assert(L.GetOwnedProcFlags(p) == TearFlags.TEAR_NORMAL, "Empty loadout should yield TEAR_NORMAL")
        p:AddCollectible(CollectibleType.COLLECTIBLE_SPIDER_BITE, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_COMMON_COLD, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_HEAD_OF_THE_KEEPER, 0, true)
        local flags = L.GetOwnedProcFlags(p)
        assert((flags & TearFlags.TEAR_SLOW) == TearFlags.TEAR_SLOW, "Expected TEAR_SLOW from SPIDER_BITE")
        assert((flags & TearFlags.TEAR_POISON) == TearFlags.TEAR_POISON, "Expected TEAR_POISON from COMMON_COLD")
        assert((flags & TearFlags.TEAR_GREED_COIN) == TearFlags.TEAR_GREED_COIN, "Expected TEAR_GREED_COIN from HEAD_OF_THE_KEEPER")
        assert((flags & TearFlags.TEAR_BURN) == 0, "Unowned FIRE_MIND must not contribute TEAR_BURN")
    end,

    test_luck_cache_scaling_no_feedback_loop = function()
        local env = setupEnv({ luck = 0 })
        local p = env.player
        p.Luck = 0
        p:AddCacheFlags(CacheFlag.CACHE_LUCK)
        p:EvaluateItems()
        assert(p.Luck == 1, "Expected +1 luck at baseLuck=0, got " .. tostring(p.Luck))

        p.Luck = 6
        p:AddCacheFlags(CacheFlag.CACHE_LUCK)
        p:EvaluateItems()
        assert(p.Luck == 9, "Expected +3 luck (floor(6*0.5)) at baseLuck=6, got " .. tostring(p.Luck))

        p.Luck = -3
        p:AddCacheFlags(CacheFlag.CACHE_LUCK)
        p:EvaluateItems()
        assert(p.Luck == -2, "Expected +1 luck minimum at negative baseLuck, got " .. tostring(p.Luck))

        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { luck = 4 })
        other:AddCacheFlags(CacheFlag.CACHE_LUCK)
        other:EvaluateItems()
        assert(other.Luck == 4, "Non-holder luck cache must remain unchanged")
    end,

    test_negative_pills_rewrite_to_positive_without_recursion_and_spawn_bonus = function()
        local env = setupEnv({ luck = 2 })
        local p = env.player
        local seenEffects = {}
        local seenColors = {}

        env.mod:AddCallback(ModCallbacks.MC_USE_PILL, function(_, effect, player, _flags, color)
            if player == p then
                seenEffects[#seenEffects + 1] = effect
                seenColors[#seenColors + 1] = color
            end
        end)

        local pillsToTest = {
            { neg = PillEffect.PILLEFFECT_HEALTH_DOWN, pos = PillEffect.PILLEFFECT_HEALTH_UP, color = 3 },
            { neg = PillEffect.PILLEFFECT_TEARS_DOWN, pos = PillEffect.PILLEFFECT_TEARS_UP, color = 5 + 2048 }, -- Horse pill flag preserved
            { neg = PillEffect.PILLEFFECT_WIZARD, pos = PillEffect.PILLEFFECT_POWER, color = 2 },
            { neg = PillEffect.PILLEFFECT_BAD_GAS, pos = PillEffect.PILLEFFECT_PHEROMONES, color = 4 },
            { neg = PillEffect.PILLEFFECT_QUESTIONMARK, pos = PillEffect.PILLEFFECT_48HOUR_ENERGY, color = 7 },
        }

        local beforePickups = countNonChestPickups()
        for i, tc in ipairs(pillsToTest) do
            local res = p:UsePill(tc.neg, tc.color, 0)
            assert(res == false, "Original negative pill call must be cancelled (return false) for pill " .. tostring(tc.neg))
            assert(#seenEffects == i, "Expected exactly 1 rewritten MC_USE_PILL execution, got " .. tostring(#seenEffects))
            assert(seenEffects[i] == tc.pos, "Expected positive effect " .. tostring(tc.pos) .. ", got " .. tostring(seenEffects[i]))
            assert(seenColors[i] == tc.color, "Expected pillColor (including horse flag) preserved")
        end

        local afterPickups = countNonChestPickups()
        assert(afterPickups >= beforePickups + #pillsToTest,
            "Expected at least 1 bonus pickup per rewritten positive pill use (" .. afterPickups .. " vs " .. beforePickups .. ")")

        -- Direct positive pill use passes through and also drops bonus loot
        local prePos = countNonChestPickups()
        assert(p:UsePill(PillEffect.PILLEFFECT_LUCK_UP, 1, 0) == true)
        assert(seenEffects[#seenEffects] == PillEffect.PILLEFFECT_LUCK_UP)
        assert(countNonChestPickups() >= prePos + 1, "Expected bonus pickup on natural positive pill use")
    end,

    test_negative_cards_intercepted_and_tarot_cards_boosted = function()
        local env = setupEnv({ luck = 4 })
        local p = env.player
        local usedCards = {}
        env.mod:AddCallback(ModCallbacks.MC_USE_CARD, function(_, card, player)
            if player == p then
                usedCards[#usedCards + 1] = card
            end
        end)

        local negCards = {
            Card.CARD_TOWER,
            Card.CARD_HIGH_PRIESTESS,
            Card.CARD_REVERSE_WHEEL_OF_FORTUNE,
        }
        for _, card in ipairs(negCards) do
            T.ClearRoomEntities()
            local res = p:UseCard(card, 0)
            assert(res == false, "Negative-prone card " .. tostring(card) .. " must be cancelled")
            assert(#usedCards == 0, "Cancelled negative card must not trigger MC_USE_CARD")
            assert(countPickups() >= 2, "Intercepted negative card must pay out positive loot")
        end

        -- Boosted tarot/gamble card passes through and adds bonus jackpot drops
        T.ClearRoomEntities()
        local ok = p:UseCard(Card.CARD_WHEEL_OF_FORTUNE, 0)
        assert(ok == true and usedCards[1] == Card.CARD_WHEEL_OF_FORTUNE)
        assert(countNonChestPickups() >= 1, "Expected bonus jackpot drop on gamble/tarot card use")
    end,

    test_slot_machine_prize_and_death_latch_strictly_once_per_transition = function()
        local env = setupEnv({ luck = 3 })
        local slot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(320, 260), { anim = "Idle" })
        local spr = slot:GetSprite()

        T.TriggerSlotUpdate(slot)
        assert(countNonChestPickups() == 0, "Idle slot must not drop bonus loot")

        -- Enter Prize and stay on Prize across multiple frames -> must latch strictly ONCE
        spr:Play("Prize", true)
        T.TriggerSlotUpdate(slot)
        local afterFirstPrize = countNonChestPickups()
        assert(afterFirstPrize >= 1, "First frame of Prize must drop bonus loot")

        for _ = 1, 10 do
            T.TriggerSlotUpdate(slot)
        end
        assert(countNonChestPickups() == afterFirstPrize, "Sustained Prize animation must NOT re-trigger bonus drops")

        -- Transition back to Idle, then Prize again -> must trigger ONCE for second payout
        spr:Play("Idle", true)
        T.TriggerSlotUpdate(slot)
        assert(countNonChestPickups() == afterFirstPrize)

        spr:Play("Prize", true)
        T.TriggerSlotUpdate(slot)
        local afterSecondPrize = countNonChestPickups()
        assert(afterSecondPrize > afterFirstPrize, "Second Prize transition must trigger exactly one new bonus payout")

        for _ = 1, 5 do
            T.TriggerSlotUpdate(slot)
        end
        assert(countNonChestPickups() == afterSecondPrize)

        -- Transition to Death -> latches strictly once
        spr:Play("Death", true)
        T.TriggerSlotUpdate(slot)
        local afterDeath = countNonChestPickups()
        assert(afterDeath > afterSecondPrize, "Death transition must drop bonus jackpot loot")
        for _ = 1, 5 do
            T.TriggerSlotUpdate(slot)
        end
        assert(countNonChestPickups() == afterDeath, "Sustained Death animation must NOT re-trigger bonus drops")

        -- Blood Donation Machine (SlotVariant.BLOOD_DONATION_MACHINE) also works
        local bloodSlot = T.SpawnSlot(SlotVariant.BLOOD_DONATION_MACHINE, Vector(360, 260), { anim = "Prize" })
        T.TriggerSlotUpdate(bloodSlot)
        assert(countNonChestPickups() > afterDeath, "BLOOD_DONATION_MACHINE Prize must drop bonus loot")
    end,

    test_chest_open_latches_once_and_neutralizes_troll_bombs = function()
        local env = setupEnv({ luck = 2 })

        -- Closed chest (SubType ~= 0) does NOT fire
        local closed = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 1, Vector(300, 260))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, closed.Variant, closed)
        assert(countNonChestPickups() == 0, "Closed chest must not trigger bonus pickup")

        -- Present troll bomb & super troll bomb near the chest
        local troll = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_TROLL, Vector(315, 260))
        local superTroll = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_SUPERTROLL, Vector(330, 260))
        local farTroll = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_TROLL, Vector(580, 400))

        -- Open chest (SubType == 0)
        closed.SubType = 0
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, closed.Variant, closed)

        assert(troll.Variant == PickupVariant.PICKUP_COIN and troll.SubType == CoinSubType.COIN_PENNY,
            "Nearby BOMB_TROLL must upgrade to COIN_PENNY")
        assert(superTroll.Variant == PickupVariant.PICKUP_COIN and superTroll.SubType == CoinSubType.COIN_NICKEL,
            "Nearby BOMB_SUPERTROLL must upgrade to COIN_NICKEL")
        assert(farTroll.Variant == PickupVariant.PICKUP_BOMB and farTroll.SubType == BombSubType.BOMB_TROLL,
            "Far troll bomb outside chest radius must remain untouched")

        local afterOpen = countNonChestPickups()
        assert(afterOpen >= 3, "Expected bonus pickup plus 2 converted coins (" .. tostring(afterOpen) .. ")")

        -- Repeated updates on same opened chest must NOT spawn additional pickups
        for _ = 1, 5 do
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, closed.Variant, closed)
        end
        assert(countNonChestPickups() == afterOpen, "Opened chest must latch strictly once per GetEntityKey")

        -- Newly spawned troll bomb within short post-open window is also neutralized
        T.AdvanceFrames(2)
        local lateTroll = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_TROLL, Vector(310, 260))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, lateTroll.Variant, lateTroll)
        assert(lateTroll.Variant == PickupVariant.PICKUP_COIN and lateTroll.SubType == CoinSubType.COIN_PENNY,
            "Troll bomb spawned right after chest open must be converted to coin")

        -- Lit ENTITY_BOMBDROP super troll bomb in post-open window converts to COIN_NICKEL and is removed
        local prevCoins = countPickups(PickupVariant.PICKUP_COIN)
        local bombDrop = Game():Spawn(EntityType.ENTITY_BOMBDROP, BombSubType.BOMB_SUPERTROLL, Vector(312, 260), Vector.Zero, nil, 0, 9999)
        T.FireCallback(ModCallbacks.MC_POST_BOMB_INIT, bombDrop.Variant, bombDrop)
        assert(not bombDrop:Exists(), "ENTITY_BOMBDROP super troll bomb must be removed when neutralized")
        assert(countPickups(PickupVariant.PICKUP_COIN) == prevCoins + 1, "Neutralized ENTITY_BOMBDROP must spawn a coin")

        -- All other chest variants trigger once when opened
        local otherChests = {
            PickupVariant.PICKUP_LOCKEDCHEST,
            PickupVariant.PICKUP_REDCHEST,
            PickupVariant.PICKUP_SPIKEDCHEST,
            PickupVariant.PICKUP_MIMICCHEST,
            PickupVariant.PICKUP_OLDCHEST,
            PickupVariant.PICKUP_WOODENCHEST,
        }
        for _, variant in ipairs(otherChests) do
            local prev = countNonChestPickups()
            local c = T.SpawnPickup(variant, 0, Vector(200, 200))
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, c.Variant, c)
            local afterC = countNonChestPickups()
            assert(afterC > prev, "Chest variant " .. tostring(variant) .. " must spawn bonus loot on open")
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, c.Variant, c)
            assert(countNonChestPickups() == afterC, "Chest variant " .. tostring(variant) .. " must latch once")
        end
    end,

    test_golden_signet_tear_applies_all_flags_2_5x_damage_and_caps_drops_at_2_per_enemy = function()
        local env = setupEnv({ luck = 5 })
        local p = env.player

        p:AddCollectible(CollectibleType.COLLECTIBLE_SPIDER_BITE, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_COMMON_COLD, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_MOMS_CONTACTS, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_FIRE_MIND, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_IRON_BAR, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_MOMS_EYESHADOW, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_DARK_MATTER, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_EXPLOSIVO, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_HEAD_OF_THE_KEEPER, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_TOUGH_LOVE, 0, true) -- ensure Golden stays exact 2.5x

        -- Force Golden Signet roll to pass (0.0 < 0.30) and all hit coin drops to pass (0.0 < 0.25)
        forceRng(p, env.signet.itemId, { 0.0 })

        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 4.0, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)

        assert(tear.Variant == TearVariant.COIN, "Golden Signet tear must use TearVariant.COIN")
        assert(approxEqual(tear.CollisionDamage, 10.0), "Golden Signet tear must multiply damage by 2.5x (4.0 -> 10.0), got " .. tostring(tear.CollisionDamage))
        assert(approxEqual(tear.Scale, 1.25), "Golden Signet tear must multiply scale by 1.25x, got " .. tostring(tear.Scale))
        assert(tear.Color ~= nil and tear.Color.R >= 0.9 and tear.Color.G >= 0.7 and tear.Color.B <= 0.35, "Golden Signet tear must apply golden color")
        assert(tear:GetData().ApexGoldenSignet == true, "Golden Signet tear must set ApexGoldenSignet = true")

        local expectedFlags = {
            TearFlags.TEAR_SLOW,
            TearFlags.TEAR_POISON,
            TearFlags.TEAR_FREEZE,
            TearFlags.TEAR_BURN,
            TearFlags.TEAR_CONFUSION,
            TearFlags.TEAR_CHARM,
            TearFlags.TEAR_FEAR,
            TearFlags.TEAR_EXPLOSIVE,
            TearFlags.TEAR_GREED_COIN,
        }
        for _, f in ipairs(expectedFlags) do
            assert(tear:HasTearFlags(f), "Golden Signet tear missing owned flag " .. tostring(f))
        end

        -- Hit same enemy 5 times -> max 2 coin drops
        local enemy1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 500)
        local srcRef = { Entity = tear }
        for _ = 1, 5 do
            local ok = enemy1:TakeDamage(10, 0, srcRef, 0)
            assert(ok == true, "Golden Signet hit must never cancel damage")
        end
        assert(countPickups(PickupVariant.PICKUP_COIN) == 2,
            "Expected coin drops capped strictly at 2 per enemy, got " .. tostring(countPickups(PickupVariant.PICKUP_COIN)))

        -- Second enemy has independent cap of 2
        local enemy2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 280), 500)
        for _ = 1, 4 do
            enemy2:TakeDamage(10, 0, srcRef, 0)
        end
        assert(countPickups(PickupVariant.PICKUP_COIN) == 4,
            "Expected second enemy to have independent cap of 2 coins, got " .. tostring(countPickups(PickupVariant.PICKUP_COIN)))
    end,

    test_doubled_luck_proc_on_normal_tear_and_non_golden_roll = function()
        local env = setupEnv({ luck = 2 })
        local p = env.player
        p:AddCollectible(CollectibleType.COLLECTIBLE_SPIDER_BITE, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_COMMON_COLD, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_TOUGH_LOVE, 0, true)

        -- First float (Golden roll = 0.99 >= 0.18 -> NOT golden), subsequent floats (0.01 -> bonus procs succeed!)
        forceRng(p, env.signet.itemId, { 0.99, 0.01, 0.01, 0.01 })

        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 3.5, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)

        assert(tear:GetData().ApexGoldenSignet ~= true, "High roll must not trigger Golden Signet")
        assert(tear.Variant ~= TearVariant.COIN, "Non-golden tear must keep variant")
        assert(tear:HasTearFlags(TearFlags.TEAR_SLOW), "Doubled proc roll must apply TEAR_SLOW")
        assert(tear:HasTearFlags(TearFlags.TEAR_POISON), "Doubled proc roll must apply TEAR_POISON")
        assert(tear.CollisionDamage > 3.5, "Tough Love bonus proc must boost tear damage")
    end,

    test_non_holder_unaffected_across_all_hooks = function()
        local env = setupEnv({ luck = 10 }, true) -- skipRelic = true
        local p = env.player
        p:AddCollectible(CollectibleType.COLLECTIBLE_SPIDER_BITE, 0, true)
        p:AddCollectible(CollectibleType.COLLECTIBLE_FIRE_MIND, 0, true)
        forceRng(p, env.signet.itemId, { 0.0 })

        -- Pills unaffected
        local seenPill = nil
        env.mod:AddCallback(ModCallbacks.MC_USE_PILL, function(_, eff) seenPill = eff end)
        assert(p:UsePill(PillEffect.PILLEFFECT_HEALTH_DOWN, 1, 0) == true)
        assert(seenPill == PillEffect.PILLEFFECT_HEALTH_DOWN)
        assert(countNonChestPickups() == 0)

        -- Negative cards unaffected
        local seenCard = nil
        env.mod:AddCallback(ModCallbacks.MC_USE_CARD, function(_, card) seenCard = card end)
        assert(p:UseCard(Card.CARD_TOWER, 0) == true)
        assert(seenCard == Card.CARD_TOWER)
        assert(countPickups() == 0)

        -- Slot Prize unaffected
        local slot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(300, 260), { anim = "Prize" })
        T.TriggerSlotUpdate(slot)
        assert(countNonChestPickups() == 0)

        -- Chest & troll bomb unaffected (only the untouched troll bomb exists)
        local troll = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_TROLL, Vector(315, 260))
        local chest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, chest.Variant, chest)
        assert(troll.Variant == PickupVariant.PICKUP_BOMB and troll.SubType == BombSubType.BOMB_TROLL)
        assert(countNonChestPickups() == 1 and countPickups(PickupVariant.PICKUP_COIN) == 0,
            "Expected only the original untouched troll bomb, no bonus drops")

        -- Tears unaffected
        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 3.5, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)
        assert(tear.Variant ~= TearVariant.COIN)
        assert(tear.CollisionDamage == 3.5 and tear.Scale == 1.0)
        assert(tear:GetData().ApexGoldenSignet == nil)
    end,

    test_room_and_game_reset_clears_latches_and_init_is_idempotent = function()
        local env = setupEnv({ luck = 5 })
        local p = env.player
        forceRng(p, env.signet.itemId, { 0.0 })

        -- Re-initializing must not double-register callbacks
        env.LoadedSignet.Init(env.mod, env.ctx)

        local slot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(320, 260), { anim = "Prize" })
        T.TriggerSlotUpdate(slot)
        local afterOne = countNonChestPickups()
        assert(afterOne >= 1 and afterOne <= 2, "Idempotent Init must not duplicate slot payouts, got " .. tostring(afterOne))

        -- Cap enemy golden drops in room 1
        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 4.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 500)
        enemy:TakeDamage(10, 0, { Entity = tear }, 0)
        enemy:TakeDamage(10, 0, { Entity = tear }, 0)
        enemy:TakeDamage(10, 0, { Entity = tear }, 0)
        local coinsBefore = countPickups(PickupVariant.PICKUP_COIN)

        -- New room resets latches so same entity key can trigger again
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.TriggerSlotUpdate(slot)
        assert(countNonChestPickups() > afterOne, "MC_POST_NEW_ROOM must clear slot anim latch")
        enemy:TakeDamage(10, 0, { Entity = tear }, 0)
        assert(countPickups(PickupVariant.PICKUP_COIN) > coinsBefore, "MC_POST_NEW_ROOM must clear enemy golden drop cap")
    end,

    test_opened_chest_persists_across_room_reentry_and_save_until_new_level = function()
        local env = setupEnv({ luck = 2 })
        local p = env.player
        forceRng(p, env.signet.itemId, { 0.0 })

        -- Open chest in room 1 (InitSeed = 424242, ptrHash = 10)
        local chest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260), { seed = 424242 })
        chest._ptrHash = 10
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, chest.Variant, chest)
        local afterFirstOpen = countNonChestPickups()
        assert(afterFirstOpen >= 1, "Initial chest open must drop bonus loot")

        -- Leave and re-enter room with a fresh wrapper (different ptrHash, same InitSeed)
        T.ClearRoomEntities()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        local reloadedChest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260), { seed = 424242 })
        reloadedChest._ptrHash = 99
        local nearbyTroll = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_TROLL, Vector(315, 260))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, reloadedChest.Variant, reloadedChest)
        assert(countNonChestPickups() == 1,
            "Re-entering room with same opened chest InitSeed must NOT re-drop loot (only untouched troll bomb)")
        assert(nearbyTroll.Variant == PickupVariant.PICKUP_BOMB and nearbyTroll.SubType == BombSubType.BOMB_TROLL,
            "Re-entering room with already-opened chest must NOT re-open troll-bomb neutralization window")

        -- Save & Continue also preserves opened chest latch
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.ClearRoomEntities()
        local continuedChest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260), { seed = 424242 })
        continuedChest._ptrHash = 123
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, continuedChest.Variant, continuedChest)
        assert(countNonChestPickups() == 0, "Save & Continue must preserve opened chest InitSeed latch")

        -- Advancing to a new floor resets openedChests cleanly
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        local nextFloorChest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260), { seed = 424242 })
        nextFloorChest._ptrHash = 200
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, nextFloorChest.Variant, nextFloorChest)
        assert(countNonChestPickups() >= 1, "MC_POST_NEW_LEVEL must clear openedChests latch")
    end,

    test_negative_pill_and_card_consumption_mimic_golden_and_pcall_error = function()
        local env = setupEnv({ luck = 2 })
        local p = env.player
        local seenFlags = {}
        env.mod:AddCallback(ModCallbacks.MC_USE_PILL, function(_, _effect, player, flags)
            if player == p then
                seenFlags[#seenFlags + 1] = flags
            end
        end)

        -- Owned negative pill consumes slot 0 and strips USE_OWNED before re-invoking UsePill
        p:SetPill(0, 3)
        local okPill = p:UsePill(PillEffect.PILLEFFECT_HEALTH_DOWN, 3, UseFlag.USE_OWNED)
        assert(okPill == false, "Owned negative pill rewrite must cancel vanilla call")
        assert(p:GetPill(0) == PillColor.PILL_NULL, "Owned negative pill must consume slot 0")
        assert(seenFlags[#seenFlags] == 0, "Re-invoked UsePill must strip UseFlag.USE_OWNED")

        -- Non-matching slot 0 pill is NOT consumed
        p:SetPill(0, 9)
        assert(p:UsePill(PillEffect.PILLEFFECT_SPEED_DOWN, 3, UseFlag.USE_OWNED) == false)
        assert(p:GetPill(0) == 9, "Non-matching pill slot 0 must NOT be consumed")

        -- USE_MIMIC (Placebo/Echo Chamber) does NOT consume slot 0
        p:SetPill(0, 3)
        assert(p:UsePill(PillEffect.PILLEFFECT_RANGE_DOWN, 3, UseFlag.USE_OWNED | UseFlag.USE_MIMIC) == false)
        assert(p:GetPill(0) == 3, "USE_MIMIC negative pill must NOT consume slot 0")

        -- Golden Pill (14) and Golden Horse Pill (2062) do NOT consume slot 0
        for _, goldColor in ipairs({ PillColor.PILL_GOLD, PillColor.PILL_GOLD + 2048 }) do
            p:SetPill(0, goldColor)
            assert(p:UsePill(PillEffect.PILLEFFECT_TEARS_DOWN, goldColor, UseFlag.USE_OWNED) == false)
            assert(p:GetPill(0) == goldColor, "Golden pill (" .. tostring(goldColor) .. ") must NOT consume slot 0")
        end

        -- Owned negative card consumes slot 0; USE_MIMIC does NOT
        p:SetCard(0, Card.CARD_TOWER)
        local okCard = p:UseCard(Card.CARD_TOWER, UseFlag.USE_OWNED)
        assert(okCard == false, "Owned negative card must cancel vanilla call")
        assert(p:GetCard(0) == Card.CARD_NULL, "Owned negative card must consume slot 0")

        p:SetCard(0, Card.CARD_HIGH_PRIESTESS)
        assert(p:UseCard(Card.CARD_HIGH_PRIESTESS, UseFlag.USE_OWNED | UseFlag.USE_MIMIC) == false)
        assert(p:GetCard(0) == Card.CARD_HIGH_PRIESTESS, "USE_MIMIC negative card must NOT consume slot 0")

        -- Failed pcall in onPreUsePill must NOT return true and must NOT consume slot 0
        p:SetPill(0, 3)
        local origUsePill = p.UsePill
        p.UsePill = function()
            error("simulated pill error")
        end
        local errPillRes = T.FireCallback(ModCallbacks.MC_PRE_USE_PILL, PillEffect.PILLEFFECT_LUCK_DOWN, PillEffect.PILLEFFECT_LUCK_DOWN, 3, p, UseFlag.USE_OWNED)
        p.UsePill = origUsePill
        assert(errPillRes == nil, "Failed pcall in onPreUsePill must NOT cancel vanilla (must return nil)")
        assert(p:GetPill(0) == 3, "Failed pcall in onPreUsePill must NOT consume slot 0")

        -- Failed pcall in onPreUseCard must NOT return true and must NOT consume slot 0
        p:SetCard(0, Card.CARD_TOWER)
        local origSpawn = Isaac.Spawn
        Isaac.Spawn = function()
            error("simulated card spawn error")
        end
        local errCardRes = T.FireCallback(ModCallbacks.MC_PRE_USE_CARD, Card.CARD_TOWER, Card.CARD_TOWER, p, UseFlag.USE_OWNED)
        Isaac.Spawn = origSpawn
        assert(errCardRes == nil, "Failed pcall in onPreUseCard must NOT cancel vanilla (must return nil)")
        assert(p:GetCard(0) == Card.CARD_TOWER, "Failed pcall in onPreUseCard must NOT consume slot 0")
    end,

    test_destroyed_slot_death_latch_persists_across_room_reentry_until_new_level = function()
        local env = setupEnv({ luck = 2 })
        local p = env.player
        forceRng(p, env.signet.itemId, { 0.0 })

        local slot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(320, 260), { anim = "Death", seed = 777777 })
        slot._ptrHash = 10
        T.TriggerSlotUpdate(slot)
        local afterFirst = countNonChestPickups()
        assert(afterFirst >= 2, "Initial destroyed slot Death must drop jackpot coins")

        -- Room re-entry with fresh wrapper (new ptrHash, same InitSeed) must NOT re-trigger
        T.ClearRoomEntities()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        local reloadedSlot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(320, 260), { anim = "Death", seed = 777777 })
        reloadedSlot._ptrHash = 99
        T.TriggerSlotUpdate(reloadedSlot)
        assert(countNonChestPickups() == 0, "Re-entering room with destroyed slot InitSeed must NOT re-drop coins")

        -- Save & Continue preserves deathSlots latch
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.ClearRoomEntities()
        local contSlot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(320, 260), { anim = "Death", seed = 777777 })
        contSlot._ptrHash = 123
        T.TriggerSlotUpdate(contSlot)
        assert(countNonChestPickups() == 0, "Save & Continue must preserve deathSlots latch")

        -- Advancing to next floor clears deathSlots latch
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        local nextFloorSlot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(320, 260), { anim = "Death", seed = 777777 })
        nextFloorSlot._ptrHash = 200
        T.TriggerSlotUpdate(nextFloorSlot)
        assert(countNonChestPickups() >= 2, "MC_POST_NEW_LEVEL must clear deathSlots latch")
    end,
}
