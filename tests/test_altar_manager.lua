local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function setupEnv(hooks, poolHooks)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("ApexRelicsAltarTest", 1)
    loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local PoolManager = loadFresh("scripts.core.pool_manager")
    PoolManager.Init(mod, poolHooks)
    local AltarManager = loadFresh("scripts.core.altar_manager")
    AltarManager.Init(mod, hooks)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return AltarManager, PoolManager, SaveManager, Registry, mod
end

local function registerVanillaTestItems()
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SAD_ONION, { Name = "Sad Onion", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_INNER_EYE, { Name = "Inner Eye", Type = ItemType.ITEM_PASSIVE, Quality = 2 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SPOON_BENDER, { Name = "Spoon Bender", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_MAGIC_MUSHROOM, { Name = "Magic Mushroom", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_D6, { Name = "The D6", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_POLAROID, { Name = "The Polaroid", Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_QUEST })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_NEGATIVE, { Name = "The Negative", Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_QUEST })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_KEY_PIECE_1, { Name = "Key Piece 1", Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_QUEST })
    -- Custom non-quest passive without TAG_QUEST simulating a Polaroid-like excluded item check is covered by IDs above;
    -- also register a custom quest passive (non-Polaroid) to test TAG_QUEST filtering generically.
    T.RegisterCollectibleConfig(650, { Name = "Quest Relic Mock", Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_QUEST })
    -- Simulate Polaroid/Negative missing TAG_QUEST flag to ensure explicit ID exclusion also protects them.
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_NEGATIVE, { Name = "The Negative (NoTag)", Type = ItemType.ITEM_PASSIVE, Tags = 0 })
end

local function setMomRoom(stage, stageType, roomType, bossId, curses)
    local game = Game()
    local level = game:GetLevel()
    local room = game:GetRoom()
    level:SetStage(stage or LevelStage.STAGE3_2, stageType or StageType.STAGETYPE_ORIGINAL)
    T.SetCurses(curses or 0)
    room:SetType(roomType or RoomType.ROOM_BOSS)
    room:SetBossID(bossId ~= nil and bossId or 6)
end

local function findAltarForSlot(slotKey)
    for _, p in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)) do
        local data = p:GetData()
        if data.ApexIsAltar == true and data.ApexOwnerSlotKey == slotKey then
            return p
        end
    end
    return nil
end

return {
    ["IsMomBossRoom matches Depths/Necropolis/Dank/Mausoleum/Gehenna II and XL Mom only"] = function()
        local AltarManager = setupEnv()

        local validStageTypes = {
            StageType.STAGETYPE_ORIGINAL,
            StageType.STAGETYPE_WOTL,
            StageType.STAGETYPE_AFTERBIRTH,
            StageType.STAGETYPE_REPENTANCE,
            StageType.STAGETYPE_REPENTANCE_B,
        }
        for _, st in ipairs(validStageTypes) do
            setMomRoom(LevelStage.STAGE3_2, st, RoomType.ROOM_BOSS, 6, 0)
            assert(AltarManager.IsMomBossRoom() == true, "Expected Mom boss room true for stageType=" .. tostring(st))
        end

        -- BossID 0 (unset in minimal mocks) is allowed on STAGE3_2 BOSS room
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 0, 0)
        assert(AltarManager.IsMomBossRoom() == true)

        -- Curse of the Labyrinth (XL): STAGE3_1 with Mom BossID 6 -> true; non-Mom boss -> false
        setMomRoom(LevelStage.STAGE3_1, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 6, LevelCurse.CURSE_OF_LABYRINTH)
        assert(AltarManager.IsMomBossRoom() == true)
        setMomRoom(LevelStage.STAGE3_1, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 17, LevelCurse.CURSE_OF_LABYRINTH)
        assert(AltarManager.IsMomBossRoom() == false)

        -- STAGE3_1 without Labyrinth -> false
        setMomRoom(LevelStage.STAGE3_1, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 6, 0)
        assert(AltarManager.IsMomBossRoom() == false)

        -- Mausoleum II / Gehenna II Mom (BossType.MAUS_MOM = 89) and XL Mausoleum Mom -> true
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_REPENTANCE, RoomType.ROOM_BOSS, 89, 0)
        assert(AltarManager.IsMomBossRoom() == true)
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_REPENTANCE_B, RoomType.ROOM_BOSS, 89, 0)
        assert(AltarManager.IsMomBossRoom() == true)
        setMomRoom(LevelStage.STAGE3_1, StageType.STAGETYPE_REPENTANCE, RoomType.ROOM_BOSS, 89, LevelCurse.CURSE_OF_LABYRINTH)
        assert(AltarManager.IsMomBossRoom() == true)

        -- Mom's Heart (bossId 8), Mausoleum Mom's Heart (bossId 90), or Womb II (STAGE4_2) -> false
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 8, 0)
        assert(AltarManager.IsMomBossRoom() == false)
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_REPENTANCE, RoomType.ROOM_BOSS, 90, 0)
        assert(AltarManager.IsMomBossRoom() == false)
        setMomRoom(LevelStage.STAGE4_2, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 8, 0)
        assert(AltarManager.IsMomBossRoom() == false)
        setMomRoom(LevelStage.STAGE4_2, StageType.STAGETYPE_REPENTANCE, RoomType.ROOM_BOSS, 90, 0)
        assert(AltarManager.IsMomBossRoom() == false)

        -- Non-boss rooms -> false
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_TREASURE, 6, 0)
        assert(AltarManager.IsMomBossRoom() == false)
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSSRUSH, 6, 0)
        assert(AltarManager.IsMomBossRoom() == false)

        -- Greed / Greedier -> false
        setMomRoom(LevelStage.STAGE3_2, StageType.STAGETYPE_ORIGINAL, RoomType.ROOM_BOSS, 6, 0)
        T.SetGreedMode(true)
        assert(AltarManager.IsMomBossRoom() == false)

        -- Death Certificate dimension -> false
        T.SetGreedMode(false)
        T.SetDimension(Dimension.DEATH_CERTIFICATE)
        assert(AltarManager.IsMomBossRoom() == false)
    end,

    ["standard archetype sacrifices 1 eligible passive (>=2), 1 full heart (<2), and never kills at 1/2 heart"] = function()
        local events = {}
        local AltarManager, _, SaveManager, Registry = setupEnv({
            onRelicCollected = function(player, relicDef)
                events[#events + 1] = { player = player, key = relicDef.key }
            end,
        })
        registerVanillaTestItems()
        setMomRoom()

        local isaacDef = Registry.GetByKey("isaac")
        local magDef = Registry.GetByKey("magdalene")

        -- Case A: >= 2 eligible passives plus excluded items (quest, Polaroid, Negative, active, Apex Relic)
        local pA = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        pA:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        pA:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)
        pA:AddCollectible(CollectibleType.COLLECTIBLE_D6, 0, true)
        pA:AddCollectible(CollectibleType.COLLECTIBLE_POLAROID, 0, true)
        pA:AddCollectible(CollectibleType.COLLECTIBLE_NEGATIVE, 0, true)
        pA:AddCollectible(650, 0, true)
        -- Inject foreign Apex Relic directly so PoolManager doesn't mark Isaac's own slot collected before the altar test.
        pA._collectibles[magDef.itemId] = 1

        local planA = AltarManager.EvaluateCost(pA, isaacDef)
        assert(planA.kind == "passive", "Expected passive cost, got " .. tostring(planA.kind))
        assert(#planA.passiveCandidates == 2, "Only 2 eligible passives should be candidates, got " .. tostring(#planA.passiveCandidates))

        local altarA = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, isaacDef.itemId, Vector(200, 200), { seed = 4100 })
        altarA:GetData().ApexIsAltar = true
        altarA:GetData().ApexIsQ5 = true
        altarA:GetData().ApexOwnerSlotKey = SaveManager.GetPlayerSlotKey(pA)
        altarA:GetData().ApexOwnerRelicKey = isaacDef.key
        altarA:GetData().ApexRelicId = isaacDef.itemId

        assert(AltarManager.TryPurchaseAltar(altarA, pA) == true)
        assert(pA:HasCollectible(isaacDef.itemId) == true)
        assert(pA:HasCollectible(CollectibleType.COLLECTIBLE_D6) == true, "Active item must never be sacrificed")
        assert(pA:HasCollectible(CollectibleType.COLLECTIBLE_POLAROID) == true, "Polaroid must never be sacrificed")
        assert(pA:HasCollectible(CollectibleType.COLLECTIBLE_NEGATIVE) == true, "Negative must never be sacrificed")
        assert(pA:HasCollectible(650) == true, "Quest item must never be sacrificed")
        assert(pA:HasCollectible(magDef.itemId) == true, "Apex Relic must never be sacrificed")
        local remainingEligible = pA:GetCollectibleNum(CollectibleType.COLLECTIBLE_SAD_ONION) + pA:GetCollectibleNum(CollectibleType.COLLECTIBLE_INNER_EYE)
        assert(remainingEligible == 1, "Exactly 1 eligible passive should be removed, remaining=" .. tostring(remainingEligible))
        assert(altarA:Exists() == false)
        assert(#events == 1)

        -- Case B: < 2 passives with 3 full red hearts -> deducts 1 full heart (2 half-hearts)
        local AltarManager2, _, SaveManager2, Registry2 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local isaacDef2 = Registry2.GetByKey("isaac")
        local pB = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6, soulHearts = 0 })
        pB:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        pB:AddCollectible(CollectibleType.COLLECTIBLE_POLAROID, 0, true)
        pB:AddCollectible(CollectibleType.COLLECTIBLE_NEGATIVE, 0, true)
        pB:AddCollectible(CollectibleType.COLLECTIBLE_D6, 0, true)

        local planB = AltarManager2.EvaluateCost(pB, isaacDef2)
        assert(planB.kind == "heart")
        assert(planB.hearts == 2)
        local altarB = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, isaacDef2.itemId, Vector(200, 200), { seed = 4101 })
        altarB:GetData().ApexIsAltar = true
        altarB:GetData().ApexIsQ5 = true
        altarB:GetData().ApexOwnerSlotKey = SaveManager2.GetPlayerSlotKey(pB)
        altarB:GetData().ApexOwnerRelicKey = isaacDef2.key
        altarB:GetData().ApexRelicId = isaacDef2.itemId

        assert(AltarManager2.TryPurchaseAltar(altarB, pB) == true)
        assert(pB:GetHearts() == 4, "Expected 4 half-hearts left after paying 1 full heart, got " .. tostring(pB:GetHearts()))
        assert(pB:HasCollectible(CollectibleType.COLLECTIBLE_SAD_ONION) == true)
        assert(pB:HasCollectible(isaacDef2.itemId) == true)

        -- Case C: < 2 passives with ONLY 1/2 red heart -> non-lethal (keeps 1 half-heart!)
        local AltarManager3, _, SaveManager3, Registry3 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local isaacDef3 = Registry3.GetByKey("isaac")
        local pC = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 1, maxHearts = 2, soulHearts = 0 })
        local planC = AltarManager3.EvaluateCost(pC, isaacDef3)
        assert(planC.kind == "heart")
        assert(planC.hearts == 0, "Half-heart player must not be charged fatal HP")
        local altarC = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, isaacDef3.itemId, Vector(200, 200), { seed = 4102 })
        altarC:GetData().ApexIsAltar = true
        altarC:GetData().ApexIsQ5 = true
        altarC:GetData().ApexOwnerSlotKey = SaveManager3.GetPlayerSlotKey(pC)
        altarC:GetData().ApexOwnerRelicKey = isaacDef3.key
        altarC:GetData().ApexRelicId = isaacDef3.itemId

        assert(AltarManager3.TryPurchaseAltar(altarC, pC) == true)
        assert(pC:GetHearts() == 1 and pC:IsDead() == false, "Player with 1/2 heart must survive with 1/2 heart")
        assert(pC:HasCollectible(isaacDef3.itemId) == true)

        -- Case D: < 2 passives with ONLY 1/2 soul heart -> non-lethal (keeps 1 half soul heart!)
        local AltarManager4, _, SaveManager4, Registry4 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local bbDef = Registry4.GetByKey("bluebaby")
        local pD = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY, { controllerIndex = 0, hearts = 0, maxHearts = 0, soulHearts = 1 })
        local planD = AltarManager4.EvaluateCost(pD, bbDef)
        assert(planD.kind == "heart" and planD.hearts == 0)
        local altarD = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, bbDef.itemId, Vector(200, 200), { seed = 4103 })
        altarD:GetData().ApexIsAltar = true
        altarD:GetData().ApexIsQ5 = true
        altarD:GetData().ApexOwnerSlotKey = SaveManager4.GetPlayerSlotKey(pD)
        altarD:GetData().ApexOwnerRelicKey = bbDef.key
        altarD:GetData().ApexRelicId = bbDef.itemId

        assert(AltarManager4.TryPurchaseAltar(altarD, pD) == true)
        assert(pD:GetSoulHearts() == 1 and pD:IsDead() == false)
        assert(pD:HasCollectible(bbDef.itemId) == true)
    end,

    ["wealth archetype handles >=30 coins, 12 coins + >=2 passives, and 0 coins + <2 passives cleanly"] = function()
        -- 1. >=30 coins -> coins (-30)
        local AltarManager, _, SaveManager, Registry = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local cainDef = Registry.GetByKey("cain")
        local p1 = T.CreatePlayer(PlayerType.PLAYER_CAIN, { controllerIndex = 0, coins = 45 })
        p1:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        p1:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)

        local plan1 = AltarManager.EvaluateCost(p1, cainDef)
        assert(plan1.kind == "coins" and plan1.coins == 30)
        local altar1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, cainDef.itemId, Vector(200, 200), { seed = 4201 })
        altar1:GetData().ApexIsAltar = true
        altar1:GetData().ApexIsQ5 = true
        altar1:GetData().ApexOwnerSlotKey = SaveManager.GetPlayerSlotKey(p1)
        altar1:GetData().ApexOwnerRelicKey = cainDef.key
        altar1:GetData().ApexRelicId = cainDef.itemId
        assert(AltarManager.TryPurchaseAltar(altar1, p1) == true)
        assert(p1:GetNumCoins() == 15)
        assert(p1:HasCollectible(CollectibleType.COLLECTIBLE_SAD_ONION) and p1:HasCollectible(CollectibleType.COLLECTIBLE_INNER_EYE))
        assert(p1:HasCollectible(cainDef.itemId))

        -- 2. 12 coins + >=2 passives -> coins_and_passive (clears 12 coins + removes 1 passive)
        local AltarManager2, _, SaveManager2, Registry2 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local keeperDef = Registry2.GetByKey("keeper")
        local p2 = T.CreatePlayer(PlayerType.PLAYER_KEEPER, { controllerIndex = 0, coins = 12, hearts = 4, maxHearts = 4 })
        p2:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        p2:AddCollectible(CollectibleType.COLLECTIBLE_SPOON_BENDER, 0, true)

        local plan2 = AltarManager2.EvaluateCost(p2, keeperDef)
        assert(plan2.kind == "coins_and_passive" and plan2.coins == 12 and #plan2.passiveCandidates == 2)
        local altar2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, keeperDef.itemId, Vector(200, 200), { seed = 4202 })
        altar2:GetData().ApexIsAltar = true
        altar2:GetData().ApexIsQ5 = true
        altar2:GetData().ApexOwnerSlotKey = SaveManager2.GetPlayerSlotKey(p2)
        altar2:GetData().ApexOwnerRelicKey = keeperDef.key
        altar2:GetData().ApexRelicId = keeperDef.itemId
        assert(AltarManager2.TryPurchaseAltar(altar2, p2) == true)
        assert(p2:GetNumCoins() == 0)
        assert(p2:GetCollectibleNum(CollectibleType.COLLECTIBLE_SAD_ONION) + p2:GetCollectibleNum(CollectibleType.COLLECTIBLE_SPOON_BENDER) == 1)
        assert(p2:GetHearts() == 4, "Wealth archetype must not deduct HP")
        assert(p2:HasCollectible(keeperDef.itemId))

        -- 3. 0 coins + <2 passives -> coins_all (no soft-lock, no death)
        local AltarManager3, _, SaveManager3, Registry3 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local tKeeperDef = Registry3.GetByKey("t_keeper")
        local p3 = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B, { controllerIndex = 0, coins = 0, hearts = 2, maxHearts = 2 })
        local plan3 = AltarManager3.EvaluateCost(p3, tKeeperDef)
        assert(plan3.kind == "coins_all" and plan3.coins == 0)
        local altar3 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, tKeeperDef.itemId, Vector(200, 200), { seed = 4203 })
        altar3:GetData().ApexIsAltar = true
        altar3:GetData().ApexIsQ5 = true
        altar3:GetData().ApexOwnerSlotKey = SaveManager3.GetPlayerSlotKey(p3)
        altar3:GetData().ApexOwnerRelicKey = tKeeperDef.key
        altar3:GetData().ApexRelicId = tKeeperDef.itemId
        assert(AltarManager3.TryPurchaseAltar(altar3, p3) == true)
        assert(p3:GetNumCoins() == 0 and p3:GetHearts() == 2 and p3:IsDead() == false)
        assert(p3:HasCollectible(tKeeperDef.itemId))
    end,

    ["fragile archetype (Lost / T. Lost) sacrifices passive if >=2 else grants free with zero HP cost"] = function()
        local AltarManager, _, SaveManager, Registry = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local lostDef = Registry.GetByKey("lost")
        local p1 = T.CreatePlayer(PlayerType.PLAYER_THELOST, { controllerIndex = 0, hearts = 0, maxHearts = 0, soulHearts = 1 })
        p1:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        p1:AddCollectible(CollectibleType.COLLECTIBLE_MAGIC_MUSHROOM, 0, true)

        local plan1 = AltarManager.EvaluateCost(p1, lostDef)
        assert(plan1.kind == "passive" and #plan1.passiveCandidates == 2)
        local altar1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, lostDef.itemId, Vector(200, 200), { seed = 4301 })
        altar1:GetData().ApexIsAltar = true
        altar1:GetData().ApexIsQ5 = true
        altar1:GetData().ApexOwnerSlotKey = SaveManager.GetPlayerSlotKey(p1)
        altar1:GetData().ApexOwnerRelicKey = lostDef.key
        altar1:GetData().ApexRelicId = lostDef.itemId
        assert(AltarManager.TryPurchaseAltar(altar1, p1) == true)
        assert(p1:GetSoulHearts() == 1)
        assert(p1:GetCollectibleNum(CollectibleType.COLLECTIBLE_SAD_ONION) + p1:GetCollectibleNum(CollectibleType.COLLECTIBLE_MAGIC_MUSHROOM) == 1)
        assert(p1:HasCollectible(lostDef.itemId))

        -- T. Lost with <2 passives -> free
        local AltarManager2, _, SaveManager2, Registry2 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local tLostDef = Registry2.GetByKey("t_lost")
        local p2 = T.CreatePlayer(PlayerType.PLAYER_THELOST_B, { controllerIndex = 0, hearts = 0, maxHearts = 0, soulHearts = 1 })
        p2:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)

        local plan2 = AltarManager2.EvaluateCost(p2, tLostDef)
        assert(plan2.kind == "free")
        local altar2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, tLostDef.itemId, Vector(200, 200), { seed = 4302 })
        altar2:GetData().ApexIsAltar = true
        altar2:GetData().ApexIsQ5 = true
        altar2:GetData().ApexOwnerSlotKey = SaveManager2.GetPlayerSlotKey(p2)
        altar2:GetData().ApexOwnerRelicKey = tLostDef.key
        altar2:GetData().ApexRelicId = tLostDef.itemId
        assert(AltarManager2.TryPurchaseAltar(altar2, p2) == true)
        assert(p2:GetSoulHearts() == 1 and p2:HasCollectible(CollectibleType.COLLECTIBLE_SAD_ONION))
        assert(p2:HasCollectible(tLostDef.itemId))
    end,

    ["spawn guards trigger once on MC_PRE_SPAWN_CLEAN_AWARD and respect config, collected, HasAltarSpawned, Greed, and Strawman"] = function()
        -- Normal spawn via MC_PRE_SPAWN_CLEAN_AWARD (must return nil so vanilla Polaroid/Negative/trapdoor still spawn)
        local AltarManager, _, SaveManager, Registry = setupEnv()
        setMomRoom()
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local _strawman = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, { controllerIndex = 1, parent = p1 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId

        local res = T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, RNG(), Vector(320, 280))
        assert(res == nil, "MC_PRE_SPAWN_CLEAN_AWARD must return nil so vanilla rewards spawn")
        assert(SaveManager.HasAltarSpawned() == true)

        local pickups = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)
        assert(#pickups == 1, "Expected 1 altar (Strawman puppet skipped), got " .. tostring(#pickups))
        assert(pickups[1].SubType == genesisId)
        assert(pickups[1]:GetData().ApexIsAltar == true)
        assert(pickups[1]:GetData().ApexIsQ5 == true)
        assert(pickups[1]:GetData().ApexOwnerSlotKey == slot1)
        assert(pickups[1]:GetData().ApexOwnerRelicKey == "isaac")

        -- Second call blocked by HasAltarSpawned()
        assert(AltarManager.TrySpawnMomAltars() == 0)

        -- Already collected -> 0 spawned
        local AltarManager2, _, SaveManager2 = setupEnv()
        setMomRoom()
        local p2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        SaveManager2.MarkRelicCollected(SaveManager2.GetPlayerSlotKey(p2))
        assert(AltarManager2.TrySpawnMomAltars() == 0)
        assert(SaveManager2.HasAltarSpawned() == false)

        -- pityAltarEnabled == false -> 0 spawned
        local AltarManager3, _, SaveManager3 = setupEnv()
        setMomRoom()
        T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        SaveManager3.GetConfig().pityAltarEnabled = false
        assert(AltarManager3.TrySpawnMomAltars() == 0)
        assert(SaveManager3.HasAltarSpawned() == false)

        -- Greed mode -> 0 spawned
        local AltarManager4, _, SaveManager4 = setupEnv()
        setMomRoom()
        T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        T.SetGreedMode(true)
        assert(AltarManager4.TrySpawnMomAltars() == 0)
        assert(SaveManager4.HasAltarSpawned() == false)
    end,

    ["FindSafeAltarPosition avoids Polaroid/Negative, trapdoor center, Boss Rush walls, doors, and existing positions"] = function()
        local AltarManager = setupEnv()
        setMomRoom()
        local room = Game():GetRoom()
        local center = room:GetCenterPos()
        local topLeft = room:GetTopLeftPos()
        local bottomRight = room:GetBottomRightPos()

        local forbidden = {
            center,
            Vector(center.X - 40, center.Y), -- Polaroid
            Vector(center.X + 40, center.Y), -- Negative
            Vector(center.X, center.Y - 80), -- Trapdoor
            Vector(center.X, topLeft.Y),     -- Top wall / Boss Rush
            Vector(center.X, bottomRight.Y), -- Bottom wall / door
            Vector(topLeft.X, center.Y),     -- Left wall / door
            Vector(bottomRight.X, center.Y), -- Right wall / door
        }

        local chosen = {}
        for i = 1, 4 do
            local pos = AltarManager.FindSafeAltarPosition(room, chosen)
            assert(pos.X >= topLeft.X + 20 and pos.X <= bottomRight.X - 20, "Altar X out of inner bounds: " .. tostring(pos))
            assert(pos.Y >= topLeft.Y + 20 and pos.Y <= bottomRight.Y - 20, "Altar Y out of inner bounds: " .. tostring(pos))
            for _, f in ipairs(forbidden) do
                assert(pos:Distance(f) >= 56, "Altar #" .. i .. " too close to forbidden spot " .. tostring(f) .. ": " .. tostring(pos))
            end
            for _, prev in ipairs(chosen) do
                assert(pos:Distance(prev) >= 48, "Altar #" .. i .. " overlaps previous altar " .. tostring(prev) .. ": " .. tostring(pos))
            end
            chosen[#chosen + 1] = pos
        end
    end,

    ["Jacob & Esau spawn exactly 1 shared altar; Esau pays and unlocks for both"] = function()
        local events = {}
        local AltarManager, _, SaveManager, Registry = setupEnv({
            onRelicCollected = function(player, relicDef)
                events[#events + 1] = { player = player, key = relicDef.key }
            end,
        })
        registerVanillaTestItems()
        setMomRoom()

        local jacob = T.CreatePlayer(PlayerType.PLAYER_JACOB, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        local esau = T.CreatePlayer(PlayerType.PLAYER_ESAU, { controllerIndex = 1, hearts = 6, maxHearts = 6 })
        jacob._otherTwin = esau
        esau._otherTwin = jacob
        local slot = SaveManager.GetPlayerSlotKey(jacob)
        assert(slot == SaveManager.GetPlayerSlotKey(esau))

        local knotId = Registry.GetByKey("jacob_esau").itemId
        assert(AltarManager.TrySpawnMomAltars() == 1, "Jacob & Esau must spawn exactly 1 shared altar")
        local altar = findAltarForSlot(slot)
        assert(altar ~= nil and altar.SubType == knotId)

        -- Esau touches and pays; both twins receive Twinbound Knot & slot is collected
        assert(AltarManager.TryPurchaseAltar(altar, esau) == true)
        assert(esau:GetHearts() == 4, "Touching twin (Esau) must pay the cost")
        assert(jacob:GetHearts() == 6, "Non-touching twin (Jacob) must not be charged")
        assert(esau:HasCollectible(knotId) == true)
        assert(jacob:HasCollectible(knotId) == true)
        assert(SaveManager.HasRelicCollected(slot) == true)
        assert(#events == 1 and events[1].player == esau and events[1].key == "jacob_esau")
    end,

    ["Local Co-op locks P1 and P2 altars strictly; dual Isaacs get 2 separate altars"] = function()
        local sharedEvents = {}
        local sharedHook = {
            onRelicCollected = function(player, relicDef)
                sharedEvents[#sharedEvents + 1] = { player = player, key = relicDef.key }
            end,
        }
        -- Pass the SAME hook to BOTH PoolManager and AltarManager to verify no double-trigger!
        local AltarManager, PoolManager, SaveManager, Registry = setupEnv(sharedHook, sharedHook)
        registerVanillaTestItems()
        setMomRoom()

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, { controllerIndex = 1, hearts = 8, maxHearts = 8 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local slot2 = SaveManager.GetPlayerSlotKey(p2)
        local genesisId = Registry.GetByKey("isaac").itemId

        assert(AltarManager.TrySpawnMomAltars() == 2)
        local altar1 = findAltarForSlot(slot1)
        local altar2 = findAltarForSlot(slot2)
        assert(altar1 ~= nil and altar2 ~= nil and altar1:GetData().ApexOwnerSlotKey ~= altar2:GetData().ApexOwnerSlotKey)
        assert(altar1.Position:Distance(altar2.Position) >= 48)

        -- P2 Magdalene touches P1 Isaac's Mom Altar -> blocked, pays nothing
        assert(PoolManager.IsAllowedOwner(altar1, p2) == false)
        assert(AltarManager.TryPurchaseAltar(altar1, p2) == false)
        local colBlocked = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, altar1.Variant, altar1, p2, false)
        assert(colBlocked == false)
        assert(p2:GetHearts() == 8 and p2:HasCollectible(genesisId) == false)
        assert(altar1:Exists() == true)
        assert(SaveManager.HasRelicCollected(slot1) == false)

        -- Price label renders before purchase
        local rendered = {}
        local origRender = Isaac.RenderText
        Isaac.RenderText = function(str, x, y, r, g, b, a)
            rendered[#rendered + 1] = { str = str, x = x, y = y, r = r, g = g, b = b, a = a }
        end
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar1.Variant, altar1, Vector(0, 0))
        Isaac.RenderText = origRender
        assert(#rendered == 1 and rendered[1].str == "1 Heart", "Expected price label '1 Heart', got " .. tostring(rendered[1] and rendered[1].str))

        -- P1 Isaac collides and succeeds (exactly 1 onRelicCollected event, no double-charge!)
        local colP1 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, altar1.Variant, altar1, p1, false)
        assert(colP1 == false, "Handled altar purchase must cancel vanilla collision to avoid double pickup")
        assert(p1:GetHearts() == 4)
        assert(p1:HasCollectible(genesisId) == true)
        assert(altar1:Exists() == false)
        assert(#sharedEvents == 1, "onRelicCollected must fire exactly once (no double-trigger with PoolManager)")

        -- Repeated purchase call on already-paid altar does not double-charge
        assert(AltarManager.TryPurchaseAltar(altar1, p1) == false)
        assert(p1:GetHearts() == 4)

        -- Two Local Co-op Isaacs get 2 separate owner-locked altars
        local AltarManagerDual, _, SaveManagerDual = setupEnv()
        setMomRoom()
        local i1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local i2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        assert(SaveManagerDual.GetPlayerSlotKey(i1) ~= SaveManagerDual.GetPlayerSlotKey(i2))
        assert(AltarManagerDual.TrySpawnMomAltars() == 2)
        local a1 = findAltarForSlot(SaveManagerDual.GetPlayerSlotKey(i1))
        local a2 = findAltarForSlot(SaveManagerDual.GetPlayerSlotKey(i2))
        assert(a1 ~= nil and a2 ~= nil)
        assert(AltarManagerDual.TryPurchaseAltar(a1, i2) == false)
        assert(AltarManagerDual.TryPurchaseAltar(a2, i1) == false)
    end,

    ["onPostPickupRender caches CostPlan across steady frames and invalidates on coins, items, hearts, and new room"] = function()
        local AltarManager, _, SaveManager = setupEnv()
        registerVanillaTestItems()
        setMomRoom()

        local cain = T.CreatePlayer(PlayerType.PLAYER_CAIN, { controllerIndex = 0, coins = 12, hearts = 6, maxHearts = 6 })
        cain:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        cain:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)
        assert(AltarManager.TrySpawnMomAltars() == 1)
        local altar = findAltarForSlot(SaveManager.GetPlayerSlotKey(cain))
        assert(altar ~= nil)

        local evalCalls = 0
        local origEval = AltarManager.EvaluateCost
        AltarManager.EvaluateCost = function(...)
            evalCalls = evalCalls + 1
            return origEval(...)
        end

        local cfgCalls = 0
        local itemConfig = Isaac.GetItemConfig()
        local origGetCollectible = itemConfig.GetCollectible
        itemConfig.GetCollectible = function(...)
            cfgCalls = cfgCalls + 1
            return origGetCollectible(...)
        end

        local rendered = {}
        local origRender = Isaac.RenderText
        Isaac.RenderText = function(str, x, y, r, g, b, a)
            rendered[#rendered + 1] = str
        end

        -- 10 consecutive steady frames: only 1 EvaluateCost and 1 ItemConfig scan
        local firstFrameCfgCalls = nil
        for i = 1, 10 do
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar.Variant, altar, Vector(0, 0))
            if i == 1 then
                firstFrameCfgCalls = cfgCalls
                assert(firstFrameCfgCalls > 0, "Expected initial ItemConfig scan on first render frame")
            end
        end
        assert(evalCalls == 1, "Expected 1 EvaluateCost across 10 steady frames, got " .. tostring(evalCalls))
        assert(cfgCalls == firstFrameCfgCalls, "Expected zero extra ItemConfig scans on steady frames")
        assert(rendered[#rendered] == "12c + 1 Item", "Unexpected label: " .. tostring(rendered[#rendered]))

        -- Coin change invalidates cache immediately
        cain:AddCoins(20) -- 32 coins
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar.Variant, altar, Vector(0, 0))
        assert(evalCalls == 2, "Expected cache invalidation after coin change")
        assert(rendered[#rendered] == "30c", "Expected updated label '30c', got " .. tostring(rendered[#rendered]))
        local postCoinCfgCalls = cfgCalls
        for _ = 1, 5 do
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar.Variant, altar, Vector(0, 0))
        end
        assert(evalCalls == 2 and cfgCalls == postCoinCfgCalls, "Expected cached result after coin change stabilized")

        -- Item change invalidates cache immediately
        cain:AddCoins(-20) -- back to 12 coins
        cain:RemoveCollectible(CollectibleType.COLLECTIBLE_SAD_ONION) -- 1 passive left
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar.Variant, altar, Vector(0, 0))
        assert(evalCalls == 3, "Expected cache invalidation after item removal")
        assert(rendered[#rendered] == "All 12c", "Expected updated label 'All 12c', got " .. tostring(rendered[#rendered]))

        -- MC_POST_NEW_ROOM clears render cache
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar.Variant, altar, Vector(0, 0))
        assert(evalCalls == 4, "Expected MC_POST_NEW_ROOM to clear render cache")

        -- Standard archetype: heart change invalidates cache immediately
        local AltarManager2, _, SaveManager2 = setupEnv()
        registerVanillaTestItems()
        setMomRoom()
        local isaac = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        assert(AltarManager2.TrySpawnMomAltars() == 1)
        local altar2 = findAltarForSlot(SaveManager2.GetPlayerSlotKey(isaac))
        local evalCalls2 = 0
        local origEval2 = AltarManager2.EvaluateCost
        AltarManager2.EvaluateCost = function(...)
            evalCalls2 = evalCalls2 + 1
            return origEval2(...)
        end
        rendered = {}
        local origRender2 = Isaac.RenderText
        Isaac.RenderText = function(str)
            rendered[#rendered + 1] = str
        end
        for _ = 1, 10 do
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar2.Variant, altar2, Vector(0, 0))
        end
        assert(evalCalls2 == 1 and rendered[#rendered] == "1 Heart")
        isaac:AddHearts(-5) -- down to 1 half-heart
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, altar2.Variant, altar2, Vector(0, 0))
        assert(evalCalls2 == 2 and rendered[#rendered] == "Free (Last HP)")

        -- Restore global test doubles
        AltarManager.EvaluateCost = origEval
        AltarManager2.EvaluateCost = origEval2
        itemConfig.GetCollectible = origGetCollectible
        Isaac.RenderText = origRender2
    end,

    ["unpaid altar survives GetData wipe (room re-entry & Save and Continue), enforces payment, renders price, and rejects P2"] = function()
        local AltarManager, PoolManager, SaveManager, Registry, mod = setupEnv()
        registerVanillaTestItems()
        setMomRoom()

        -- Two Local Co-op Isaacs (same character!) to verify owner slot persistence across wipes
        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1, hearts = 6, maxHearts = 6 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local genesisId = Registry.GetByKey("isaac").itemId

        assert(AltarManager.TrySpawnMomAltars() == 2)
        local altar1 = findAltarForSlot(slot1)
        assert(altar1 ~= nil)
        local seedKey1 = tostring(altar1.InitSeed)
        assert(SaveManager.GetRunState().unpaidAltars[seedKey1] ~= nil, "Expected unpaid altar persisted in SaveManager.unpaidAltars")

        -- 1) Simulate room exit/re-entry: wipe pickup:GetData() completely and fire MC_POST_PICKUP_INIT
        altar1._data = {}
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, altar1.Variant, altar1)
        assert(altar1:GetData().ApexIsAltar == true, "Expected MC_POST_PICKUP_INIT to rehydrate ApexIsAltar")
        assert(altar1:GetData().ApexIsQ5 == true, "Expected MC_POST_PICKUP_INIT to rehydrate ApexIsQ5")
        assert(altar1:GetData().ApexOwnerSlotKey == slot1, "Expected MC_POST_PICKUP_INIT to rehydrate ApexOwnerSlotKey")

        -- 2) Simulate full Save & Continue across a fresh Lua VM (fresh entity with same InitSeed & empty GetData)
        local savedSeed1 = altar1.InitSeed
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = mod:LoadData()
        assert(type(savedJson) == "string" and #savedJson > 0, "Expected serialized save envelope")

        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local reloadedMod = RegisterMod("ApexRelicsAltarTest", 1)
        reloadedMod:SaveData(savedJson)
        loadFresh("scripts.core.compat")
        Registry = loadFresh("scripts.core.registry")
        Registry.ResolveItemIds()
        SaveManager = loadFresh("scripts.core.save_manager")
        SaveManager.Init(reloadedMod)
        PoolManager = loadFresh("scripts.core.pool_manager")
        PoolManager.Init(reloadedMod)
        AltarManager = loadFresh("scripts.core.altar_manager")
        AltarManager.Init(reloadedMod)
        registerVanillaTestItems()
        setMomRoom()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(SaveManager.GetRunState().unpaidAltars[seedKey1] ~= nil, "Expected unpaidAltars restored after Save & Continue")

        local p1Reload = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        local p2Reload = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1, hearts = 6, maxHearts = 6 })
        local reloadedAltar = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesisId, Vector(200, 200), { seed = savedSeed1 })

        -- Fresh pickup has empty GetData WITHOUT firing MC_POST_PICKUP_INIT: direct lookup/render/collision must rehydrate
        assert(AltarManager.IsUnpaidAltarPickup(reloadedAltar) == true, "Expected IsUnpaidAltarPickup to rehydrate and return true")

        reloadedAltar._data = {}
        local rendered = {}
        local origRender = Isaac.RenderText
        Isaac.RenderText = function(str)
            rendered[#rendered + 1] = str
        end
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, reloadedAltar.Variant, reloadedAltar, Vector(0, 0))
        Isaac.RenderText = origRender
        assert(#rendered == 1 and rendered[1] == "1 Heart",
            "Expected 1 price label '1 Heart' rendered after GetData wipe, got count=" .. tostring(#rendered) .. " val=" .. tostring(rendered[1]))

        -- P2 Isaac (same character!) must still be rejected after Save & Continue + GetData wipe
        reloadedAltar._data = {}
        assert(PoolManager.IsAllowedOwner(reloadedAltar, p2Reload) == false, "Unauthorized P2 Isaac must be rejected after GetData wipe")
        local colP2 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, reloadedAltar.Variant, reloadedAltar, p2Reload, false)
        assert(colP2 == false, "Unauthorized P2 collision must be blocked after GetData wipe")
        assert(p2Reload:GetHearts() == 6 and not p2Reload:HasCollectible(genesisId), "P2 must neither pay nor steal altar")
        assert(reloadedAltar:Exists() == true, "Altar must remain intact after P2 rejection")

        -- P1 Isaac touching altar after GetData wipe must STILL enforce payment (no free-altar exploit!)
        reloadedAltar._data = {}
        local colP1 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, reloadedAltar.Variant, reloadedAltar, p1Reload, false)
        assert(colP1 == false, "Authorized P1 altar purchase must cancel vanilla pickup")
        assert(p1Reload:GetHearts() == 4, "Expected P1 to pay 1 full heart (6 -> 4) after GetData wipe, got " .. tostring(p1Reload:GetHearts()))
        assert(p1Reload:HasCollectible(genesisId) == true, "Expected P1 to receive Genesis Die")
        assert(reloadedAltar:Exists() == false, "Expected altar removed after purchase")
        assert(SaveManager.GetRunState().unpaidAltars[seedKey1] == nil, "Expected unpaidAltars entry deleted once paid")
    end,

    ["Lilith Incubus and The Lost Holy Mantle are never sacrificed or miscounted"] = function()
        local AltarManager, _, SaveManager, Registry = setupEnv()
        registerVanillaTestItems()
        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_INCUBUS, { Name = "Incubus", Type = ItemType.ITEM_FAMILIAR, Quality = 4 })
        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_HOLY_MANTLE, { Name = "Holy Mantle", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
        setMomRoom()

        -- 1) Lilith with Incubus (360) + 1 passive -> evaluates as non-passive (heart fallback), NEVER removes Incubus
        local lilithDef = Registry.GetByKey("lilith")
        local lilith = T.CreatePlayer(PlayerType.PLAYER_LILITH, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        lilith:AddCollectible(CollectibleType.COLLECTIBLE_INCUBUS, 0, true)
        lilith:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)

        local planLilith = AltarManager.EvaluateCost(lilith, lilithDef)
        assert(planLilith.kind == "heart", "Lilith with only Incubus + 1 passive must fall back to heart cost, got " .. tostring(planLilith.kind))
        local altarLilith = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, lilithDef.itemId, Vector(200, 200), { seed = 4901 })
        altarLilith:GetData().ApexIsAltar = true
        altarLilith:GetData().ApexIsQ5 = true
        altarLilith:GetData().ApexOwnerSlotKey = SaveManager.GetPlayerSlotKey(lilith)
        altarLilith:GetData().ApexOwnerRelicKey = lilithDef.key
        altarLilith:GetData().ApexRelicId = lilithDef.itemId
        assert(AltarManager.TryPurchaseAltar(altarLilith, lilith) == true)
        assert(lilith:HasCollectible(CollectibleType.COLLECTIBLE_INCUBUS) == true, "Lilith's last Incubus must NEVER be removed")
        assert(lilith:HasCollectible(CollectibleType.COLLECTIBLE_SAD_ONION) == true, "Sad Onion must not be removed on heart fallback")
        assert(lilith:GetHearts() == 4, "Expected heart fallback to deduct 1 full heart")

        -- 2) The Lost with Holy Mantle (313) (both owned AND innate) + 1 passive -> evaluates as free, NEVER removes/counts Mantle
        local AltarManager2, _, SaveManager2, Registry2 = setupEnv()
        registerVanillaTestItems()
        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_HOLY_MANTLE, { Name = "Holy Mantle", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
        setMomRoom()
        local lostDef = Registry2.GetByKey("lost")
        local lost = T.CreatePlayer(PlayerType.PLAYER_THELOST, {
            controllerIndex = 0,
            hearts = 0,
            maxHearts = 0,
            soulHearts = 1,
            innateCollectibles = { [CollectibleType.COLLECTIBLE_HOLY_MANTLE] = 1 },
        })
        lost:AddCollectible(CollectibleType.COLLECTIBLE_HOLY_MANTLE, 0, true)
        lost:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)

        local planLost = AltarManager2.EvaluateCost(lost, lostDef)
        assert(planLost.kind == "free", "The Lost with Holy Mantle + 1 passive must evaluate as 'free', got " .. tostring(planLost.kind))

        -- Also verify fallback path (without GetCollectiblesList) ignores innate Mantle via IgnoreSpoof=true and excludes owned Mantle
        local savedGetList = EntityPlayer.GetCollectiblesList
        EntityPlayer.GetCollectiblesList = nil
        local planLostFallback = AltarManager2.EvaluateCost(lost, lostDef)
        EntityPlayer.GetCollectiblesList = savedGetList
        assert(planLostFallback.kind == "free", "Fallback loop must also ignore/exclude Holy Mantle for The Lost")

        local altarLost = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, lostDef.itemId, Vector(200, 200), { seed = 4902 })
        altarLost:GetData().ApexIsAltar = true
        altarLost:GetData().ApexIsQ5 = true
        altarLost:GetData().ApexOwnerSlotKey = SaveManager2.GetPlayerSlotKey(lost)
        altarLost:GetData().ApexOwnerRelicKey = lostDef.key
        altarLost:GetData().ApexRelicId = lostDef.itemId
        assert(AltarManager2.TryPurchaseAltar(altarLost, lost) == true)
        assert(lost:HasCollectible(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == true, "The Lost's Holy Mantle must NEVER be removed")
        assert(lost:HasCollectible(CollectibleType.COLLECTIBLE_SAD_ONION) == true, "The Lost's single passive must remain on free trial")
        assert(lost:HasCollectible(lostDef.itemId) == true)
    end,

    ["Tainted Soul buying Mom's Altar reads passives from and grants relic to Tainted Forgotten main twin"] = function()
        local AltarManager, _, SaveManager, Registry = setupEnv()
        registerVanillaTestItems()
        setMomRoom()

        local body = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN_B, { controllerIndex = 0, hearts = 0, maxHearts = 0, boneHearts = 3 })
        local soul = T.CreatePlayer(PlayerType.PLAYER_THESOUL_B, { controllerIndex = 0, hearts = 0, maxHearts = 0, soulHearts = 6 })
        body:SetOtherTwin(soul)
        soul:SetOtherTwin(body)
        soul:SetMainTwin(body)
        body:SetMainTwin(body)

        -- In real Repentance, all passives live on T. Forgotten body, not T. Soul
        body:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        body:AddCollectible(CollectibleType.COLLECTIBLE_SPOON_BENDER, 0, true)

        local def = Registry.GetByKey("t_forgotten")
        local plan = AltarManager.EvaluateCost(soul, def)
        assert(plan.kind == "passive", "T. Soul altar cost must read passives from T. Forgotten main twin, got " .. tostring(plan.kind))

        assert(AltarManager.TrySpawnMomAltars() == 1)
        local slot = SaveManager.GetPlayerSlotKey(soul)
        local altar = findAltarForSlot(slot)
        assert(altar ~= nil and altar.SubType == def.itemId)

        assert(AltarManager.TryPurchaseAltar(altar, soul) == true)
        assert(body:HasCollectible(def.itemId) == true, "Meteoric Ossuary must be granted to T. Forgotten main twin")
        assert(soul:GetSoulHearts() == 6, "T. Soul hearts must not be deducted when body paid with 1 passive")
        assert(body:GetCollectibleCount() == 2, "Body should have 1 sacrificed passive + 1 granted Meteoric Ossuary = 2, got " .. tostring(body:GetCollectibleCount()))
    end,
}
