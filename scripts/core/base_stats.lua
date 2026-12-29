-- Unified per-character Quality 5 relic base stat cache evaluation,
-- one-time health-safe pickup heart grants, and CN/EN EID stat formatting (Spec §4.7).

local defaultRegistry = require("scripts.core.registry")
local defaultSaveManager = require("scripts.core.save_manager")
local defaultUtils = require("scripts.core.utils")

local BaseStats = {}

local MAX_MOVE_SPEED = 2.0
local RANGE_UNITS_PER_TILE = 40.0

local modRef = nil
local RegistryRef = defaultRegistry
local SaveManagerRef = defaultSaveManager
local UtilsRef = defaultUtils

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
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

local function getPlayerType(player)
    if player == nil or type(player.GetPlayerType) ~= "function" then
        return nil
    end
    local ok, pt = pcall(player.GetPlayerType, player)
    if ok and type(pt) == "number" then
        return pt
    end
    return nil
end

local function isNoHealthGrantPlayer(player)
    local pt = getPlayerType(player)
    if pt == nil or PlayerType == nil then
        return false
    end
    return pt == PlayerType.PLAYER_THELOST
        or pt == PlayerType.PLAYER_THELOST_B
        or pt == PlayerType.PLAYER_KEEPER
        or pt == PlayerType.PLAYER_KEEPER_B
end

local function isNoRedContainerPlayer(player)
    local pt = getPlayerType(player)
    if pt == nil or PlayerType == nil then
        return false
    end
    return pt == PlayerType.PLAYER_EVE
end

local function hasHeartGrants(bs)
    if type(bs) ~= "table" then
        return false
    end
    return (isFinite(bs.maxHearts) and bs.maxHearts > 0)
        or (isFinite(bs.soulHearts) and bs.soulHearts > 0)
        or (isFinite(bs.blackHearts) and bs.blackHearts > 0)
        or (isFinite(bs.boneHearts) and bs.boneHearts > 0)
end

local function formatNumber(n)
    return string.format("%g", n)
end

local function isChineseLang(lang)
    return lang == "cn" or lang == "zh" or lang == "zh_cn" or lang == "zh_CN"
end

function BaseStats.FormatSummary(baseStats, lang)
    if type(baseStats) ~= "table" then
        return ""
    end
    local cn = isChineseLang(lang)
    local parts = {}

    if isFinite(baseStats.damage) and baseStats.damage > 0 then
        local num = formatNumber(baseStats.damage)
        parts[#parts + 1] = cn and ("+" .. num .. " 伤害") or ("+" .. num .. " Damage")
    end
    if isFinite(baseStats.tears) and baseStats.tears > 0 then
        local num = formatNumber(baseStats.tears)
        parts[#parts + 1] = cn and ("+" .. num .. " 射速") or ("+" .. num .. " Tears")
    end
    if isFinite(baseStats.speed) and baseStats.speed > 0 then
        local num = formatNumber(baseStats.speed)
        parts[#parts + 1] = cn and ("+" .. num .. " 移速") or ("+" .. num .. " Speed")
    end
    if isFinite(baseStats.range) and baseStats.range > 0 then
        local num = formatNumber(baseStats.range)
        parts[#parts + 1] = cn and ("+" .. num .. " 射程") or ("+" .. num .. " Range")
    end
    if isFinite(baseStats.luck) and baseStats.luck > 0 then
        local num = formatNumber(baseStats.luck)
        parts[#parts + 1] = cn and ("+" .. num .. " 幸运") or ("+" .. num .. " Luck")
    end
    if isFinite(baseStats.maxHearts) and baseStats.maxHearts > 0 then
        local count = baseStats.maxHearts / 2.0
        local num = formatNumber(count)
        if cn then
            parts[#parts + 1] = "+" .. num .. " 红心容器"
        else
            parts[#parts + 1] = "+" .. num .. (count == 1 and " Red Heart Container" or " Red Heart Containers")
        end
    end
    if isFinite(baseStats.soulHearts) and baseStats.soulHearts > 0 then
        local count = baseStats.soulHearts / 2.0
        local num = formatNumber(count)
        if cn then
            parts[#parts + 1] = "+" .. num .. " 魂心"
        else
            parts[#parts + 1] = "+" .. num .. (count == 1 and " Soul Heart" or " Soul Hearts")
        end
    end
    if isFinite(baseStats.blackHearts) and baseStats.blackHearts > 0 then
        local count = baseStats.blackHearts / 2.0
        local num = formatNumber(count)
        if cn then
            parts[#parts + 1] = "+" .. num .. " 黑心"
        else
            parts[#parts + 1] = "+" .. num .. (count == 1 and " Black Heart" or " Black Hearts")
        end
    end
    if isFinite(baseStats.boneHearts) and baseStats.boneHearts > 0 then
        local count = baseStats.boneHearts
        local num = formatNumber(count)
        if cn then
            parts[#parts + 1] = "+" .. num .. " 骨心"
        else
            parts[#parts + 1] = "+" .. num .. (count == 1 and " Bone Heart" or " Bone Hearts")
        end
    end

    if #parts == 0 then
        return ""
    end
    return "↑ " .. table.concat(parts, cn and "，" or ", ")
end

local function onEvaluateCache(_, player, cacheFlag)
    if player == nil or isPuppetPlayer(player) or CacheFlag == nil then
        return
    end
    local reg = RegistryRef or defaultRegistry
    local utils = UtilsRef or defaultUtils
    if reg == nil or type(reg.GetAll) ~= "function" or type(player.HasCollectible) ~= "function" then
        return
    end

    local pt = getPlayerType(player)
    local isTaintedSoul = (PlayerType ~= nil and pt == PlayerType.PLAYER_THESOUL_B)
    local twinForSoul = nil
    if isTaintedSoul then
        local selfHash = utils.GetPtrHash(player)
        if type(player.GetMainTwin) == "function" then
            local okM, mainTwin = pcall(player.GetMainTwin, player)
            if okM and mainTwin ~= nil and utils.GetPtrHash(mainTwin) ~= selfHash then
                twinForSoul = mainTwin
            end
        end
        if twinForSoul == nil and type(player.GetOtherTwin) == "function" then
            local okO, otherTwin = pcall(player.GetOtherTwin, player)
            if okO and otherTwin ~= nil and utils.GetPtrHash(otherTwin) ~= selfHash then
                twinForSoul = otherTwin
            end
        end
    end

    local all = reg.GetAll()
    for i = 1, #all do
        local def = all[i]
        local bs = def.baseStats
        if type(def.itemId) == "number" and def.itemId > 0 and type(bs) == "table" then
            local okHas, has = pcall(player.HasCollectible, player, def.itemId)
            local owns = (okHas and has == true)
            if not owns and isTaintedSoul and def.key == "t_forgotten" and cacheFlag == CacheFlag.CACHE_SPEED and twinForSoul ~= nil and type(twinForSoul.HasCollectible) == "function" then
                local okTwinHas, twinHas = pcall(twinForSoul.HasCollectible, twinForSoul, def.itemId)
                owns = (okTwinHas and twinHas == true)
            end
            if owns then
                if cacheFlag == CacheFlag.CACHE_DAMAGE and isFinite(bs.damage) and bs.damage > 0 then
                    player.Damage = (isFinite(player.Damage) and player.Damage or 3.5) + bs.damage
                elseif cacheFlag == CacheFlag.CACHE_FIREDELAY and isFinite(bs.tears) and bs.tears > 0 then
                    utils.AddFlatTears(player, bs.tears)
                elseif cacheFlag == CacheFlag.CACHE_SPEED and isFinite(bs.speed) and bs.speed > 0 then
                    local cur = isFinite(player.MoveSpeed) and player.MoveSpeed or 1.0
                    player.MoveSpeed = math.max(cur, math.min(MAX_MOVE_SPEED, cur + bs.speed))
                elseif cacheFlag == CacheFlag.CACHE_RANGE and isFinite(bs.range) and bs.range > 0 then
                    local cur = isFinite(player.TearRange) and player.TearRange or 260.0
                    player.TearRange = cur + bs.range * RANGE_UNITS_PER_TILE
                elseif cacheFlag == CacheFlag.CACHE_LUCK and isFinite(bs.luck) and bs.luck > 0 then
                    local cur = isFinite(player.Luck) and player.Luck or 0.0
                    player.Luck = cur + bs.luck
                end
            end
        end
    end
end

local function onPostAddCollectible(_, collectibleId, _charge, firstTime, _slot, _varData, player)
    if firstTime == false or player == nil or isPuppetPlayer(player) then
        return
    end
    local reg = RegistryRef or defaultRegistry
    local saveMgr = SaveManagerRef or defaultSaveManager
    if reg == nil or type(reg.GetByItemId) ~= "function" then
        return
    end

    local def = reg.GetByItemId(collectibleId)
    if def == nil or not hasHeartGrants(def.baseStats) then
        return
    end
    if isNoHealthGrantPlayer(player) then
        return
    end

    local rData = nil
    if saveMgr ~= nil and type(saveMgr.GetRelicData) == "function" then
        rData = saveMgr.GetRelicData(player, def.key)
    end
    if type(rData) == "table" and rData.baseHeartsGranted == true then
        return
    end
    if type(rData) == "table" then
        rData.baseHeartsGranted = true
    end

    local bs = def.baseStats
    if isFinite(bs.maxHearts) and bs.maxHearts > 0 and not isNoRedContainerPlayer(player) then
        if type(player.AddMaxHearts) == "function" then
            pcall(player.AddMaxHearts, player, bs.maxHearts, true)
        end
        if type(player.AddHearts) == "function" then
            pcall(player.AddHearts, player, bs.maxHearts)
        end
    end
    if isFinite(bs.soulHearts) and bs.soulHearts > 0 and type(player.AddSoulHearts) == "function" then
        pcall(player.AddSoulHearts, player, bs.soulHearts)
    end
    if isFinite(bs.blackHearts) and bs.blackHearts > 0 then
        if type(player.AddBlackHearts) == "function" then
            pcall(player.AddBlackHearts, player, bs.blackHearts)
        elseif type(player.AddSoulHearts) == "function" then
            pcall(player.AddSoulHearts, player, bs.blackHearts)
        end
    end
    if isFinite(bs.boneHearts) and bs.boneHearts > 0 and type(player.AddBoneHearts) == "function" then
        pcall(player.AddBoneHearts, player, bs.boneHearts)
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    if ModCallbacks.MC_POST_ADD_COLLECTIBLE ~= nil then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
end

function BaseStats.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    RegistryRef = (ctx and ctx.Registry) or defaultRegistry
    SaveManagerRef = (ctx and ctx.SaveManager) or defaultSaveManager
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
    if ModCallbacks.MC_POST_ADD_COLLECTIBLE ~= nil then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
end

return BaseStats
