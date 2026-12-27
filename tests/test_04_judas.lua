local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.04_judas"] = nil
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
    local ThirtyPieces = require("scripts.items.normal.04_judas")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    ThirtyPieces.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    local player = T.CreatePlayer(playerType or PlayerType.PLAYER_JUDAS, opts)
    local relic = Registry.GetByKey("judas")
    assert(relic ~= nil and relic.itemId > 0, "Expected Registry entry for judas")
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
        ThirtyPieces = ThirtyPieces,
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
        GetSeed = function() return 44444 end,
        SetSeed = function() end,
    }
    player._itemRngs[itemId] = fakeRng
    player._dropRng = fakeRng
end

local function countCoins(subType)
    return #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN, subType or -1)
end

local function findMarkedEnemies(env, enemies)
    local marked = {}
    local origRenderText = Isaac.RenderText
    local rendered = {}
    Isaac.RenderText = function(text, x, y, r, g, b, a)
        rendered[#rendered + 1] = { text = text, x = x, y = y, r = r, g = g, b = b, a = a }
    end
    T.SetRenderMode(RenderMode.RENDER_NORMAL)
    T.SetRenderScrollOffset(Vector(0, 0))
    for _, npc in ipairs(enemies) do
        rendered = {}
        T.FireCallback(ModCallbacks.MC_POST_NPC_RENDER, npc.Type, npc, Vector(0, 0))
        if #rendered > 0 then
            marked[#marked + 1] = npc
        end
    end
    Isaac.RenderText = origRenderText
    return marked
end

return {
    test_pure_helpers_pricing_and_crit_stats = function()
        local env = setupEnv()
        local TP = env.ThirtyPieces

        -- 1-heart prices -> 15 coins
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_ONE_HEART) == 15)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_ONE_SOUL_HEART) == 15)

        -- 2-heart / 3-soul / mixed prices -> 30 coins
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_TWO_HEARTS) == 30)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_THREE_SOULHEARTS) == 30)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_ONE_HEART_AND_TWO_SOULHEARTS) == 30)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_TWO_SOUL_HEARTS) == 30)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_ONE_HEART_AND_ONE_SOUL_HEART) == 30)

        -- Free / non-heart / positive prices -> nil
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_FREE) == nil)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_SPIKES) == nil)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_SOUL) == nil)
        assert(TP.GetCoinPriceForHeartPrice(PickupPrice.PRICE_DEVIL_SACRIFICE_SPIKES) == nil)
        assert(TP.GetCoinPriceForHeartPrice(0) == nil)
        assert(TP.GetCoinPriceForHeartPrice(15) == nil)
        assert(TP.GetCoinPriceForHeartPrice(nil) == nil)

        -- Crit stats scaling & clamps
        local c0, m0 = TP.GetCritStats(0)
        assert(approxEqual(c0, 0.10) and approxEqual(m0, 1.50), "0 deals should yield (0.10, 1.50)")

        local cNeg, mNeg = TP.GetCritStats(-2)
        assert(approxEqual(cNeg, 0.10) and approxEqual(mNeg, 1.50), "negative deals should clamp to 0")

        local c3, m3 = TP.GetCritStats(3)
        assert(approxEqual(c3, 0.34) and approxEqual(m3, 1.95), "3 deals should yield (0.34, 1.95)")

        local c10, m10 = TP.GetCritStats(10)
        assert(approxEqual(c10, 0.60) and approxEqual(m10, 3.00), "10 deals should clamp to (0.60, 3.00)")
    end,

    test_traitor_marking_counts_and_render_guards = function()
        local env = setupEnv()
        local room = Game():GetRoom()

        -- Cleared room marks 0 traitors
        room:SetClear(true)
        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(200, 200), 20)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 200), 20)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(#findMarkedEnemies(env, { e1, e2 }) == 0, "Cleared room must mark 0 traitors")

        -- 2 enemies -> 1 traitor (ignores friendly enemy)
        T.ClearRoomEntities()
        room:SetClear(false)
        local friendly = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(150, 200), 20, { entityFlags = EntityFlag.FLAG_FRIENDLY })
        local a1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(250, 200), 20)
        local a2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 200), 20)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(#findMarkedEnemies(env, { friendly }) == 0, "Friendly enemy must never be marked as traitor")
        local marked2 = findMarkedEnemies(env, { a1, a2 })
        assert(#marked2 == 1, "2 hostile enemies must mark 1 traitor, got " .. tostring(#marked2))

        -- Verify render skips RENDER_WATER_REFLECT and applies scroll offset subtraction
        local target = marked2[1]
        local renderCalls = {}
        local origRenderText = Isaac.RenderText
        Isaac.RenderText = function(text, x, y, r, g, b, a)
            renderCalls[#renderCalls + 1] = { text = text, x = x, y = y, r = r, g = g, b = b, a = a }
        end

        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        T.FireCallback(ModCallbacks.MC_POST_NPC_RENDER, target.Type, target, Vector(10, 5))
        assert(#renderCalls == 0, "Must skip traitor emblem rendering during RENDER_WATER_REFLECT")

        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.SetRenderScrollOffset(Vector(20, 15))
        T.FireCallback(ModCallbacks.MC_POST_NPC_RENDER, target.Type, target, Vector(10, 5))
        assert(#renderCalls >= 1, "Expected traitor emblem rendered on RENDER_NORMAL")
        local expectedBaseX = target.Position.X + 10 - 20
        local expectedBaseY = target.Position.Y + 5 - 15
        assert(math.abs(renderCalls[1].x - expectedBaseX) < 30, "Rendered X must incorporate renderOffset - scrollOffset")
        assert(renderCalls[1].y < expectedBaseY, "Traitor emblem must render above the marked enemy")
        Isaac.RenderText = origRenderText

        -- 4 enemies -> 2 traitors
        T.ClearRoomEntities()
        local g4 = {}
        for i = 1, 4 do
            g4[i] = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(150 + i * 40, 200), 20)
        end
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(#findMarkedEnemies(env, g4) == 2, "4 hostile enemies must mark 2 traitors")

        -- 7 enemies -> 3 traitors
        T.ClearRoomEntities()
        local g7 = {}
        for i = 1, 7 do
            g7[i] = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(120 + i * 40, 200), 20)
        end
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(#findMarkedEnemies(env, g7) == 3, "7 hostile enemies must mark 3 traitors")
    end,

    test_traitor_death_coins_regicide_dedup_and_floor_reset = function()
        local env = setupEnv({ damage = 3.5 })
        local p = env.player
        local room = Game():GetRoom()
        room:SetClear(false)

        -- Normal traitor kill spawns 2 pennies, banks +0.12 perm & +1 floor stack (+8%)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 220), 20)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(#findMarkedEnemies(env, { foe }) == 1, "Single enemy must be marked traitor")

        foe:Kill()
        assert(countCoins(CoinSubType.COIN_PENNY) == 2, "Normal traitor kill must spawn 2 pennies")
        local data = env.SaveManager.GetRelicData(p, "judas")
        assert(approxEqual(data.permRegicideDmg or 0, 0.12), "Expected permRegicideDmg = 0.12")

        p.Damage = 3.5
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, (3.5 + 0.12) * 1.08),
            "Expected (3.5 + 0.12) * 1.08 damage after 1 traitor kill, got " .. tostring(p.Damage))

        -- Duplicate MC_POST_NPC_DEATH event must be deduped
        T.FireCallback(ModCallbacks.MC_POST_NPC_DEATH, foe.Type, foe)
        assert(countCoins(CoinSubType.COIN_PENNY) == 2, "Duplicate death must not spawn extra coins")
        assert(approxEqual(data.permRegicideDmg or 0, 0.12), "Duplicate death must not double-bank permRegicideDmg")

        -- Boss traitor kill spawns 1 nickel
        T.ClearRoomEntities()
        local boss = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(320, 220), 100, { isBoss = true })
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        boss:Kill()
        assert(countCoins(CoinSubType.COIN_NICKEL) == 1, "Boss traitor kill must spawn 1 nickel")
        assert(approxEqual(data.permRegicideDmg or 0, 0.24), "Boss kill should add another +0.12 permRegicideDmg")

        -- New level clears floor stacks (+8%) but preserves permRegicideDmg (+0.24)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        p.Damage = 3.5
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 3.5 + 0.24),
            "New level must clear floor stacks while preserving permRegicideDmg, got " .. tostring(p.Damage))
    end,

    test_dual_track_devil_and_black_market_pricing_and_immediate_revert = function()
        local env = setupEnv({ coins = 35 })
        local p = env.player
        local room = Game():GetRoom()

        -- ROOM_DEVIL: 1-heart -> 15c, 2-heart -> 30c, FREE & SPIKES untouched
        room:SetType(RoomType.ROOM_DEVIL)
        local p1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = PickupPrice.PRICE_ONE_HEART, seed = 10011 })
        local p2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SACRED_HEART, Vector(340, 240), { price = PickupPrice.PRICE_TWO_HEARTS, seed = 10012 })
        local pFree = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BREAKFAST, Vector(420, 240), { price = PickupPrice.PRICE_FREE, seed = 10013 })
        local pSpikes = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(180, 240), { price = PickupPrice.PRICE_SPIKES, seed = 10014 })

        assert(T.FireCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, p1.Variant, p1.Variant, p1.SubType, -1, PickupPrice.PRICE_ONE_HEART) == 15)
        assert(T.FireCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, p2.Variant, p2.Variant, p2.SubType, -1, PickupPrice.PRICE_TWO_HEARTS) == 30)
        assert(T.FireCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, pFree.Variant, pFree.Variant, pFree.SubType, -1, PickupPrice.PRICE_FREE) == nil)
        assert(T.FireCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, pSpikes.Variant, pSpikes.Variant, pSpikes.SubType, -1, PickupPrice.PRICE_SPIKES) == nil)

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(p1.Price == 15, "Affordable 1-heart deal must become 15 coins")
        assert(p2.Price == 30, "Affordable 2-heart deal must become 30 coins")
        assert(pFree.Price == PickupPrice.PRICE_FREE, "PRICE_FREE must never be altered")
        assert(pSpikes.Price == PickupPrice.PRICE_SPIKES, "PRICE_SPIKES must never be altered")

        -- Review Focus #2 (part A): buying 15c deal drops coins 35 -> 20, immediately reverting 30c pedestal back to -2!
        p:AddCoins(-15)
        assert(p:GetNumCoins() == 20)
        T.TriggerShopPurchase(p1, p, 15)
        assert(p2.Price == PickupPrice.PRICE_TWO_HEARTS,
            "Buying first 15c deal (35->20 coins) must immediately revert 30c pedestal to PRICE_TWO_HEARTS, got " .. tostring(p2.Price))

        -- Review Focus #2 (part B): 20 coins, buying a 15c deal drops coins 20 -> 5, reverting another 15c pedestal back to -1
        T.ClearRoomEntities()
        local q1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(260, 240), { price = PickupPrice.PRICE_ONE_HEART, seed = 20011 })
        local q2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(340, 240), { price = PickupPrice.PRICE_ONE_HEART, seed = 20012 })
        local q3 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_POLYPHEMUS, Vector(420, 240), { price = PickupPrice.PRICE_TWO_HEARTS, seed = 20013 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, q1.Variant, q1)
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, q2.Variant, q2)
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, q3.Variant, q3)
        assert(q1.Price == 15 and q2.Price == 15 and q3.Price == PickupPrice.PRICE_TWO_HEARTS)

        p:AddCoins(-15) -- 20 -> 5
        T.TriggerShopPurchase(q1, p, 15)
        assert(q2.Price == PickupPrice.PRICE_ONE_HEART,
            "Dropping coins 20->5 must immediately revert second 15c pedestal to PRICE_ONE_HEART, got " .. tostring(q2.Price))
        assert(q3.Price == PickupPrice.PRICE_TWO_HEARTS, "Unaffordable -2 pedestal must stay PRICE_TWO_HEARTS")

        -- Leave & re-enter room with pedestal saved at coin price 15 (fresh wrapper, same InitSeed)
        T.ClearRoomEntities()
        p:AddCoins(15) -- 20 coins
        local bmSeed = 30011
        room:SetType(RoomType.ROOM_BLACK_MARKET)
        local bm1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_CHAOS, Vector(260, 240), { price = PickupPrice.PRICE_ONE_SOUL_HEART, seed = bmSeed })
        local bm2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_GODHEAD, Vector(340, 240), { price = PickupPrice.PRICE_THREE_SOULHEARTS, seed = 30012 })
        local bm3 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(420, 240), { price = PickupPrice.PRICE_ONE_HEART_AND_ONE_SOUL_HEART, seed = 30013 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(bm1.Price == 15, "Black Market PRICE_ONE_SOUL_HEART must become 15c")
        assert(bm2.Price == PickupPrice.PRICE_THREE_SOULHEARTS, "Black Market -3 stays heart price at 20c")
        assert(bm3.Price == PickupPrice.PRICE_ONE_HEART_AND_ONE_SOUL_HEART, "Black Market -9 stays heart price at 20c")

        -- Simulate room re-entry + Save & Continue with bm1 reloaded at Price = 15, AutoUpdatePrice = false
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.ClearRoomEntities()
        room:SetType(RoomType.ROOM_BLACK_MARKET)
        local bm1Reloaded = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_CHAOS, Vector(260, 240), { price = 15, seed = bmSeed, autoUpdatePrice = false })
        bm1Reloaded._ptrHash = 999
        p:AddCoins(-15) -- 20 -> 5
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, bm1Reloaded.Variant, bm1Reloaded)
        assert(bm1Reloaded.Price == PickupPrice.PRICE_ONE_SOUL_HEART,
            "Persisted origPrices must restore PRICE_ONE_SOUL_HEART across room re-entry & Save/Continue, got " .. tostring(bm1Reloaded.Price))
        assert(bm1Reloaded.AutoUpdatePrice == true,
            "Persisted overriddenAutoUpdate must restore AutoUpdatePrice = true across room re-entry & Save/Continue")
        assert(env.SaveManager.GetRelicData(p, "judas").overriddenAutoUpdate[tostring(bmSeed)] == nil,
            "overriddenAutoUpdate entry must clear after restoring AutoUpdatePrice = true")

        -- Non-deal rooms (ROOM_SHOP) must never rewrite heart prices
        T.ClearRoomEntities()
        p:AddCoins(50)
        room:SetType(RoomType.ROOM_SHOP)
        local shopItem = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(260, 240), { price = PickupPrice.PRICE_ONE_HEART, seed = 40011 })
        assert(T.FireCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, shopItem.Variant, shopItem.Variant, shopItem.SubType, -1, PickupPrice.PRICE_ONE_HEART) == nil)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(shopItem.Price == PickupPrice.PRICE_ONE_HEART, "ROOM_SHOP must never rewrite prices")
    end,

    test_betrayal_deals_crit_no_recursion_and_devil_chance = function()
        local env = setupEnv({ coins = 30 })
        local p = env.player
        local room = Game():GetRoom()

        -- ROOM_SHOP purchase does NOT increment betrayalDeals
        room:SetType(RoomType.ROOM_SHOP)
        local shopPickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(260, 240), { price = 15 })
        T.TriggerShopPurchase(shopPickup, p, 15)
        local data = env.SaveManager.GetRelicData(p, "judas")
        assert((data.betrayalDeals or 0) == 0, "ROOM_SHOP purchase must not count as betrayal deal")

        -- Non-collectible Black Market consumables and 0-coin / PRICE_FREE freebies must NOT count
        room:SetType(RoomType.ROOM_BLACK_MARKET)
        local bmHeart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, Vector(220, 240), { price = 5 })
        local bmKey = T.SpawnPickup(PickupVariant.PICKUP_KEY, KeySubType.KEY_NORMAL, Vector(260, 240), { price = 5 })
        local bmPill = T.SpawnPickup(PickupVariant.PICKUP_PILL, 1, Vector(300, 240), { price = 5 })
        local bmFreeCollectible = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BREAKFAST, Vector(340, 240), { price = 0 })
        T.TriggerShopPurchase(bmHeart, p, 5)
        T.TriggerShopPurchase(bmKey, p, 5)
        T.TriggerShopPurchase(bmPill, p, 5)
        T.TriggerShopPurchase(bmFreeCollectible, p, 0)
        T.TriggerShopPurchase(bmFreeCollectible, p, PickupPrice.PRICE_FREE)
        assert((data.betrayalDeals or 0) == 0,
            "Black Market consumables and 0-coin/PRICE_FREE items must NOT increment betrayalDeals, got " .. tostring(data.betrayalDeals))

        -- 2 coin deals in ROOM_DEVIL + 1 heart deal in ROOM_BLACK_MARKET = 3 betrayalDeals
        room:SetType(RoomType.ROOM_DEVIL)
        local d1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = 15 })
        local d2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(340, 240), { price = PickupPrice.PRICE_TWO_HEARTS })
        T.TriggerShopPurchase(d1, p, 15)
        T.TriggerShopPurchase(d2, p, PickupPrice.PRICE_TWO_HEARTS)

        room:SetType(RoomType.ROOM_BLACK_MARKET)
        local b1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(300, 240), { price = PickupPrice.PRICE_ONE_SOUL_HEART })
        T.TriggerShopPurchase(b1, p, PickupPrice.PRICE_ONE_SOUL_HEART)

        assert(data.betrayalDeals == 3, "Expected 3 betrayal deals (coin + heart), got " .. tostring(data.betrayalDeals))

        -- Devil chance bonus: 0.30 + min(0.60, 3 * 0.12) = 0.66
        local boosted = T.TriggerDevilCalculate(0.30)
        assert(approxEqual(boosted, 0.66), "Expected devil chance 0.66 at 3 deals, got " .. tostring(boosted))

        -- Cap check at 6 deals: bonus capped at 0.60 (0.20 + 0.60 = 0.80) and total capped at 1.0
        data.betrayalDeals = 6
        assert(approxEqual(T.TriggerDevilCalculate(0.20), 0.80), "Devil chance bonus must cap at +0.60")
        assert(approxEqual(T.TriggerDevilCalculate(0.60), 1.00), "Devil chance total must cap at 1.00")

        -- Review Focus #1: crit amplifies damage WITHOUT recursion (3 deals -> 1.95x)
        data.betrayalDeals = 3
        forceRng(p, env.relic.itemId, { 0.0 }) -- guarantee crit (< 0.34)
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 100)
        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 10 })
        local hitCount = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            if ent == enemy then
                hitCount = hitCount + 1
            end
        end)

        enemy:TakeDamage(10, 0, { Entity = tear }, 0)
        assert(hitCount == 1, "Crit amplification must apply exactly ONE non-recursive hit, got " .. tostring(hitCount))
        assert(approxEqual(enemy.HitPoints, 100 - 19.5),
            "Expected HP = 80.5 after 10 * 1.95 crit, got " .. tostring(enemy.HitPoints))

        -- Non-holder attacker must NOT trigger crit
        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { damage = 10 })
        local otherTear = T.SpawnTear(other.Position, Vector(10, 0), other, { damage = 10 })
        enemy:TakeDamage(10, 0, { Entity = otherTear }, 0)
        assert(approxEqual(enemy.HitPoints, 80.5 - 10),
            "Non-holder attacker must not trigger Thirty Pieces crit, got " .. tostring(enemy.HitPoints))

        -- In-place REPENTOGON table return: MC_ENTITY_TAKE_DMG fires once and later cancel prevents all damage
        local preDmgHits = 0
        local cancelNext = false
        env.mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent)
            if ent == enemy then
                preDmgHits = preDmgHits + 1
                if cancelNext then
                    return false
                end
            end
            return nil
        end)
        local hpBeforeCancel = enemy.HitPoints
        cancelNext = true
        assert(enemy:TakeDamage(10, 0, { Entity = tear }, 0) == false, "Later callback returning false must cancel crit hit")
        assert(preDmgHits == 1, "Crit scaling must NOT re-dispatch MC_ENTITY_TAKE_DMG, got " .. tostring(preDmgHits))
        assert(approxEqual(enemy.HitPoints, hpBeforeCancel), "Cancelled crit hit must deal 0 damage")
    end,

    test_black_judas_continuity_save_continue_and_idempotent_init = function()
        local env = setupEnv({ damage = 3.5, coins = 30 }, false, PlayerType.PLAYER_JUDAS)
        local p = env.player
        local room = Game():GetRoom()

        -- Re-initialize to confirm idempotency
        env.ThirtyPieces.Init(env.mod, env.ctx)

        -- Bank 1 traitor kill (+0.12 perm dmg) and 2 betrayal deals
        room:SetClear(false)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 220), 20)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        foe:Kill()
        assert(countCoins(CoinSubType.COIN_PENNY) == 2, "Idempotent Init must not duplicate traitor coin drops")

        room:SetType(RoomType.ROOM_DEVIL)
        local d1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = 15 })
        local d2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(340, 240), { price = PickupPrice.PRICE_ONE_HEART })
        T.TriggerShopPurchase(d1, p, 15)
        T.TriggerShopPurchase(d2, p, PickupPrice.PRICE_ONE_HEART)

        -- Review Focus #5: Transform PLAYER_JUDAS -> PLAYER_BLACKJUDAS
        p:ChangePlayerType(PlayerType.PLAYER_BLACKJUDAS)
        assert(p:GetPlayerType() == PlayerType.PLAYER_BLACKJUDAS)
        local bjData = env.SaveManager.GetRelicData(p, "judas")
        assert(bjData.betrayalDeals == 2, "PLAYER_BLACKJUDAS must share betrayalDeals with PLAYER_JUDAS")
        assert(approxEqual(bjData.permRegicideDmg or 0, 0.12), "PLAYER_BLACKJUDAS must share permRegicideDmg")
        assert(approxEqual(T.TriggerDevilCalculate(0.25), 0.49), "PLAYER_BLACKJUDAS must retain +0.24 devil chance")

        -- Save & Continue preserves both fields
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local loadedData = env.SaveManager.GetRelicData(p, "judas")
        assert(loadedData.betrayalDeals == 2, "Save & Continue must preserve betrayalDeals")
        assert(approxEqual(loadedData.permRegicideDmg or 0, 0.12), "Save & Continue must preserve permRegicideDmg")

        -- Fresh run resets them
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local freshData = env.SaveManager.GetRelicData(p, "judas")
        assert((freshData.betrayalDeals or 0) == 0, "Fresh run must reset betrayalDeals")
        assert((freshData.permRegicideDmg or 0) == 0, "Fresh run must reset permRegicideDmg")
    end,

    test_get_shop_item_price_preempting_new_room_still_snapshots_and_reverts = function()
        local env = setupEnv({ coins = 35 })
        local p = env.player
        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_DEVIL)

        -- Case A: No matching live pedestal yet -> must return nil so vanilla sets true heart price first
        local unspawnedRes = T.FireCallback(
            ModCallbacks.MC_GET_SHOP_ITEM_PRICE,
            PickupVariant.PICKUP_COLLECTIBLE,
            PickupVariant.PICKUP_COLLECTIBLE,
            CollectibleType.COLLECTIBLE_SAD_ONION,
            -1,
            PickupPrice.PRICE_ONE_SOUL_HEART
        )
        assert(unspawnedRes == nil, "Must return nil when no matching live pedestal exists yet to snapshot")

        -- Spawning pedestal at true heart price then firing MC_POST_PICKUP_INIT snapshots -7 and converts to 15
        local initPed = T.SpawnPickup(
            PickupVariant.PICKUP_COLLECTIBLE,
            CollectibleType.COLLECTIBLE_SAD_ONION,
            Vector(220, 240),
            { price = PickupPrice.PRICE_ONE_SOUL_HEART, seed = 50001 }
        )
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, initPed.Variant, initPed)
        assert(initPed.Price == 15, "MC_POST_PICKUP_INIT must convert affordable PRICE_ONE_SOUL_HEART to 15")
        p:AddCoins(-30) -- 35 -> 5
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, initPed.Variant, initPed)
        assert(initPed.Price == PickupPrice.PRICE_ONE_SOUL_HEART,
            "MC_POST_PICKUP_INIT snapshot must restore PRICE_ONE_SOUL_HEART when coins drop, got " .. tostring(initPed.Price))

        -- Case B: Live pedestals where MC_GET_SHOP_ITEM_PRICE mutates pickup.Price BEFORE MC_POST_NEW_ROOM / UPDATE
        T.ClearRoomEntities()
        p:AddCoins(30) -- 5 -> 35
        local d1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = PickupPrice.PRICE_ONE_HEART, seed = 50011, shopItemId = 1 })
        local d2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SACRED_HEART, Vector(340, 240), { price = PickupPrice.PRICE_TWO_HEARTS, seed = 50012, shopItemId = 2 })
        local d3 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_INNER_EYE, Vector(420, 240), { price = PickupPrice.PRICE_ONE_SOUL_HEART, seed = 50013, shopItemId = 3 })

        for _, ped in ipairs({ d1, d2, d3 }) do
            local rewritten = T.FireCallback(
                ModCallbacks.MC_GET_SHOP_ITEM_PRICE,
                ped.Variant,
                ped.Variant,
                ped.SubType,
                ped.ShopItemId,
                ped.Price
            )
            if rewritten ~= nil then
                ped.Price = rewritten
            end
        end
        assert(d1.Price == 15 and d2.Price == 30 and d3.Price == 15, "MC_GET_SHOP_ITEM_PRICE must rewrite affordable deals")

        -- Buy d1 directly WITHOUT calling MC_POST_NEW_ROOM or MC_POST_PICKUP_UPDATE first
        p:AddCoins(-15) -- 35 -> 20
        T.TriggerShopPurchase(d1, p, 15)
        assert(d2.Price == PickupPrice.PRICE_TWO_HEARTS,
            "d2 must immediately revert to exact PRICE_TWO_HEARTS (-2) even when MC_GET_SHOP_ITEM_PRICE ran first, got " .. tostring(d2.Price))
        assert(d3.Price == 15, "d3 must remain 15 coins while holder has 20 coins")

        -- Buy d2 (drop 20 -> 5): d3 must revert to exact PRICE_ONE_SOUL_HEART (-7), not -1
        p:AddCoins(-15) -- 20 -> 5
        T.TriggerShopPurchase(d2, p, PickupPrice.PRICE_TWO_HEARTS)
        assert(d3.Price == PickupPrice.PRICE_ONE_SOUL_HEART,
            "d3 must immediately revert to exact PRICE_ONE_SOUL_HEART (-7), got " .. tostring(d3.Price))
    end,

    test_non_holder_unaffected = function()
        local env = setupEnv({ damage = 3.5, coins = 50 }, true, PlayerType.PLAYER_JUDAS) -- skipRelic
        local p = env.player
        local room = Game():GetRoom()

        -- No traitor marking
        room:SetClear(false)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 220), 20)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(#findMarkedEnemies(env, { foe }) == 0)
        foe:Kill()
        assert(countCoins() == 0)

        -- No devil deal price rewrite
        room:SetType(RoomType.ROOM_DEVIL)
        local d1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = PickupPrice.PRICE_ONE_HEART })
        assert(T.FireCallback(ModCallbacks.MC_GET_SHOP_ITEM_PRICE, d1.Variant, d1.Variant, d1.SubType, -1, PickupPrice.PRICE_ONE_HEART) == nil)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(d1.Price == PickupPrice.PRICE_ONE_HEART)

        -- No betrayal deal stack or devil chance boost
        T.TriggerShopPurchase(d1, p, PickupPrice.PRICE_ONE_HEART)
        assert(T.TriggerDevilCalculate(0.30) == nil)
    end,
}
