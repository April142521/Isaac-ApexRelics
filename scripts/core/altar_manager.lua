-- Mom's Apex Pity Altar: boss detection, safe placement, non-lethal tiered costs,
-- price label rendering, and Local Co-op owner-locked purchase transactions.

local Registry = require("scripts.core.registry")
local SaveManager = require("scripts.core.save_manager")
local PoolManager = require("scripts.core.pool_manager")

local AltarManager = {}

local MOM_BOSS_IDS = {
    [6] = true,  -- BossType.MOM (Depths II / Necropolis II / Dank Depths II)
    [89] = true, -- BossType.MAUS_MOM / MOM_MAUSOLEUM (Mausoleum II / Gehenna II)
}
local MIN_PASSIVES_FOR_SACRIFICE = 2
local WEALTH_COIN_COST = 30
local HEART_COST_HALF_HEARTS = 2
local SAFE_FORBIDDEN_DIST = 56
local SAFE_EXISTING_DIST = 48
local WALL_MARGIN = 40
local FALLBACK_WALL_MARGIN = 20
local RENDER_WATER_REFLECT_FALLBACK = 5

local modRef = nil
local hooksRef = nil
local removedHashes = {}
local excludedItemSet = nil
local excludedItemSetSource = nil
local renderPlanCache = {}

local EXCLUDED_ITEM_KEYS = {
    { name = "COLLECTIBLE_KEY_PIECE_1", fallback = 238 },
    { name = "COLLECTIBLE_KEY_PIECE_2", fallback = 239 },
    { name = "COLLECTIBLE_POLAROID", fallback = 327 },
    { name = "COLLECTIBLE_NEGATIVE", fallback = 328 },
    { name = "COLLECTIBLE_BROKEN_SHOVEL_1", fallback = 550 },
    { name = "COLLECTIBLE_BROKEN_SHOVEL_2", fallback = 551 },
    { name = "COLLECTIBLE_KNIFE_PIECE_1", fallback = 626 },
    { name = "COLLECTIBLE_KNIFE_PIECE_2", fallback = 627 },
    { name = "COLLECTIBLE_DOGMA", fallback = 633 },
    { name = "COLLECTIBLE_DADS_NOTE", fallback = 668 },
}

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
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

local function getEntityKey(entity)
    if entity == nil then
        return nil
    end
    if type(GetPtrHash) == "function" then
        local ok, hash = pcall(GetPtrHash, entity)
        if ok and hash ~= nil then
            return "h:" .. tostring(hash)
        end
    end
    local okIdx, idx = pcall(function()
        return entity.Index
    end)
    if okIdx and type(idx) == "number" then
        return "i:" .. tostring(idx)
    end
    return tostring(entity)
end

local function isSameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    local ka = getEntityKey(a)
    local kb = getEntityKey(b)
    if ka ~= nil and kb ~= nil then
        return ka == kb
    end
    return a == b
end

local function isEntityAlive(entity)
    if entity == nil then
        return false
    end
    local key = getEntityKey(entity)
    if key ~= nil and removedHashes[key] then
        return false
    end
    if type(entity.Exists) == "function" then
        local ok, exists = pcall(entity.Exists, entity)
        if ok then
            return exists == true
        end
    end
    return true
end

local function resetCaches()
    removedHashes = {}
    renderPlanCache = {}
    excludedItemSet = nil
    excludedItemSetSource = nil
end

local function safeRemoveEntity(entity)
    if not entity then
        return
    end
    local key = getEntityKey(entity)
    if key ~= nil then
        removedHashes[key] = true
        renderPlanCache[key] = nil
    end
    if type(entity.Remove) == "function" then
        entity:Remove()
    end
end

local function getPickupData(pickup)
    if not pickup or type(pickup.GetData) ~= "function" then
        return nil
    end
    local ok, data = pcall(function()
        return pickup:GetData()
    end)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function rehydrateAltarData(pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    local data = getPickupData(pickup)
    if not data then
        return nil
    end
    if data.ApexAltarPaid == true or data.ApexIsAltar == true then
        return data
    end
    if pickup.InitSeed == nil then
        return data
    end
    local runState = SaveManager.GetRunState()
    local unpaidMap = type(runState) == "table" and runState.unpaidAltars or nil
    if type(unpaidMap) ~= "table" then
        return data
    end
    local entry = unpaidMap[tostring(pickup.InitSeed)]
    if type(entry) == "table" and pickup.SubType == entry.itemId then
        data.ApexIsAltar = true
        data.ApexIsQ5 = true
        data.ApexOwnerSlotKey = entry.slotKey
        data.ApexOwnerRelicKey = entry.relicKey
        data.ApexRelicId = entry.itemId
        data.ApexAltarPaid = false
    end
    return data
end

local function isWaterReflectPass(room)
    if not room or type(room.GetRenderMode) ~= "function" then
        return false
    end
    local ok, mode = pcall(room.GetRenderMode, room)
    if not ok or type(mode) ~= "number" then
        return false
    end
    local reflectMode = (RenderMode ~= nil and type(RenderMode.RENDER_WATER_REFLECT) == "number")
        and RenderMode.RENDER_WATER_REFLECT
        or RENDER_WATER_REFLECT_FALLBACK
    return mode == reflectMode
end

local function computeScreenPos(worldPos, renderOffset, room)
    if Isaac == nil or type(Isaac.WorldToScreen) ~= "function" or not worldPos then
        return nil
    end
    local screenPos = Isaac.WorldToScreen(worldPos)
    if not screenPos then
        return nil
    end
    local x = screenPos.X
    local y = screenPos.Y
    if renderOffset ~= nil and (type(renderOffset) == "table" or type(renderOffset) == "userdata") then
        local okOff, ox, oy = pcall(function()
            return renderOffset.X, renderOffset.Y
        end)
        if okOff and type(ox) == "number" and type(oy) == "number" then
            x = x + ox
            y = y + oy
        end
    end
    if room and type(room.GetRenderScrollOffset) == "function" then
        local okScroll, scroll = pcall(room.GetRenderScrollOffset, room)
        if okScroll and scroll ~= nil then
            local okXY, sx, sy = pcall(function()
                return scroll.X, scroll.Y
            end)
            if okXY and type(sx) == "number" and type(sy) == "number" then
                x = x - sx
                y = y - sy
            end
        end
    end
    return Vector(x, y)
end

local function getNum(obj, methodName)
    if not obj or type(obj[methodName]) ~= "function" then
        return 0
    end
    local ok, val = pcall(obj[methodName], obj)
    if ok and type(val) == "number" then
        return val
    end
    return 0
end

local function getExcludedItemSet()
    if excludedItemSet ~= nil and excludedItemSetSource == CollectibleType then
        return excludedItemSet
    end
    local set = {}
    for _, entry in ipairs(EXCLUDED_ITEM_KEYS) do
        local id = (CollectibleType ~= nil and type(CollectibleType[entry.name]) == "number")
            and CollectibleType[entry.name]
            or entry.fallback
        if type(id) == "number" and id > 0 then
            set[id] = true
        end
    end
    excludedItemSet = set
    excludedItemSetSource = CollectibleType
    return set
end

local function isQuestConfig(cfg)
    if not cfg then
        return false
    end
    local questMask = (ItemConfig ~= nil and type(ItemConfig.TAG_QUEST) == "number")
        and ItemConfig.TAG_QUEST
        or (1 << 15)
    if type(cfg.HasTags) == "function" then
        local ok, res = pcall(cfg.HasTags, cfg, questMask)
        if ok then
            return res == true
        end
    end
    if type(cfg.Tags) == "number" then
        return (cfg.Tags & questMask) == questMask
    end
    return false
end

local function isPassiveItemType(cfg)
    if not cfg or type(cfg.Type) ~= "number" then
        return false
    end
    local passiveType = (ItemType ~= nil and type(ItemType.ITEM_PASSIVE) == "number") and ItemType.ITEM_PASSIVE or 1
    local familiarType = (ItemType ~= nil and type(ItemType.ITEM_FAMILIAR) == "number") and ItemType.ITEM_FAMILIAR or 4
    return cfg.Type == passiveType or cfg.Type == familiarType
end

local function collectEligiblePassives(player)
    local candidates = {}
    if not player then
        return candidates
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return candidates
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return candidates
    end

    local pType = nil
    if type(player.GetPlayerType) == "function" then
        local okType, val = pcall(player.GetPlayerType, player)
        if okType and type(val) == "number" then
            pType = val
        end
    end
    local lostType = (PlayerType ~= nil and type(PlayerType.PLAYER_THELOST) == "number") and PlayerType.PLAYER_THELOST or 10
    local lilithType = (PlayerType ~= nil and type(PlayerType.PLAYER_LILITH) == "number") and PlayerType.PLAYER_LILITH or 13
    local holyMantleId = (CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_HOLY_MANTLE) == "number")
        and CollectibleType.COLLECTIBLE_HOLY_MANTLE
        or 313
    local incubusId = (CollectibleType ~= nil and type(CollectibleType.COLLECTIBLE_INCUBUS) == "number")
        and CollectibleType.COLLECTIBLE_INCUBUS
        or 360

    local excluded = getExcludedItemSet()

    local function considerItem(id, count)
        if type(id) ~= "number" or id <= 0 or type(count) ~= "number" or count <= 0 then
            return
        end
        if excluded[id] or Registry.IsApexRelic(id) then
            return
        end
        if pType == lostType and id == holyMantleId then
            return
        end
        local eligibleCount = math.floor(count)
        if pType == lilithType and id == incubusId then
            -- Never sacrifice Lilith's last Incubus copy (prevents blindfolded soft-lock).
            eligibleCount = eligibleCount - 1
        end
        if eligibleCount <= 0 then
            return
        end
        local cfg = itemConfig:GetCollectible(id)
        if cfg and isPassiveItemType(cfg) and not isQuestConfig(cfg) then
            for _ = 1, eligibleCount do
                candidates[#candidates + 1] = id
            end
        end
    end

    if type(player.GetCollectiblesList) == "function" then
        local okList, list = pcall(player.GetCollectiblesList, player)
        if okList and type(list) == "table" then
            local ownedIds = {}
            for id, count in pairs(list) do
                if type(id) == "number" and id > 0 and type(count) == "number" and count > 0 then
                    ownedIds[#ownedIds + 1] = id
                end
            end
            table.sort(ownedIds)
            for _, id in ipairs(ownedIds) do
                considerItem(id, list[id])
            end
            return candidates
        end
    end

    if type(player.GetCollectibleNum) ~= "function" then
        return candidates
    end

    local maxId = (CollectibleType ~= nil and type(CollectibleType.NUM_COLLECTIBLES) == "number")
        and (CollectibleType.NUM_COLLECTIBLES - 1)
        or 732
    if type(itemConfig.GetCollectibles) == "function" then
        local ok, list = pcall(itemConfig.GetCollectibles, itemConfig)
        if ok and list ~= nil and type(list.Size) == "number" and list.Size > 0 then
            maxId = list.Size - 1
        end
    end

    for id = 1, maxId do
        if not excluded[id] and not Registry.IsApexRelic(id) then
            local okCount, count = pcall(player.GetCollectibleNum, player, id, true, true)
            if okCount and type(count) == "number" and count > 0 then
                considerItem(id, count)
            end
        end
    end
    return candidates
end

local function pickPassiveToRemove(candidates, seed)
    if type(candidates) ~= "table" or #candidates == 0 then
        return nil
    end
    local rng = RNG()
    local safeSeed = (type(seed) == "number" and seed > 0) and seed or 1
    rng:SetSeed(safeSeed, 35)
    local idx = rng:RandomInt(#candidates) + 1
    return candidates[idx]
end

local function deductNonLethalHearts(player, amount)
    if not player or amount <= 0 then
        return
    end
    local red = getNum(player, "GetHearts")
    -- In Isaac, GetSoulHearts() already includes black hearts.
    local soul = getNum(player, "GetSoulHearts")
    local total = red + soul
    -- Absolute guarantee: never reduce red + soul below 1 half-heart.
    local safeAmount = math.max(0, math.min(amount, total - 1))
    if safeAmount <= 0 then
        return
    end
    local redToTake = math.min(safeAmount, red)
    local soulToTake = safeAmount - redToTake
    if redToTake > 0 and type(player.AddHearts) == "function" then
        player:AddHearts(-redToTake)
    end
    if soulToTake > 0 and type(player.AddSoulHearts) == "function" then
        player:AddSoulHearts(-soulToTake)
    end
end

local function resolveInventoryTwin(player)
    if player == nil or PlayerType == nil or type(player.GetPlayerType) ~= "function" then
        return player
    end
    local okPt, pt = pcall(player.GetPlayerType, player)
    if not okPt or pt ~= PlayerType.PLAYER_THESOUL_B then
        return player
    end
    for _, methodName in ipairs({ "GetMainTwin", "GetOtherTwin" }) do
        if type(player[methodName]) == "function" then
            local okT, twin = pcall(player[methodName], player)
            if okT and twin ~= nil and not isSameEntity(twin, player) and type(twin.GetPlayerType) == "function" then
                local okTPt, tPt = pcall(twin.GetPlayerType, twin)
                if okTPt and tPt == PlayerType.PLAYER_THEFORGOTTEN_B then
                    return twin
                end
            end
        end
    end
    return player
end

local function applyCost(player, plan, seed)
    if not player or type(plan) ~= "table" then
        return
    end
    local invPlayer = resolveInventoryTwin(player)
    local kind = plan.kind
    if kind == "passive" then
        local chosen = pickPassiveToRemove(plan.passiveCandidates, seed)
        if chosen ~= nil and type(invPlayer.RemoveCollectible) == "function" then
            invPlayer:RemoveCollectible(chosen)
        end
    elseif kind == "heart" then
        deductNonLethalHearts(player, plan.hearts or 0)
    elseif kind == "coins" then
        local cost = math.min(plan.coins or 0, getNum(player, "GetNumCoins"))
        if cost > 0 and type(player.AddCoins) == "function" then
            player:AddCoins(-cost)
        end
    elseif kind == "coins_and_passive" then
        local currentCoins = getNum(player, "GetNumCoins")
        if currentCoins > 0 and type(player.AddCoins) == "function" then
            player:AddCoins(-currentCoins)
        end
        local chosen = pickPassiveToRemove(plan.passiveCandidates, seed)
        if chosen ~= nil and type(invPlayer.RemoveCollectible) == "function" then
            invPlayer:RemoveCollectible(chosen)
        end
    elseif kind == "coins_all" then
        local currentCoins = getNum(player, "GetNumCoins")
        if currentCoins > 0 and type(player.AddCoins) == "function" then
            player:AddCoins(-currentCoins)
        end
    elseif kind == "free" then
        -- No cost deducted.
    end
end

local function mirrorRelicToCompanion(player, relicDef)
    if not player or not relicDef or relicDef.itemId <= 0 then
        return
    end
    local methods = nil
    if relicDef.key == "jacob_esau" then
        methods = { "GetOtherTwin", "GetMainTwin" }
    elseif relicDef.key == "t_lazarus" then
        methods = { "GetFlippedForm", "GetOtherTwin" }
    else
        return
    end
    for _, methodName in ipairs(methods) do
        if type(player[methodName]) == "function" then
            local ok, other = pcall(player[methodName], player)
            if ok and other ~= nil and not isSameEntity(other, player) then
                local otherDef = Registry.GetByPlayer(other)
                if not otherDef or otherDef.key == relicDef.key then
                    local hasItem = false
                    if type(other.HasCollectible) == "function" then
                        local okHas, res = pcall(other.HasCollectible, other, relicDef.itemId)
                        hasItem = okHas and res == true
                    end
                    if not hasItem and type(other.AddCollectible) == "function" then
                        pcall(other.AddCollectible, other, relicDef.itemId, 0, false)
                    end
                end
            end
        end
    end
end

local function distanceBetween(a, b)
    if not a or not b then
        return math.huge
    end
    local dx = (a.X or 0) - (b.X or 0)
    local dy = (a.Y or 0) - (b.Y or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function getRoomBounds(room, center)
    local topLeft = (room and type(room.GetTopLeftPos) == "function") and room:GetTopLeftPos() or Vector(center.X - 260, center.Y - 140)
    local bottomRight = (room and type(room.GetBottomRightPos) == "function") and room:GetBottomRightPos() or Vector(center.X + 260, center.Y + 140)
    return topLeft, bottomRight
end

local function buildForbiddenPoints(room, center, topLeft, bottomRight)
    local points = {
        center,                               -- Room center / trapdoor center
        Vector(center.X - 40, center.Y),      -- Polaroid spawn spot
        Vector(center.X + 40, center.Y),      -- Negative spawn spot
        Vector(center.X, center.Y - 80),      -- Trapdoor spot below top wall
        Vector(center.X, center.Y + 80),      -- Vanilla boss pedestal offset
        Vector(center.X, topLeft.Y),          -- Top wall / Boss Rush opening
        Vector(center.X, bottomRight.Y),      -- Bottom wall / door
        Vector(topLeft.X, center.Y),          -- Left wall / door
        Vector(bottomRight.X, center.Y),      -- Right wall / door
    }
    if room and type(room.GetDoor) == "function" then
        for slot = 0, 7 do
            local ok, door = pcall(room.GetDoor, room, slot)
            if ok and door ~= nil and door.Position ~= nil then
                points[#points + 1] = door.Position
            end
        end
    end
    return points
end

local function isGridTileFree(room, pos)
    if not room or type(room.GetGridEntity) ~= "function" then
        return true
    end
    if type(room.GetGridIndex) == "function" then
        local okIdx, idx = pcall(room.GetGridIndex, room, pos)
        if okIdx and type(idx) == "number" and idx >= 0 then
            local okEnt, ent = pcall(room.GetGridEntity, room, idx)
            if okEnt and ent ~= nil then
                return false
            end
        end
    end
    return true
end

local function isWithinBounds(pos, topLeft, bottomRight, margin)
    return pos.X >= topLeft.X + margin
        and pos.X <= bottomRight.X - margin
        and pos.Y >= topLeft.Y + margin
        and pos.Y <= bottomRight.Y - margin
end

local function minDistToList(pos, list)
    local best = math.huge
    for _, other in ipairs(list) do
        local d = distanceBetween(pos, other)
        if d < best then
            best = d
        end
    end
    return best
end

local function findOwnerPlayer(slotKey)
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil
    end
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local p = game:GetPlayer(i)
        if p and not isPuppetPlayer(p) and SaveManager.GetPlayerSlotKey(p) == slotKey then
            return p
        end
    end
    return nil
end

local function onPostGameStarted()
    resetCaches()
end

local function onPostNewRoom()
    removedHashes = {}
    renderPlanCache = {}
end

local function onPreSpawnCleanAward()
    AltarManager.TrySpawnMomAltars()
    -- Never return true: vanilla Polaroid / Negative / trapdoor / Boss Rush must still spawn.
    return nil
end

local function onPostPickupInit(_, pickup)
    rehydrateAltarData(pickup)
end

local function onPrePickupCollision(_, pickup, collider)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    local data = rehydrateAltarData(pickup)
    if not data or data.ApexIsAltar ~= true then
        return nil
    end
    local player = nil
    if collider ~= nil and type(collider.ToPlayer) == "function" then
        player = collider:ToPlayer()
    end
    if player == nil then
        return nil
    end
    AltarManager.TryPurchaseAltar(pickup, player)
    -- Always cancel vanilla pickup collision on altar pedestals (blocks thieves and double-collection).
    return false
end

local function getRenderFingerprint(owner, relicDef)
    local ownerKey = getEntityKey(owner) or ""
    local relicKey = (relicDef and relicDef.key) or ""
    local pType = getNum(owner, "GetPlayerType")
    local itemCount = getNum(owner, "GetCollectibleCount")
    local coins = getNum(owner, "GetNumCoins")
    local red = getNum(owner, "GetHearts")
    local soul = getNum(owner, "GetSoulHearts")
    return ownerKey .. "|" .. relicKey .. "|" .. pType .. "|" .. itemCount .. "|" .. coins .. "|" .. red .. "|" .. soul
end

local function onPostPickupRender(_, pickup, renderOffset)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return
    end
    if not isEntityAlive(pickup) then
        return
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if isWaterReflectPass(room) then
        return
    end
    local data = rehydrateAltarData(pickup)
    if not data or data.ApexIsAltar ~= true or data.ApexAltarPaid == true then
        return
    end
    if Isaac == nil or type(Isaac.WorldToScreen) ~= "function" or type(Isaac.RenderText) ~= "function" then
        return
    end
    local owner = data.ApexOwnerSlotKey and findOwnerPlayer(data.ApexOwnerSlotKey) or nil
    if not owner then
        return
    end
    local relicDef = (data.ApexOwnerRelicKey and Registry.GetByKey(data.ApexOwnerRelicKey))
        or Registry.GetByItemId(pickup.SubType)
        or Registry.GetByPlayer(owner)
    local cacheKey = getEntityKey(pickup)
    local fingerprint = getRenderFingerprint(owner, relicDef)
    local cached = cacheKey ~= nil and renderPlanCache[cacheKey] or nil
    local plan = nil
    if cached ~= nil and cached.fingerprint == fingerprint then
        plan = cached.plan
    else
        plan = AltarManager.EvaluateCost(owner, relicDef)
        if cacheKey ~= nil then
            renderPlanCache[cacheKey] = {
                fingerprint = fingerprint,
                plan = plan,
            }
        end
    end
    local label = plan and plan.displayTextEN or ""
    if label == "" then
        return
    end
    local screenPos = computeScreenPos(pickup.Position, renderOffset, room)
    if not screenPos then
        return
    end
    local width = (type(Isaac.GetTextWidth) == "function") and Isaac.GetTextWidth(label) or (#label * 6)
    Isaac.RenderText(label, screenPos.X - width * 0.5, screenPos.Y + 12, 1, 0.85, 0.25, 1)
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    mod:RemoveCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit)
    mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision)
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_RENDER, onPostPickupRender)
end

function AltarManager.Init(mod, hooks)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    hooksRef = type(hooks) == "table" and hooks or nil
    resetCaches()

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    modRef:AddCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, onPreSpawnCleanAward)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_INIT, onPostPickupInit, PickupVariant.PICKUP_COLLECTIBLE)
    modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, onPrePickupCollision, PickupVariant.PICKUP_COLLECTIBLE)
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_RENDER, onPostPickupRender, PickupVariant.PICKUP_COLLECTIBLE)
end

function AltarManager.IsUnpaidAltarPickup(pickup)
    local data = rehydrateAltarData(pickup)
    return data ~= nil and data.ApexIsAltar == true and data.ApexAltarPaid ~= true
end

function AltarManager.IsMomBossRoom()
    local game = getGame()
    if not game then
        return false
    end
    if type(game.IsGreedMode) == "function" and game:IsGreedMode() == true then
        return false
    end
    local level = type(game.GetLevel) == "function" and game:GetLevel() or nil
    local room = type(game.GetRoom) == "function" and game:GetRoom() or nil
    if not level or not room then
        return false
    end
    if type(level.IsAscent) == "function" and level:IsAscent() == true then
        return false
    end
    if type(level.GetDimension) == "function" and level:GetDimension() ~= 0 then
        return false
    end
    if type(room.GetType) ~= "function" or room:GetType() ~= RoomType.ROOM_BOSS then
        return false
    end

    local stage = type(level.GetStage) == "function" and level:GetStage() or -1
    local curses = (type(level.GetCurses) == "function") and (level:GetCurses() or 0) or 0
    local labyrinthMask = (LevelCurse ~= nil and type(LevelCurse.CURSE_OF_LABYRINTH) == "number")
        and LevelCurse.CURSE_OF_LABYRINTH
        or (1 << 1)
    local isMomStage = (stage == LevelStage.STAGE3_2)
        or (stage == LevelStage.STAGE3_1 and (curses & labyrinthMask) ~= 0)
    if not isMomStage then
        return false
    end

    if type(room.GetBossID) == "function" then
        local bossId = room:GetBossID()
        if type(bossId) == "number" and bossId ~= 0 and not MOM_BOSS_IDS[bossId] then
            return false
        end
    end

    return true
end

function AltarManager.EvaluateCost(player, relicDef)
    local resolvedDef = relicDef or (player and Registry.GetByPlayer(player) or nil)
    local archetype = (resolvedDef and resolvedDef.costArchetype) or "standard"
    local invPlayer = resolveInventoryTwin(player)
    local candidates = collectEligiblePassives(invPlayer)

    if archetype == "wealth" then
        local coins = getNum(player, "GetNumCoins")
        if coins >= WEALTH_COIN_COST then
            return {
                kind = "coins",
                coins = WEALTH_COIN_COST,
                displayTextEN = "30c",
                displayTextCN = "30金币",
            }
        elseif #candidates >= MIN_PASSIVES_FOR_SACRIFICE then
            return {
                kind = "coins_and_passive",
                coins = coins,
                passiveCandidates = candidates,
                displayTextEN = tostring(coins) .. "c + 1 Item",
                displayTextCN = tostring(coins) .. "金币 + 1道具",
            }
        else
            return {
                kind = "coins_all",
                coins = coins,
                displayTextEN = coins > 0 and ("All " .. tostring(coins) .. "c") or "Free (0c)",
                displayTextCN = coins > 0 and ("清空" .. tostring(coins) .. "金币") or "免费(0金币)",
            }
        end
    elseif archetype == "fragile" then
        if #candidates >= MIN_PASSIVES_FOR_SACRIFICE then
            return {
                kind = "passive",
                passiveCandidates = candidates,
                displayTextEN = "1 Item",
                displayTextCN = "献祭1道具",
            }
        else
            return {
                kind = "free",
                displayTextEN = "Free Trial",
                displayTextCN = "试炼免费",
            }
        end
    end

    -- Standard archetype
    if #candidates >= MIN_PASSIVES_FOR_SACRIFICE then
        return {
            kind = "passive",
            passiveCandidates = candidates,
            displayTextEN = "1 Item",
            displayTextCN = "献祭1道具",
        }
    end

    local red = getNum(player, "GetHearts")
    -- In Isaac, GetSoulHearts() already includes black hearts.
    local soul = getNum(player, "GetSoulHearts")
    local totalHalfHearts = red + soul
    local safeHearts = math.max(0, math.min(HEART_COST_HALF_HEARTS, totalHalfHearts - 1))
    local labelEN = "Free (Last HP)"
    local labelCN = "免费(残血保护)"
    if safeHearts >= 2 then
        labelEN = "1 Heart"
        labelCN = "1颗心"
    elseif safeHearts == 1 then
        labelEN = "0.5 Heart"
        labelCN = "半颗心"
    end
    return {
        kind = "heart",
        hearts = safeHearts,
        displayTextEN = labelEN,
        displayTextCN = labelCN,
    }
end

function AltarManager.FindSafeAltarPosition(room, existingPositions)
    local center = (room and type(room.GetCenterPos) == "function") and room:GetCenterPos() or Vector(320, 280)
    local topLeft, bottomRight = getRoomBounds(room, center)
    local forbidden = buildForbiddenPoints(room, center, topLeft, bottomRight)
    local existing = type(existingPositions) == "table" and existingPositions or {}

    local function evaluateCandidate(rawPos, margin)
        local candidate = rawPos
        if room and type(room.FindFreePickupSpawnPosition) == "function" then
            local ok, snapped = pcall(room.FindFreePickupSpawnPosition, room, rawPos, 0, true)
            if ok and snapped ~= nil then
                candidate = snapped
            end
        end
        if not isWithinBounds(candidate, topLeft, bottomRight, margin) then
            return nil, -1
        end
        if not isGridTileFree(room, candidate) then
            return nil, -1
        end
        local fDist = minDistToList(candidate, forbidden)
        local eDist = minDistToList(candidate, existing)
        local okClear = (fDist >= SAFE_FORBIDDEN_DIST and eDist >= SAFE_EXISTING_DIST)
        local score = math.min(fDist, eDist)
        if okClear then
            return candidate, score
        end
        return nil, score, candidate
    end

    local preferred = {
        Vector(center.X - 120, center.Y - 80),
        Vector(center.X + 120, center.Y - 80),
        Vector(center.X - 120, center.Y + 80),
        Vector(center.X + 120, center.Y + 80),
        Vector(center.X - 160, center.Y - 80),
        Vector(center.X + 160, center.Y - 80),
        Vector(center.X - 160, center.Y + 80),
        Vector(center.X + 160, center.Y + 80),
        Vector(center.X - 160, center.Y - 40),
        Vector(center.X + 160, center.Y - 40),
        Vector(center.X - 160, center.Y + 40),
        Vector(center.X + 160, center.Y + 40),
        Vector(center.X - 200, center.Y - 80),
        Vector(center.X + 200, center.Y - 80),
        Vector(center.X - 200, center.Y + 80),
        Vector(center.X + 200, center.Y + 80),
    }

    local bestPos = nil
    local bestScore = -1

    for _, raw in ipairs(preferred) do
        local okPos, score, fallbackCandidate = evaluateCandidate(raw, WALL_MARGIN)
        if okPos then
            return okPos
        end
        if fallbackCandidate and score > bestScore then
            bestPos = fallbackCandidate
            bestScore = score
        end
    end

    if room and type(room.GetGridSize) == "function" and type(room.GetGridWidth) == "function" and type(room.GetGridPosition) == "function" then
        local gridSize = room:GetGridSize()
        local width = room:GetGridWidth()
        local height = math.floor(gridSize / width)
        for row = 1, height - 2 do
            for col = 1, width - 2 do
                local idx = row * width + col
                local isEmpty = true
                if type(room.GetGridEntity) == "function" then
                    local okEnt, ent = pcall(room.GetGridEntity, room, idx)
                    if okEnt and ent ~= nil then
                        isEmpty = false
                    end
                end
                if isEmpty then
                    local okPos, rawPos = pcall(room.GetGridPosition, room, idx)
                    if okPos and rawPos ~= nil then
                        local accepted, score, fallbackCandidate = evaluateCandidate(rawPos, FALLBACK_WALL_MARGIN)
                        if accepted then
                            return accepted
                        end
                        if fallbackCandidate and score > bestScore then
                            bestPos = fallbackCandidate
                            bestScore = score
                        end
                    end
                end
            end
        end
    end

    return bestPos or Vector(center.X - 120, center.Y - 80)
end

function AltarManager.TrySpawnMomAltars()
    if not AltarManager.IsMomBossRoom() then
        return 0
    end
    if not SaveManager.GetConfig().pityAltarEnabled then
        return 0
    end
    if SaveManager.HasAltarSpawned() then
        return 0
    end

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return 0
    end

    local targets = {}
    local seenSlots = {}
    local numPlayers = game:GetNumPlayers()
    for i = 0, numPlayers - 1 do
        local player = game:GetPlayer(i)
        if player and not isPuppetPlayer(player) then
            local relicDef = Registry.GetByPlayer(player)
            if relicDef and relicDef.itemId > 0 then
                local slotKey = SaveManager.GetPlayerSlotKey(player)
                if slotKey and not seenSlots[slotKey] then
                    seenSlots[slotKey] = true
                    if not SaveManager.HasRelicCollected(slotKey) then
                        targets[#targets + 1] = {
                            slotKey = slotKey,
                            relicDef = relicDef,
                        }
                    end
                end
            end
        end
    end

    if #targets == 0 then
        return 0
    end

    local room = type(game.GetRoom) == "function" and game:GetRoom() or nil
    local occupied = {}
    if Isaac ~= nil and type(Isaac.FindByType) == "function" then
        for _, p in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) or {}) do
            if isEntityAlive(p) and p.Position ~= nil then
                occupied[#occupied + 1] = p.Position
            end
        end
    end

    local spawned = 0
    for _, target in ipairs(targets) do
        local pos = AltarManager.FindSafeAltarPosition(room, occupied)
        local pickup = Isaac.Spawn(
            EntityType.ENTITY_PICKUP,
            PickupVariant.PICKUP_COLLECTIBLE,
            target.relicDef.itemId,
            pos,
            Vector(0, 0),
            nil
        )
        if pickup then
            local data = getPickupData(pickup)
            if data then
                data.ApexIsAltar = true
                data.ApexIsQ5 = true
                data.ApexOwnerSlotKey = target.slotKey
                data.ApexOwnerRelicKey = target.relicDef.key
                data.ApexRelicId = target.relicDef.itemId
                data.ApexAltarPaid = false
            end
            if pickup.InitSeed ~= nil then
                local runState = SaveManager.GetRunState()
                if type(runState) == "table" then
                    if type(runState.unpaidAltars) ~= "table" then
                        runState.unpaidAltars = {}
                    end
                    runState.unpaidAltars[tostring(pickup.InitSeed)] = {
                        slotKey = target.slotKey,
                        relicKey = target.relicDef.key,
                        itemId = target.relicDef.itemId,
                    }
                end
            end
            occupied[#occupied + 1] = pickup.Position or pos
            SaveManager.MarkRelicSpawned(target.slotKey)
            spawned = spawned + 1
        end
    end

    if spawned > 0 then
        SaveManager.MarkAltarSpawned()
    end

    return spawned
end

function AltarManager.TryPurchaseAltar(pickup, player)
    if not pickup or not player or not isEntityAlive(pickup) then
        return false
    end
    if isPuppetPlayer(player) then
        return false
    end
    if pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return false
    end
    local data = rehydrateAltarData(pickup)
    if not data or data.ApexIsAltar ~= true then
        return false
    end

    -- Always enforce owner lock before touching payment state or player inventory.
    if not PoolManager.IsAllowedOwner(pickup, player) then
        return false
    end

    -- Atomic anti-double-charge guard across collision frames and re-entrancy.
    if data.ApexAltarPaid == true then
        return false
    end

    local relicDef = (data.ApexOwnerRelicKey and Registry.GetByKey(data.ApexOwnerRelicKey))
        or Registry.GetByItemId(pickup.SubType)
        or Registry.GetByPlayer(player)
    if not relicDef or relicDef.itemId <= 0 then
        return false
    end

    local slotKey = data.ApexOwnerSlotKey or SaveManager.GetPlayerSlotKey(player)
    local alreadyCollected = SaveManager.HasRelicCollected(slotKey)
    local plan = AltarManager.EvaluateCost(player, relicDef)

    data.ApexAltarPaid = true
    if pickup.InitSeed ~= nil then
        local runState = SaveManager.GetRunState()
        if type(runState) == "table" and type(runState.unpaidAltars) == "table" then
            runState.unpaidAltars[tostring(pickup.InitSeed)] = nil
        end
    end

    applyCost(player, plan, pickup.InitSeed)

    -- Mark collected BEFORE AddCollectible so PoolManager's MC_POST_ADD_COLLECTIBLE does not double-fire hooks.
    SaveManager.MarkRelicCollected(slotKey)

    local recipient = resolveInventoryTwin(player)
    local playerAlreadyHas = false
    if type(recipient.HasCollectible) == "function" then
        local okHas, res = pcall(recipient.HasCollectible, recipient, relicDef.itemId)
        playerAlreadyHas = okHas and res == true
    end
    if not playerAlreadyHas and type(recipient.AddCollectible) == "function" then
        recipient:AddCollectible(relicDef.itemId, 0, true)
    end

    mirrorRelicToCompanion(recipient, relicDef)

    if type(player.AnimateCollectible) == "function" then
        pcall(player.AnimateCollectible, player, relicDef.itemId)
    end

    safeRemoveEntity(pickup)

    if not alreadyCollected and hooksRef and type(hooksRef.onRelicCollected) == "function" then
        hooksRef.onRelicCollected(player, relicDef)
    end

    return true
end

return AltarManager
