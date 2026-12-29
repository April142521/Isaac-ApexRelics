-- #10 Eden Q5 Relic: Prime Seed (原初代码)
-- Compiles 2 distinct temporary non-quest passive collectibles per floor (slot A
-- strictly Quality >= 3) via REPENTOGON AddInnateCollectible with declarative
-- Save & Continue / floor-transition / Glowing Hourglass reconciliation.
-- Defeating the floor Boss (non-Greed) spawns 3 mutually exclusive choice
-- pedestals (Keep A / Keep B / Reforge+ non-decreasing stat upgrade) persisted
-- by tostring(InitSeed), locked to the owning player slot, and resolved atomically.

local defaultCompat = require("scripts.core.compat")
local defaultUtils = require("scripts.core.utils")

local PrimeSeed = {
    Key = "eden",
}

local INNATE_GROUP_KEY = "apex_eden"

local MAX_MOVE_SPEED = 2.0
local RANGE_UNITS_PER_TILE = 40.0
local PEDESTAL_SPACING = 56.0

local REFORGE_MINS = {
    damage = 0.5,
    tps = 0.35,
    speed = 0.08,
    range = 0.8,
    luck = 1.0,
}

local REFORGE_SURGES = {
    damage = 0.75,
    tps = 0.45,
    speed = 0.12,
    range = 1.2,
    luck = 1.5,
}

local STAT_KEYS = { "damage", "tps", "speed", "range", "luck" }

local modRef = nil
local CompatRef = defaultCompat
local RegistryRef = nil
local SaveManagerRef = nil
local PoolManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local sessionReconciled = {}
local appliedInnateIds = {}
local lastSyncedReforgeSig = {}
local fallbackRelicData = {}
local fallbackEdenChoices = {}

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function getUtils()
    return UtilsRef or defaultUtils
end

local function getCompat()
    return CompatRef or defaultCompat
end

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
end

local function getFrameCount()
    local game = getGame()
    if game and type(game.GetFrameCount) == "function" then
        return game:GetFrameCount()
    end
    if Isaac ~= nil and type(Isaac.GetFrameCount) == "function" then
        return Isaac.GetFrameCount()
    end
    return 0
end

local function isGreedMode()
    local game = getGame()
    return game ~= nil and type(game.IsGreedMode) == "function" and game:IsGreedMode() == true
end

local function isPuppetPlayer(player)
    if player == nil then
        return true
    end
    local ok, parent = pcall(function()
        return player.Parent
    end)
    return ok and parent ~= nil
end

local function isCoopGhost(player)
    if player ~= nil and type(player.IsCoopGhost) == "function" then
        local ok, ghost = pcall(player.IsCoopGhost, player)
        if ok and ghost == true then
            return true
        end
    end
    return false
end

local function hasPrimeSeed(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, PrimeSeed.Key, RegistryRef)
end

local function getSlotKey(player)
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetPlayerSlotKey) == "function" then
        local k = SaveManagerRef.GetPlayerSlotKey(player)
        if type(k) == "string" and k ~= "" then
            return k
        end
    end
    return "h:" .. tostring(getUtils().GetPtrHash(player))
end

local function getCurrentFloorKey(floorGen)
    local game = getGame()
    local level = (game and type(game.GetLevel) == "function") and game:GetLevel() or nil
    local stage = (level and type(level.GetStage) == "function") and level:GetStage() or 1
    local stageType = (level and type(level.GetStageType) == "function") and level:GetStageType() or 0
    return tostring(stage) .. ":" .. tostring(stageType) .. ":" .. tostring(floorGen or 0)
end

local function getStageNumber()
    local game = getGame()
    local level = (game and type(game.GetLevel) == "function") and game:GetLevel() or nil
    return (level and type(level.GetStage) == "function") and level:GetStage() or 1
end

local function getEdenChoicesMap()
    if SaveManagerRef ~= nil and type(SaveManagerRef.GetRunState) == "function" then
        local rs = SaveManagerRef.GetRunState()
        if type(rs) == "table" then
            if type(rs.edenChoices) ~= "table" then
                rs.edenChoices = {}
            end
            return rs.edenChoices
        end
    end
    return fallbackEdenChoices
end

local function getOrInitRelicData(player)
    local data = nil
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local loaded = SaveManagerRef.GetRelicData(player, PrimeSeed.Key)
        if type(loaded) == "table" then
            data = loaded
        end
    end
    if data == nil then
        local sk = getSlotKey(player)
        if type(fallbackRelicData[sk]) ~= "table" then
            fallbackRelicData[sk] = {}
        end
        data = fallbackRelicData[sk]
    end

    if type(data.activeInnateIds) ~= "table" then
        data.activeInnateIds = {}
    end
    if type(data.reforgeBonuses) ~= "table" then
        data.reforgeBonuses = {
            damage = 0,
            tps = 0,
            speed = 0,
            range = 0,
            luck = 0,
        }
    else
        for i = 1, #STAT_KEYS do
            local k = STAT_KEYS[i]
            if not isFinite(data.reforgeBonuses[k]) or data.reforgeBonuses[k] < 0 then
                data.reforgeBonuses[k] = 0
            end
        end
    end
    if type(data.bossChoiceResolved) ~= "boolean" then
        data.bossChoiceResolved = false
    end
    if type(data.bossPedestalsSpawned) ~= "boolean" then
        data.bossPedestalsSpawned = false
    end
    if not isFinite(data.floorGen) or data.floorGen < 0 then
        data.floorGen = 0
    else
        data.floorGen = math.floor(data.floorGen)
    end
    return data
end

local function getReforgeSig(bonuses)
    if type(bonuses) ~= "table" then
        return "0,0,0,0,0"
    end
    return string.format(
        "%.3f,%.3f,%.3f,%.3f,%.3f",
        bonuses.damage or 0,
        bonuses.tps or 0,
        bonuses.speed or 0,
        bonuses.range or 0,
        bonuses.luck or 0
    )
end

local function getInnateNum(player, itemId)
    return getCompat().GetInnateCollectibleCount(player, itemId, INNATE_GROUP_KEY)
end

local function grantInnate(player, itemId)
    getCompat().AddInnateCollectible(player, itemId, 1, INNATE_GROUP_KEY)
end

local function revokeInnate(player, itemId)
    getCompat().RemoveInnateCollectible(player, itemId, 1, INNATE_GROUP_KEY)
end

local function revokeTrackedInnates(player, entKey)
    local currentApplied = appliedInnateIds[entKey]
    if type(currentApplied) ~= "table" then
        return
    end
    for id in pairs(currentApplied) do
        revokeInnate(player, id)
        currentApplied[id] = nil
    end
end

local function reconcileInnateItems(player)
    if not hasPrimeSeed(player) then
        return
    end
    local entKey = getUtils().GetEntityKey(player)
    local rData = getOrInitRelicData(player)

    local desiredSet = {}
    for _, id in ipairs(rData.activeInnateIds) do
        if type(id) == "number" and id > 0 then
            desiredSet[id] = true
        end
    end

    if sessionReconciled[entKey] ~= true then
        appliedInnateIds[entKey] = {}
        sessionReconciled[entKey] = true
    end
    local currentApplied = appliedInnateIds[entKey] or {}

    -- Revoke any innate items no longer desired (floor change, keep choice, or Hourglass rollback)
    for id in pairs(currentApplied) do
        if not desiredSet[id] then
            if getInnateNum(player, id) > 0 then
                revokeInnate(player, id)
            end
            currentApplied[id] = nil
        end
    end

    -- Grant any desired innate items not yet applied this session (never double-stacking)
    for id in pairs(desiredSet) do
        if not currentApplied[id] then
            if getInnateNum(player, id) < 1 then
                grantInnate(player, id)
            end
            currentApplied[id] = true
        end
    end

    appliedInnateIds[entKey] = currentApplied
end

local function hasConfigTag(cfg, mask)
    if not cfg or type(mask) ~= "number" or mask == 0 then
        return false
    end
    if type(cfg.HasTags) == "function" then
        local ok, res = pcall(cfg.HasTags, cfg, mask)
        if ok then
            return res == true
        end
    end
    if type(cfg.Tags) == "number" then
        return (cfg.Tags & mask) == mask
    end
    return false
end

local function isQuestConfig(cfg)
    local questMask = (ItemConfig ~= nil and type(ItemConfig.TAG_QUEST) == "number")
        and ItemConfig.TAG_QUEST
        or (1 << 15)
    return hasConfigTag(cfg, questMask)
end

local function isCompilableConfig(cfg)
    if not cfg then
        return false
    end
    local okHidden, hidden = pcall(function()
        return cfg.Hidden
    end)
    if okHidden and hidden == true then
        return false
    end
    if type(cfg.IsAvailable) == "function" then
        local okAvail, avail = pcall(cfg.IsAvailable, cfg)
        if okAvail and avail ~= true then
            return false
        end
    end
    if ItemConfig ~= nil and type(ItemConfig.TAG_NO_EDEN) == "number" and ItemConfig.TAG_NO_EDEN ~= 0 then
        if hasConfigTag(cfg, ItemConfig.TAG_NO_EDEN) then
            return false
        end
    end
    return not isQuestConfig(cfg)
end

local function isPassiveItemType(cfg)
    if not cfg or type(cfg.Type) ~= "number" then
        return false
    end
    local passiveType = (ItemType ~= nil and type(ItemType.ITEM_PASSIVE) == "number") and ItemType.ITEM_PASSIVE or 1
    local familiarType = (ItemType ~= nil and type(ItemType.ITEM_FAMILIAR) == "number") and ItemType.ITEM_FAMILIAR or 4
    return cfg.Type == passiveType or cfg.Type == familiarType
end

local function makeRng(seed)
    local rng = RNG()
    local safeSeed = (isFinite(seed) and seed > 0) and math.floor(seed) or 1
    rng:SetSeed(safeSeed, 35)
    return rng
end

-- Pure testable helpers

function PrimeSeed.RollFloorCompiledPair(player, seed)
    local breakfastId = (CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_BREAKFAST) == "number")
        and CollectibleType.COLLECTIBLE_BREAKFAST
        or 25
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return breakfastId, breakfastId
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return breakfastId, breakfastId
    end

    local maxId = (CollectibleType ~= nil and type(CollectibleType.NUM_COLLECTIBLES) == "number")
        and (CollectibleType.NUM_COLLECTIBLES - 1)
        or 732
    if type(itemConfig.GetCollectibles) == "function" then
        local okList, list = pcall(itemConfig.GetCollectibles, itemConfig)
        if okList and list ~= nil and type(list.Size) == "number" and list.Size > 0 then
            maxId = math.max(maxId, list.Size - 1)
        end
    end

    local highPool = {}
    local allPool = {}
    for id = 1, maxId do
        if id ~= breakfastId and (RegistryRef == nil or not RegistryRef.IsApexRelic(id)) then
            local alreadyOwned = false
            if player ~= nil and type(player.GetCollectibleNum) == "function" then
                local okNum, num = pcall(player.GetCollectibleNum, player, id, true, false)
                if okNum and isFinite(num) and num > 0 then
                    alreadyOwned = true
                end
            end
            if not alreadyOwned then
                local cfg = itemConfig:GetCollectible(id)
                if cfg and isPassiveItemType(cfg) and isCompilableConfig(cfg) then
                    local quality = tonumber(cfg.Quality) or 0
                    allPool[#allPool + 1] = id
                    if quality >= 3 then
                        highPool[#highPool + 1] = id
                    end
                end
            end
        end
    end

    local rng = makeRng(seed)
    local itemA = breakfastId
    if #highPool > 0 then
        itemA = highPool[rng:RandomInt(#highPool) + 1]
    elseif #allPool > 0 then
        itemA = allPool[rng:RandomInt(#allPool) + 1]
    end

    local secondPool = {}
    for i = 1, #allPool do
        if allPool[i] ~= itemA then
            secondPool[#secondPool + 1] = allPool[i]
        end
    end

    local itemB = breakfastId
    if #secondPool > 0 then
        itemB = secondPool[rng:RandomInt(#secondPool) + 1]
    end

    return itemA, itemB
end

function PrimeSeed.ComputeNonDecreasingReforge(_currentStats, seed)
    local rng = makeRng(seed)
    local delta = {
        damage = REFORGE_MINS.damage,
        tps = REFORGE_MINS.tps,
        speed = REFORGE_MINS.speed,
        range = REFORGE_MINS.range,
        luck = REFORGE_MINS.luck,
    }

    -- Apply weighted surge to 2 distinct stats so Reforge+ always feels impactful and never lowers any stat.
    local idx1 = rng:RandomInt(#STAT_KEYS) + 1
    local idx2 = ((idx1 - 1 + rng:RandomInt(#STAT_KEYS - 1) + 1) % #STAT_KEYS) + 1
    local key1 = STAT_KEYS[idx1]
    local key2 = STAT_KEYS[idx2]
    delta[key1] = delta[key1] + REFORGE_SURGES[key1]
    delta[key2] = delta[key2] + REFORGE_SURGES[key2]
    return delta
end

local function computeFloorSeed(player, floorKey)
    local game = getGame()
    local startSeed = 1337
    if game and type(game.GetSeeds) == "function" then
        local okSeeds, seeds = pcall(game.GetSeeds, game)
        if okSeeds and seeds and type(seeds.GetStartSeed) == "function" then
            local okStart, s = pcall(seeds.GetStartSeed, seeds)
            if okStart and isFinite(s) and s > 0 then
                startSeed = s
            end
        end
    end
    local hash = 0
    for i = 1, #floorKey do
        hash = (hash * 31 + string.byte(floorKey, i)) & 0x7FFFFFFF
    end
    local pSeed = (player ~= nil and isFinite(player.InitSeed)) and player.InitSeed or 17
    local combined = (startSeed + hash * 131 + pSeed * 17) & 0x7FFFFFFF
    if combined <= 0 then
        combined = 1
    end
    return combined
end

local function ensureFloorCompiled(player)
    if not hasPrimeSeed(player) then
        return
    end
    local rData = getOrInitRelicData(player)
    local floorKey = getCurrentFloorKey(rData.floorGen)
    if rData.compiledFloorKey ~= floorKey then
        -- First revoke any active temporary innate items from the previous floor.
        rData.activeInnateIds = {}
        reconcileInnateItems(player)

        local seed = computeFloorSeed(player, floorKey)
        local itemA, itemB = PrimeSeed.RollFloorCompiledPair(player, seed)
        rData.compiledA = itemA
        rData.compiledB = itemB
        rData.compiledFloorKey = floorKey
        rData.bossChoiceResolved = false
        rData.bossPedestalsSpawned = false
        rData.activeInnateIds = {}
        if type(itemA) == "number" and itemA > 0 then
            rData.activeInnateIds[#rData.activeInnateIds + 1] = itemA
        end
        if type(itemB) == "number" and itemB > 0 and itemB ~= itemA then
            rData.activeInnateIds[#rData.activeInnateIds + 1] = itemB
        end
    end
    reconcileInnateItems(player)
end

local function getPickupData(pickup)
    if not pickup or type(pickup.GetData) ~= "function" then
        return nil
    end
    local ok, data = pcall(pickup.GetData, pickup)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function rehydrateChoiceEntry(pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    local data = getPickupData(pickup)
    if data and type(data.ApexEdenChoice) == "table" then
        return data.ApexEdenChoice
    end
    if pickup.InitSeed == nil then
        return nil
    end
    local choices = getEdenChoicesMap()
    local entry = choices[tostring(pickup.InitSeed)]
    if type(entry) == "table" then
        if data then
            data.ApexEdenChoice = entry
        end
        return entry
    end
    return nil
end

local function removeChoiceGroup(groupId, triggerPickup)
    if type(groupId) ~= "string" or groupId == "" then
        return
    end
    if triggerPickup ~= nil and type(triggerPickup.TriggerTheresOptionsPickup) == "function" then
        pcall(triggerPickup.TriggerTheresOptionsPickup, triggerPickup)
    end
    local choices = getEdenChoicesMap()
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        local pedestals = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) or {}
        local snapshot = {}
        for i = 1, #pedestals do
            snapshot[i] = pedestals[i]
        end
        for i = 1, #snapshot do
            local p = snapshot[i]
            if p ~= nil and (type(p.Exists) ~= "function" or p:Exists()) then
                local entry = rehydrateChoiceEntry(p)
                if entry ~= nil and entry.groupId == groupId then
                    if type(p.Remove) == "function" then
                        pcall(p.Remove, p)
                    end
                end
            end
        end
    end
    for seedKey, entry in pairs(choices) do
        if type(entry) == "table" and entry.groupId == groupId then
            choices[seedKey] = nil
        end
    end
end

local function removeFromArray(arr, targetId)
    if type(arr) ~= "table" then
        return
    end
    for i = #arr, 1, -1 do
        if arr[i] == targetId then
            table.remove(arr, i)
        end
    end
end

local function refreshAllCaches(player)
    if player == nil or CacheFlag == nil or CacheFlag.CACHE_ALL == nil then
        return
    end
    if type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
        player:AddCacheFlags(CacheFlag.CACHE_ALL)
        player:EvaluateItems()
    end
end

local function findSafeRowPositions(room, slotOffsetIndex)
    local center = (room and type(room.GetCenterPos) == "function") and room:GetCenterPos() or Vector(320, 280)
    -- Shift off room center Y to stay clear of trapdoors, Polaroid/Negative, and doors.
    local rowY = center.Y + 68 + (slotOffsetIndex or 0) * 44
    local rawPositions = {
        Vector(center.X - PEDESTAL_SPACING, rowY),
        Vector(center.X, rowY),
        Vector(center.X + PEDESTAL_SPACING, rowY),
    }
    local safe = {}
    for i = 1, 3 do
        local pos = rawPositions[i]
        if room and type(room.FindFreePickupSpawnPosition) == "function" then
            local ok, freePos = pcall(room.FindFreePickupSpawnPosition, room, pos, 0, true)
            if ok and freePos ~= nil then
                pos = freePos
            end
        end
        safe[i] = pos
    end
    return safe
end

local function trySpawnBossChoicePedestals()
    if isGreedMode() then
        return
    end
    local game = getGame()
    if not game or type(game.GetRoom) ~= "function" then
        return
    end
    local room = game:GetRoom()
    if not room or type(room.GetType) ~= "function" or room:GetType() ~= RoomType.ROOM_BOSS then
        return
    end
    if type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end

    local choicesMap = getEdenChoicesMap()
    local stage = getStageNumber()
    local seenSlots = {}
    local rowOffset = 0

    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local player = game:GetPlayer(i)
        local hasRelic, relicDef = hasPrimeSeed(player)
        if hasRelic and relicDef ~= nil then
            local slotKey = getSlotKey(player)
            if not seenSlots[slotKey] then
                seenSlots[slotKey] = true
                ensureFloorCompiled(player)
                local rData = getOrInitRelicData(player)
                local floorKey = rData.compiledFloorKey or getCurrentFloorKey(rData.floorGen)
                if rData.bossChoiceResolved ~= true
                    and rData.bossPedestalsSpawned ~= true
                    and type(rData.compiledA) == "number" and rData.compiledA > 0
                    and type(rData.compiledB) == "number" and rData.compiledB > 0 then
                    rData.bossPedestalsSpawned = true
                    local positions = findSafeRowPositions(room, rowOffset)
                    rowOffset = rowOffset + 1
                    local optionsIdx = 510 + stage * 10 + i
                    local groupId = slotKey .. ":" .. floorKey .. ":" .. tostring(getFrameCount())
                    local specs = {
                        { choice = "keep_a", itemId = rData.compiledA, label = "Keep A" },
                        { choice = "keep_b", itemId = rData.compiledB, label = "Keep B" },
                        { choice = "reforge", itemId = relicDef.itemId, label = "Reforge+" },
                    }
                    local function spawnChoiceRow()
                        for idx = 1, 3 do
                            local spec = specs[idx]
                            local ent = Isaac.Spawn(
                                EntityType.ENTITY_PICKUP,
                                PickupVariant.PICKUP_COLLECTIBLE,
                                spec.itemId,
                                positions[idx],
                                Vector(0, 0),
                                nil
                            )
                            local pickup = (ent and type(ent.ToPickup) == "function") and ent:ToPickup() or ent
                            if pickup ~= nil then
                                pickup.OptionsPickupIndex = optionsIdx
                                local entry = {
                                    slotKey = slotKey,
                                    choice = spec.choice,
                                    itemId = spec.itemId,
                                    groupId = groupId,
                                    floorKey = floorKey,
                                    label = spec.label,
                                }
                                local pData = getPickupData(pickup)
                                if pData then
                                    pData.ApexEdenChoice = entry
                                    pData.ApexOwnerSlotKey = slotKey
                                    pData.ApexOwnerRelicKey = PrimeSeed.Key
                                end
                                if pickup.InitSeed ~= nil then
                                    choicesMap[tostring(pickup.InitSeed)] = entry
                                end
                            end
                        end
                    end
                    if PoolManagerRef ~= nil and type(PoolManagerRef.WithSuppressedAscension) == "function" then
                        PoolManagerRef.WithSuppressedAscension(spawnChoiceRow)
                    else
                        spawnChoiceRow()
                    end
                end
            end
        end
    end
end

local function isEntryStale(entry)
    if type(entry) ~= "table" then
        return false
    end
    if SaveManagerRef ~= nil and type(SaveManagerRef.GetRunState) == "function" then
        local rs = SaveManagerRef.GetRunState()
        local pState = type(rs) == "table" and type(rs.players) == "table" and rs.players[entry.slotKey] or nil
        local rData = type(pState) == "table" and type(pState.relicData) == "table" and pState.relicData[PrimeSeed.Key] or nil
        if type(rData) == "table" then
            if rData.bossChoiceResolved == true then
                return true
            end
            if type(rData.compiledFloorKey) == "string" and rData.compiledFloorKey ~= ""
                and entry.floorKey ~= nil and entry.floorKey ~= "" and entry.floorKey ~= rData.compiledFloorKey then
                return true
            end
        end
    end
    return false
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    gameStarted = true
    sessionReconciled = {}
    appliedInnateIds = {}
    lastSyncedReforgeSig = {}
    if isContinued ~= true then
        fallbackRelicData = {}
        fallbackEdenChoices = {}
    end
end

local function onPreGameExit()
    gameStarted = false
end

local function onPostNewLevel()
    if not gameStarted then
        return
    end
    -- Clear previous floor's choice entries (including Forget Me Now / 5-pip Dice same-stage replays).
    local choices = getEdenChoicesMap()
    for seedKey in pairs(choices) do
        choices[seedKey] = nil
    end

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local seenSlots = {}
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if hasPrimeSeed(p) then
            local sk = getSlotKey(p)
            if not seenSlots[sk] then
                seenSlots[sk] = true
                local rData = getOrInitRelicData(p)
                rData.floorGen = rData.floorGen + 1
            end
            ensureFloorCompiled(p)
        end
    end
end

local function onPostNewRoom()
    if not gameStarted then
        return
    end
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        local pedestals = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) or {}
        for i = 1, #pedestals do
            local p = pedestals[i]
            local entry = rehydrateChoiceEntry(p)
            if entry ~= nil and isEntryStale(entry) then
                if p.InitSeed ~= nil then
                    getEdenChoicesMap()[tostring(p.InitSeed)] = nil
                end
                if type(p.Remove) == "function" then
                    pcall(p.Remove, p)
                end
            end
        end
    end
end

local function onPostPickupInit(_, pickup)
    local entry = rehydrateChoiceEntry(pickup)
    if entry ~= nil and isEntryStale(entry) then
        if pickup.InitSeed ~= nil then
            getEdenChoicesMap()[tostring(pickup.InitSeed)] = nil
        end
        if type(pickup.Remove) == "function" then
            pcall(pickup.Remove, pickup)
        end
    end
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(PrimeSeed.Key)
    if def ~= nil and def.itemId == collectibleId then
        ensureFloorCompiled(player)
    end
end

local function onPreSpawnCleanAward()
    trySpawnBossChoicePedestals()
    return nil
end

local function onPrePickupMorph(_, pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    if rehydrateChoiceEntry(pickup) ~= nil then
        return false
    end
    return nil
end

local function onPrePickupCollision(_, pickup, collider)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    local entry = rehydrateChoiceEntry(pickup)
    if entry == nil then
        return nil
    end
    local player = (collider ~= nil and type(collider.ToPlayer) == "function") and collider:ToPlayer() or nil
    if player == nil then
        return nil
    end

    -- Block non-owner co-op players without removing any choice pedestal.
    if getSlotKey(player) ~= entry.slotKey or not hasPrimeSeed(player) then
        return false
    end

    local rData = getOrInitRelicData(player)
    if rData.bossChoiceResolved == true then
        removeChoiceGroup(entry.groupId, pickup)
        return false
    end

    -- Atomically resolve choice and remove all 3 sibling pedestals.
    rData.bossChoiceResolved = true
    rData.bossPedestalsSpawned = true
    removeChoiceGroup(entry.groupId, pickup)

    if entry.choice == "keep_a" or entry.choice == "keep_b" then
        local chosenId = entry.itemId
        removeFromArray(rData.activeInnateIds, chosenId)
        reconcileInnateItems(player)
        if type(player.AddCollectible) == "function" and type(chosenId) == "number" and chosenId > 0 then
            pcall(player.AddCollectible, player, chosenId, 0, true)
        end
    elseif entry.choice == "reforge" then
        local seed = (pickup.InitSeed or getFrameCount() + 1) + 7919
        local delta = PrimeSeed.ComputeNonDecreasingReforge(nil, seed)
        for i = 1, #STAT_KEYS do
            local k = STAT_KEYS[i]
            rData.reforgeBonuses[k] = (rData.reforgeBonuses[k] or 0) + (delta[k] or 0)
        end
        lastSyncedReforgeSig[getUtils().GetEntityKey(player)] = getReforgeSig(rData.reforgeBonuses)
        refreshAllCaches(player)
        if SoundEffect ~= nil and SoundEffect.SOUND_SUPERHOLY ~= nil then
            getUtils().PlaySound(SoundEffect.SOUND_SUPERHOLY, 0.9, 1.0)
        end
    end

    -- Always cancel vanilla pickup touch so Reforge+ never grants a duplicate Prime Seed and Keep A/B never double-collects.
    return false
end

local function onPostPickupRender(_, pickup, renderOffset)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return
    end
    if type(pickup.Exists) == "function" and not pickup:Exists() then
        return
    end
    local entry = rehydrateChoiceEntry(pickup)
    if entry == nil or type(entry.label) ~= "string" or entry.label == "" then
        return
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    local utils = getUtils()
    if utils.IsWaterReflectPass(room) then
        return
    end
    if Isaac == nil or type(Isaac.RenderText) ~= "function" then
        return
    end
    local screenPos = utils.GetScreenRenderPos(room, pickup.Position, renderOffset)
    if not screenPos then
        return
    end
    local textW = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(entry.label) or (#entry.label * 6)
    Isaac.RenderText(entry.label, screenPos.X - textW * 0.5, screenPos.Y + 12, 0.65, 0.95, 1.0, 1.0)
end

local function onPostPeffectUpdate(_, player)
    local entKey = getUtils().GetEntityKey(player)
    if not hasPrimeSeed(player) then
        -- Revoke any innate compiled items if player lost Prime Seed (e.g., Glowing Hourglass rewind).
        revokeTrackedInnates(player, entKey)
        sessionReconciled[entKey] = nil
        appliedInnateIds[entKey] = nil
        lastSyncedReforgeSig[entKey] = nil
        return
    end

    ensureFloorCompiled(player)

    local rData = getOrInitRelicData(player)
    local sig = getReforgeSig(rData.reforgeBonuses)
    if (lastSyncedReforgeSig[entKey] or "0,0,0,0,0") ~= sig then
        lastSyncedReforgeSig[entKey] = sig
        refreshAllCaches(player)
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasPrimeSeed(player) then
        return
    end
    local rData = getOrInitRelicData(player)
    local bonuses = rData.reforgeBonuses
    if type(bonuses) ~= "table" then
        return
    end
    if cacheFlag == CacheFlag.CACHE_DAMAGE and (bonuses.damage or 0) > 0 then
        player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + bonuses.damage
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY and (bonuses.tps or 0) > 0 then
        getUtils().AddFlatTears(player, bonuses.tps)
    elseif cacheFlag == CacheFlag.CACHE_SPEED and (bonuses.speed or 0) > 0 then
        local cur = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
        player.MoveSpeed = math.max(cur, math.min(MAX_MOVE_SPEED, cur + bonuses.speed))
    elseif cacheFlag == CacheFlag.CACHE_RANGE and (bonuses.range or 0) > 0 then
        local cur = isFinite(player.TearRange) and player.TearRange or 260.0
        player.TearRange = cur + bonuses.range * RANGE_UNITS_PER_TILE
    elseif cacheFlag == CacheFlag.CACHE_LUCK and (bonuses.luck or 0) > 0 then
        local cur = isFinite(player.Luck) and player.Luck or 0.0
        player.Luck = cur + bonuses.luck
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    if ModCallbacks.MC_POST_ADD_COLLECTIBLE ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
    if ModCallbacks.MC_PRE_PICKUP_MORPH ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, onPrePickupMorph)
    end
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_RENDER, onPostPickupRender)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

local function addPriorityOrNormal(mod, cbId, priority, fn, param)
    if type(mod.AddPriorityCallback) == "function" and priority ~= nil then
        mod:AddPriorityCallback(cbId, priority, fn, param)
    else
        mod:AddCallback(cbId, fn, param)
    end
end

function PrimeSeed.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = (ctx and ctx.Compat) or defaultCompat
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    PoolManagerRef = ctx and ctx.PoolManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    sessionReconciled = {}
    appliedInnateIds = {}
    lastSyncedReforgeSig = {}
    fallbackRelicData = {}
    fallbackEdenChoices = {}

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    local earlyPrio = (CallbackPriority ~= nil and CallbackPriority.EARLY) or -100
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onPostNewLevel)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit, PickupVariant.PICKUP_COLLECTIBLE)
    if ModCallbacks.MC_POST_ADD_COLLECTIBLE ~= nil then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
    if ModCallbacks.MC_PRE_PICKUP_MORPH ~= nil then
        -- Real REPENTOGON MC_PRE_PICKUP_MORPH has NO optional filter parameter; pass nil so callback runs.
        addPriorityOrNormal(modRef, ModCallbacks.MC_PRE_PICKUP_MORPH, earlyPrio, onPrePickupMorph)
    end
    addPriorityOrNormal(modRef, ModCallbacks.MC_PRE_PICKUP_COLLISION, earlyPrio, onPrePickupCollision, PickupVariant.PICKUP_COLLECTIBLE)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_RENDER, onPostPickupRender, PickupVariant.PICKUP_COLLECTIBLE)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return PrimeSeed
