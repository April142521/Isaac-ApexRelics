-- #26 Tainted Lazarus Q5 Relic: Hourglass of Duality (命运沙漏)
-- Automatically mirrors to the flipped form on pickup (guarded against
-- recursion). Projects 35% of the inactive form's pre-bonus Damage and TPS
-- onto the active form using non-recursive snapshots persisted as plain JSON
-- numbers (never storing BitSet128 TearFlags or EntityPlayer userdata) with
-- zero cache ping-pong and warm-Continue MC_PRE_GAME_EXIT safety.
-- Using Flip (COLLECTIBLE_FLIP = 711) grants 60f (2s) invincibility, room-wide
-- slow + radius-100 bullet clear, and 180f (6s) runtime inheritance of the
-- previous form's TearFlags. Killing strong enemies (MaxHP >= 45) or Bosses
-- accelerates Flip charge (+1 / +2) in SLOT_POCKET without overcharging.

local defaultUtils = require("scripts.core.utils")

local HourglassOfDuality = {
    Key = "t_lazarus",
}

local PROJECTION_RATIO = 0.35
local PROJECTION_EPS = 0.01
local DEFAULT_MAX_FIRE_DELAY = 10.0

local FLIP_DEBOUNCE = 10
local FLIP_IFRAMES = 60
local FLIP_SLOW_DURATION = 150
local FLIP_SLOW_VALUE = 0.55
local FLIP_BULLET_RADIUS = 100.0
local FLIP_INHERIT_DURATION = 180

local STRONG_ENEMY_HP = 45.0
local STRONG_CHARGE_GAIN = 1
local BOSS_CHARGE_GAIN = 2

local modRef = nil
local CompatRef = nil
local RegistryRef = nil
local SaveManagerRef = nil
local UtilsRef = defaultUtils

local gameStarted = false
local isMirroringForm = false
local inProjectionSync = false
local rawSnapshots = {}
local appliedBonus = {}
local lastProjectedPeer = {}
local formTearFlags = {}
local lastActiveForm = {}
local lastFlipFrame = {}
local pendingActiveFlip = {}
local flipInheritState = {}
local countedKillKeys = {}
local fallbackRelicData = {}

local function cloneTearFlags(flags)
    if flags == nil then
        return nil
    end
    if type(flags) == "userdata" and type(_G.BitSet128) == "function" then
        local ok, copy = pcall(function()
            return _G.BitSet128(flags.l, flags.h)
        end)
        if ok and copy ~= nil then
            return copy
        end
    end
    return flags
end

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function getUtils()
    return UtilsRef or defaultUtils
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

local function hasCallback(name)
    if CompatRef ~= nil and type(CompatRef.HasCallback) == "function" then
        return CompatRef.HasCallback(name)
    end
    return type(name) == "string" and ModCallbacks ~= nil and ModCallbacks[name] ~= nil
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

local function hasHourglass(player)
    if player == nil or isPuppetPlayer(player) or isCoopGhost(player) then
        return false, nil
    end
    return getUtils().HasRelic(player, HourglassOfDuality.Key, RegistryRef)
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

local function getOrInitRelicData(player)
    local data = nil
    if player ~= nil and SaveManagerRef ~= nil and type(SaveManagerRef.GetRelicData) == "function" then
        local loaded = SaveManagerRef.GetRelicData(player, HourglassOfDuality.Key)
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
    if type(data.formSnapshots) ~= "table" then
        data.formSnapshots = {}
    end
    return data
end

local function readPersistedFormSnapshot(player, formKey)
    local slotKey = getSlotKey(player)
    if SaveManagerRef ~= nil and type(SaveManagerRef.GetRunState) == "function" then
        local rs = SaveManagerRef.GetRunState()
        local pState = rs and rs.players and rs.players[slotKey]
        local rawR = pState and pState.relicData and pState.relicData[HourglassOfDuality.Key]
        if type(rawR) == "table" and type(rawR.formSnapshots) == "table" then
            return rawR.formSnapshots[formKey]
        end
    elseif fallbackRelicData[slotKey] ~= nil and type(fallbackRelicData[slotKey].formSnapshots) == "table" then
        return fallbackRelicData[slotKey].formSnapshots[formKey]
    end
    return nil
end

local function sameEntity(a, b)
    if a == nil or b == nil then
        return false
    end
    if a == b then
        return true
    end
    return getUtils().GetEntityKey(a) == getUtils().GetEntityKey(b)
end

local function getFlippedForm(player)
    if player == nil then
        return nil
    end
    if type(player.GetFlippedForm) == "function" then
        local ok, other = pcall(player.GetFlippedForm, player)
        if ok and other ~= nil and not sameEntity(other, player) then
            if type(other.Exists) ~= "function" or other:Exists() then
                return other
            end
        end
    end
    if type(player.GetOtherTwin) == "function" then
        local ok, other = pcall(player.GetOtherTwin, player)
        if ok and other ~= nil and not sameEntity(other, player) then
            local pt = (type(other.GetPlayerType) == "function") and other:GetPlayerType() or nil
            if PlayerType ~= nil and (pt == PlayerType.PLAYER_LAZARUS_B or pt == PlayerType.PLAYER_LAZARUS2_B) then
                return other
            end
        end
    end
    return nil
end

local function getFormKey(player)
    if player ~= nil and type(player.GetPlayerType) == "function" and PlayerType ~= nil then
        local ok, pt = pcall(player.GetPlayerType, player)
        if ok then
            if pt == PlayerType.PLAYER_LAZARUS2_B then
                return "dead"
            elseif pt == PlayerType.PLAYER_LAZARUS_B then
                return "alive"
            end
        end
    end
    return "alive"
end

local function getOtherFormKey(formKey)
    return (formKey == "dead") and "alive" or "dead"
end

local function delayToTps(maxFireDelay)
    local d = isFinite(maxFireDelay) and maxFireDelay or DEFAULT_MAX_FIRE_DELAY
    return 30.0 / math.max(0.01, d + 1.0)
end

local function makeEntityRef(entity)
    if type(_G.EntityRef) == "function" and entity ~= nil then
        local ok, ref = pcall(_G.EntityRef, entity)
        if ok and ref ~= nil then
            return ref
        end
    end
    return { Entity = entity }
end

local function getInactiveRawStats(player, slotKey, otherFormKey)
    local slotSnaps = rawSnapshots[slotKey]
    local liveSnap = slotSnaps and slotSnaps[otherFormKey] or nil
    if liveSnap ~= nil and isFinite(liveSnap.damage) and isFinite(liveSnap.tps) then
        return liveSnap.damage, liveSnap.tps
    end

    -- Check persisted pre-projection snapshot BEFORE falling back to live otherForm.Damage/MaxFireDelay
    -- so Save & Continue with a real non-nil GetFlippedForm() never compounds already-projected +35% stats.
    local persisted = readPersistedFormSnapshot(player, otherFormKey)
    if type(persisted) == "table" and (isFinite(persisted.damage) or isFinite(persisted.tps)) then
        local rawDmg = (liveSnap ~= nil and isFinite(liveSnap.damage))
            and liveSnap.damage
            or (isFinite(persisted.damage) and math.max(0, persisted.damage) or 0)
        local rawTps = (liveSnap ~= nil and isFinite(liveSnap.tps))
            and liveSnap.tps
            or (isFinite(persisted.tps) and math.max(0, persisted.tps) or 0)
        return rawDmg, rawTps
    end

    local otherForm = getFlippedForm(player)
    if otherForm ~= nil then
        local otherEntKey = getUtils().GetEntityKey(otherForm)
        local otherApplied = appliedBonus[otherEntKey] or { damage = 0, tps = 0 }
        local rawDmg = (liveSnap ~= nil and isFinite(liveSnap.damage))
            and liveSnap.damage
            or math.max(0, (isFinite(otherForm.Damage) and otherForm.Damage or 3.5) - (otherApplied.damage or 0))
        local rawTps = (liveSnap ~= nil and isFinite(liveSnap.tps))
            and liveSnap.tps
            or math.max(0, delayToTps(otherForm.MaxFireDelay) - (otherApplied.tps or 0))
        return rawDmg, rawTps
    end

    return 0.0, 0.0
end

local function resolveFlipSlot(player)
    local flipId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_FLIP) or 711
    if player == nil or type(player.GetActiveItem) ~= "function" then
        return nil
    end
    local slots = {
        (ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET) or 2,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_PRIMARY) or 0,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_SECONDARY) or 1,
        (ActiveSlot ~= nil and ActiveSlot.SLOT_POCKET2) or 3,
    }
    for i = 1, #slots do
        local okItem, item = pcall(player.GetActiveItem, player, slots[i])
        if okItem and item == flipId then
            return slots[i]
        end
    end
    return nil
end

local function triggerFlipBurst(sourcePlayer, newFormPlayer, slotKey, prevFlags, now)
    if now < (lastFlipFrame[slotKey] or -999) + FLIP_DEBOUNCE then
        return
    end
    lastFlipFrame[slotKey] = now

    local primary = newFormPlayer or sourcePlayer
    if sourcePlayer ~= nil and type(sourcePlayer.SetMinDamageCooldown) == "function" then
        pcall(sourcePlayer.SetMinDamageCooldown, sourcePlayer, FLIP_IFRAMES)
    end
    if newFormPlayer ~= nil and type(newFormPlayer.SetMinDamageCooldown) == "function" then
        pcall(newFormPlayer.SetMinDamageCooldown, newFormPlayer, FLIP_IFRAMES)
    end

    if prevFlags ~= nil then
        flipInheritState[slotKey] = {
            flags = cloneTearFlags(prevFlags),
            expireFrame = now + FLIP_INHERIT_DURATION,
        }
    end

    local utils = getUtils()
    local center = (primary ~= nil and primary.Position) or Vector(320, 280)
    utils.ClearEnemyProjectiles(center, FLIP_BULLET_RADIUS)

    if Isaac ~= nil and type(Isaac.GetRoomEntities) == "function" then
        local okList, list = pcall(Isaac.GetRoomEntities)
        if okList and type(list) == "table" then
            local srcRef = makeEntityRef(primary)
            local slowColor = (Color ~= nil) and Color(0.65, 0.65, 0.95, 1, 0, 0, 0) or nil
            for i = 1, #list do
                local ent = list[i]
                if utils.IsHostileEnemy(ent) and type(ent.AddSlowing) == "function" then
                    pcall(ent.AddSlowing, ent, srcRef, FLIP_SLOW_DURATION, FLIP_SLOW_VALUE, slowColor)
                end
            end
        end
    end

    if SoundEffect ~= nil then
        local formKey = getFormKey(primary)
        local sfx = (formKey == "dead") and SoundEffect.SOUND_LAZARUS_FLIP_DEAD or SoundEffect.SOUND_LAZARUS_FLIP_ALIVE
        if sfx ~= nil then
            utils.PlaySound(sfx, 0.85, 1.0)
        end
    end
end

local function resetSessionState(clearFallback)
    isMirroringForm = false
    inProjectionSync = false
    rawSnapshots = {}
    appliedBonus = {}
    lastProjectedPeer = {}
    formTearFlags = {}
    lastActiveForm = {}
    lastFlipFrame = {}
    pendingActiveFlip = {}
    flipInheritState = {}
    countedKillKeys = {}
    if clearFallback then
        fallbackRelicData = {}
    end
end

-- Callbacks

local function onPostGameStarted(_, isContinued)
    gameStarted = true
    resetSessionState(isContinued ~= true)
end

local function onPreGameExit()
    gameStarted = false
    resetSessionState(false)
end

local function onPostNewRoom()
    countedKillKeys = {}
end

local function onPostAddCollectible(_, collectibleId, _charge, _firstTime, _slot, _varData, player)
    if isMirroringForm or player == nil or isPuppetPlayer(player) then
        return
    end
    if RegistryRef == nil or type(RegistryRef.GetByKey) ~= "function" then
        return
    end
    local def = RegistryRef.GetByKey(HourglassOfDuality.Key)
    if def == nil or def.itemId ~= collectibleId then
        return
    end
    local otherForm = getFlippedForm(player)
    if otherForm == nil then
        return
    end
    local hasAlready = false
    if type(otherForm.HasCollectible) == "function" then
        local okHas, res = pcall(otherForm.HasCollectible, otherForm, def.itemId)
        hasAlready = okHas and res == true
    end
    if not hasAlready and type(otherForm.AddCollectible) == "function" then
        isMirroringForm = true
        pcall(otherForm.AddCollectible, otherForm, def.itemId, 0, false)
        isMirroringForm = false
    end
end

local function onUseFlip(_, itemId, _rng, player)
    local flipId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_FLIP) or 711
    if itemId ~= flipId or not hasHourglass(player) then
        return nil
    end
    local slotKey = getSlotKey(player)
    local curForm = getFormKey(player)
    local otherForm = getFlippedForm(player)
    local okFlags, curFlags = pcall(function()
        return player.TearFlags
    end)
    local prevFlags = (okFlags and curFlags ~= nil) and cloneTearFlags(curFlags)
        or (formTearFlags[slotKey] and formTearFlags[slotKey][curForm])
        or nil

    local now = getFrameCount()
    pendingActiveFlip[slotKey] = { expireFrame = now + 15 }
    triggerFlipBurst(player, otherForm, slotKey, prevFlags, now)
    return nil
end

local function onPostFireTear(_, tear)
    if tear == nil then
        return
    end
    local utils = getUtils()
    local owner = utils.ResolveOwnerPlayer(tear.SpawnerEntity)
    if not hasHourglass(owner) then
        return
    end
    local slotKey = getSlotKey(owner)
    local inherit = flipInheritState[slotKey]
    if inherit == nil or inherit.flags == nil then
        return
    end
    if getFrameCount() <= (inherit.expireFrame or -1) then
        utils.AddTearFlag(tear, inherit.flags)
    else
        flipInheritState[slotKey] = nil
    end
end

local function onPostNpcDeath(_, npc)
    if npc == nil then
        return
    end
    local utils = getUtils()
    local nKey = utils.GetEntityKey(npc)
    if countedKillKeys[nKey] then
        return
    end
    if EntityFlag ~= nil and EntityFlag.FLAG_FRIENDLY ~= nil
        and type(npc.HasEntityFlags) == "function" and npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
        return
    end

    local isBoss = (type(npc.IsBoss) == "function" and npc:IsBoss() == true)
    local maxHp = isFinite(npc.MaxHitPoints) and npc.MaxHitPoints or 0
    local gain = isBoss and BOSS_CHARGE_GAIN or ((maxHp >= STRONG_ENEMY_HP) and STRONG_CHARGE_GAIN or 0)
    if gain <= 0 then
        return
    end

    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return
    end
    local num = game:GetNumPlayers()
    for i = 0, num - 1 do
        local p = game:GetPlayer(i)
        if hasHourglass(p) then
            local flipSlot = resolveFlipSlot(p)
            if flipSlot ~= nil then
                local needs = true
                if type(p.NeedsCharge) == "function" then
                    local okN, res = pcall(p.NeedsCharge, p, flipSlot)
                    needs = okN and res == true
                end
                if needs and type(p.AddActiveCharge) == "function" then
                    countedKillKeys[nKey] = true
                    pcall(p.AddActiveCharge, p, gain, flipSlot, true, false, false)
                    return
                end
            end
        end
    end
end

local function onPostPeffectUpdate(_, player)
    if not gameStarted or not hasHourglass(player) then
        return
    end

    local utils = getUtils()
    local now = getFrameCount()
    local slotKey = getSlotKey(player)
    local selfEntKey = utils.GetEntityKey(player)
    local curForm = getFormKey(player)
    local otherFormKey = getOtherFormKey(curForm)

    -- Track runtime TearFlags per form as value-cloned copies (never persisted to SaveManager JSON)
    local okFlags, tFlags = pcall(function()
        return player.TearFlags
    end)
    if okFlags and tFlags ~= nil then
        formTearFlags[slotKey] = formTearFlags[slotKey] or {}
        formTearFlags[slotKey][curForm] = cloneTearFlags(tFlags)
    end

    -- Apply active-Flip landing i-frames only when an active Flip is pending (ignore vanilla room-clear auto-flips).
    local prevForm = lastActiveForm[slotKey]
    if prevForm ~= nil and prevForm ~= curForm then
        local pending = pendingActiveFlip[slotKey]
        if pending ~= nil and now <= (pending.expireFrame or -1) then
            pendingActiveFlip[slotKey] = nil
            if type(player.SetMinDamageCooldown) == "function" then
                pcall(player.SetMinDamageCooldown, player, FLIP_IFRAMES)
            end
        end
    end
    lastActiveForm[slotKey] = curForm

    -- Expire Flip tear inheritance cleanly
    local inherit = flipInheritState[slotKey]
    if inherit ~= nil and now > (inherit.expireFrame or -1) then
        flipInheritState[slotKey] = nil
    end

    -- Non-recursive cache sync: only re-evaluate when snapshot is missing or inactive form raw stats changed
    if not inProjectionSync and CacheFlag ~= nil then
        local slotSnaps = rawSnapshots[slotKey]
        local selfSnap = slotSnaps and slotSnaps[curForm] or nil
        local peerSnap = lastProjectedPeer[selfEntKey]
        local otherRawDmg, otherRawTps = getInactiveRawStats(player, slotKey, otherFormKey)
        local needsEval = (selfSnap == nil or peerSnap == nil)
            or (math.abs(otherRawDmg - (peerSnap.otherDmg or -1)) > PROJECTION_EPS)
            or (math.abs(otherRawTps - (peerSnap.otherTps or -1)) > PROJECTION_EPS)
        if needsEval and type(player.AddCacheFlags) == "function" and type(player.EvaluateItems) == "function" then
            inProjectionSync = true
            player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
            player:EvaluateItems()
            inProjectionSync = false
        end
    end
end

local function onEvaluateCache(_, player, cacheFlag)
    if CacheFlag == nil or not hasHourglass(player) then
        return
    end
    if cacheFlag ~= CacheFlag.CACHE_DAMAGE and cacheFlag ~= CacheFlag.CACHE_FIREDELAY then
        return
    end

    local utils = getUtils()
    local slotKey = getSlotKey(player)
    local selfEntKey = utils.GetEntityKey(player)
    local selfFormKey = getFormKey(player)
    local otherFormKey = getOtherFormKey(selfFormKey)

    rawSnapshots[slotKey] = rawSnapshots[slotKey] or {}
    local selfSnap = rawSnapshots[slotKey][selfFormKey] or {}
    rawSnapshots[slotKey][selfFormKey] = selfSnap

    local applied = appliedBonus[selfEntKey] or { damage = 0, tps = 0 }
    appliedBonus[selfEntKey] = applied

    local peerSnap = lastProjectedPeer[selfEntKey] or {}
    lastProjectedPeer[selfEntKey] = peerSnap

    local rData = getOrInitRelicData(player)
    rData.formSnapshots[selfFormKey] = rData.formSnapshots[selfFormKey] or {}

    -- NEVER call otherForm:EvaluateItems() inside MC_EVALUATE_CACHE (zero cache ping-pong)
    if cacheFlag == CacheFlag.CACHE_DAMAGE then
        local selfRawDmg = math.max(0, isFinite(player.Damage) and player.Damage or 3.5)
        selfSnap.damage = selfRawDmg
        rData.formSnapshots[selfFormKey].damage = selfRawDmg

        local otherRawDmg = getInactiveRawStats(player, slotKey, otherFormKey)
        peerSnap.otherDmg = otherRawDmg
        local bonusDmg = otherRawDmg * PROJECTION_RATIO
        applied.damage = bonusDmg
        if bonusDmg > 0 then
            player.Damage = selfRawDmg + bonusDmg
        end
    elseif cacheFlag == CacheFlag.CACHE_FIREDELAY then
        local selfRawTps = delayToTps(player.MaxFireDelay)
        selfSnap.tps = selfRawTps
        rData.formSnapshots[selfFormKey].tps = selfRawTps

        local _, otherRawTps = getInactiveRawStats(player, slotKey, otherFormKey)
        peerSnap.otherTps = otherRawTps
        local bonusTps = otherRawTps * PROJECTION_RATIO
        if bonusTps > 0 then
            utils.AddFlatTears(player, bonusTps)
        end
        applied.tps = math.max(0, delayToTps(player.MaxFireDelay) - selfRawTps)
    end
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    mod:RemoveCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    mod:RemoveCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        mod:RemoveCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    mod:RemoveCallback(ModCallbacks.MC_USE_ITEM, onUseFlip)
    mod:RemoveCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    mod:RemoveCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    mod:RemoveCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    mod:RemoveCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

function HourglassOfDuality.Init(mod, ctx)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end

    modRef = mod
    CompatRef = ctx and ctx.Compat or nil
    RegistryRef = ctx and ctx.Registry or nil
    SaveManagerRef = ctx and ctx.SaveManager or nil
    UtilsRef = (ctx and ctx.Utils) or defaultUtils

    gameStarted = false
    resetSessionState(true)

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end

    local flipId = (CollectibleType ~= nil and CollectibleType.COLLECTIBLE_FLIP) or 711

    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    modRef:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onPreGameExit)
    modRef:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onPostNewRoom)
    if hasCallback("MC_POST_ADD_COLLECTIBLE") then
        modRef:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, onPostAddCollectible)
    end
    modRef:AddCallback(ModCallbacks.MC_USE_ITEM, onUseFlip, flipId)
    modRef:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, onPostFireTear)
    modRef:AddCallback(ModCallbacks.MC_POST_NPC_DEATH, onPostNpcDeath)
    modRef:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPostPeffectUpdate)
    modRef:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, onEvaluateCache)
end

return HourglassOfDuality
