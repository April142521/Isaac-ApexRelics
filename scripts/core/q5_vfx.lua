-- Q5 visual aura, altar rune base, starlight particles, HUD banner, SFX, and Giantbook awakening.

local Compat = require("scripts.core.compat")
local Registry = require("scripts.core.registry")
local SaveManager = require("scripts.core.save_manager")

local Q5Vfx = {}

local AURA_ANM2 = "gfx/effects/apex_q5_aura.anm2"
local ALTAR_ANM2 = "gfx/effects/apex_altar_base.anm2"
local AURA_IDLE_FRAME_COUNT = 12
local AURA_PARTICLE_FRAME_COUNT = 12
local ALTAR_IDLE_FRAME_COUNT = 16
local AWAKEN_BOOK = "ApexRelicAwaken"
local AWAKEN_SFX = "ApexRelicAwakenSfx"
local RENDER_WATER_REFLECT_FALLBACK = 5

local modRef = nil
local auraSprite = nil
local starSprite = nil
local altarSprite = nil
local registeredPrePickupRender = false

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

local function isEntityAlive(entity)
    if entity == nil then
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

local function isUnpaidAltarPickup(pickup)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return false
    end
    local data = getPickupData(pickup)
    if data then
        if data.ApexAltarPaid == true then
            return false
        end
        if data.ApexIsAltar == true then
            return true
        end
    end
    if pickup.InitSeed == nil then
        return false
    end
    local runState = SaveManager.GetRunState()
    local unpaidMap = type(runState) == "table" and runState.unpaidAltars or nil
    if type(unpaidMap) ~= "table" then
        return false
    end
    local entry = unpaidMap[tostring(pickup.InitSeed)]
    if type(entry) == "table" and pickup.SubType == entry.itemId then
        if data then
            data.ApexIsAltar = true
            data.ApexIsQ5 = true
            data.ApexOwnerSlotKey = entry.slotKey
            data.ApexOwnerRelicKey = entry.relicKey
            data.ApexRelicId = entry.itemId
            data.ApexAltarPaid = false
        end
        return true
    end
    return false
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

local function resetSprites()
    auraSprite = nil
    starSprite = nil
    altarSprite = nil
end

local function loadSprite(path, animName)
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local instance = Sprite()
        instance:Load(path, true)
        instance:Play(animName, true)
        return instance
    end)
    if ok then
        return spr
    end
    return nil
end

local function ensureAuraSprite()
    if auraSprite == nil then
        auraSprite = loadSprite(AURA_ANM2, "Idle")
    end
    return auraSprite
end

local function ensureStarSprite()
    if starSprite == nil then
        starSprite = loadSprite(AURA_ANM2, "Particle")
    end
    return starSprite
end

local function ensureAltarSprite()
    if altarSprite == nil then
        altarSprite = loadSprite(ALTAR_ANM2, "Idle")
    end
    return altarSprite
end

local function renderStarlightParticles(screenPos, seed, frame)
    local star = ensureStarSprite()
    if not star then
        return
    end
    local baseSeed = (type(seed) == "number" and seed or 1) % 360
    for i = 1, 4 do
        local cycle = (frame + i * 11 + baseSeed) % 36
        local t = cycle / 36.0
        local ox = math.sin((frame * 0.08) + i * 1.57 + baseSeed * 0.05) * (10 + (i % 2) * 5)
        local oy = -4 - t * 34
        local alpha = (t < 0.5) and (t * 2.0) or ((1.0 - t) * 2.0)
        local scale = 0.45 + 0.35 * alpha
        if star.Scale ~= nil then
            star.Scale = Vector(scale, scale)
        end
        if star.Color ~= nil then
            if i % 2 == 0 then
                star.Color = Color(1, 0.90, 0.45, alpha)
            else
                star.Color = Color(0.82, 0.58, 1, alpha)
            end
        end
        star:SetFrame("Particle", (frame + (i - 1) * 3) % AURA_PARTICLE_FRAME_COUNT)
        star:Render(Vector(screenPos.X + ox, screenPos.Y + oy))
    end
end

local function onPostGameStarted()
    -- Reset animation caches cleanly on fresh run starts.
    resetSprites()
end

local function onPrePickupRender(_, pickup, renderOffset)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return nil
    end
    if type(pickup.SubType) ~= "number" or pickup.SubType <= 0 then
        return nil
    end
    if not isEntityAlive(pickup) then
        return nil
    end
    local game = getGame()
    local room = (game and type(game.GetRoom) == "function") and game:GetRoom() or nil
    if isWaterReflectPass(room) then
        return nil
    end
    if not isUnpaidAltarPickup(pickup) then
        return nil
    end
    local screenPos = computeScreenPos(pickup.Position, renderOffset, room)
    if not screenPos then
        return nil
    end
    local altar = ensureAltarSprite()
    if altar then
        altar:SetFrame("Idle", getFrameCount() % ALTAR_IDLE_FRAME_COUNT)
        altar:Render(Vector(screenPos.X, screenPos.Y + 4))
    end
    return nil
end

local function onPostPickupRender(_, pickup, renderOffset)
    if not pickup or pickup.Variant ~= PickupVariant.PICKUP_COLLECTIBLE then
        return
    end
    if type(pickup.SubType) ~= "number" or pickup.SubType <= 0 then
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
    local unpaidAltar = isUnpaidAltarPickup(pickup)
    local data = getPickupData(pickup)
    local isQ5 = unpaidAltar or (data and data.ApexIsQ5 == true) or Registry.IsApexRelic(pickup.SubType)
    if not isQ5 then
        return
    end
    local screenPos = computeScreenPos(pickup.Position, renderOffset, room)
    if not screenPos then
        return
    end

    local frame = getFrameCount()

    if not registeredPrePickupRender and unpaidAltar then
        local altar = ensureAltarSprite()
        if altar then
            altar:SetFrame("Idle", frame % ALTAR_IDLE_FRAME_COUNT)
            altar:Render(Vector(screenPos.X, screenPos.Y + 4))
        end
    end

    local aura = ensureAuraSprite()
    if aura then
        aura.Rotation = (frame * 1.5) % 360
        local pulse = 0.94 + 0.08 * math.sin(frame * 0.1)
        if aura.Scale ~= nil then
            aura.Scale = Vector(pulse, pulse)
        end
        aura:SetFrame("Idle", frame % AURA_IDLE_FRAME_COUNT)
        aura:Render(Vector(screenPos.X, screenPos.Y - 18))
    end

    renderStarlightParticles(screenPos, pickup.InitSeed, frame)
end

local function unregisterCallbacks(mod)
    if not mod or type(mod.RemoveCallback) ~= "function" then
        return
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if registeredPrePickupRender and Compat.HasCallback("MC_PRE_PICKUP_RENDER") then
        mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, onPrePickupRender)
    end
    mod:RemoveCallback(ModCallbacks.MC_POST_PICKUP_RENDER, onPostPickupRender)
    registeredPrePickupRender = false
end

function Q5Vfx.Init(mod)
    if modRef ~= nil then
        unregisterCallbacks(modRef)
    end
    modRef = mod
    resetSprites()
    registeredPrePickupRender = false

    if not modRef or type(modRef.AddCallback) ~= "function" then
        return
    end
    modRef:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onPostGameStarted)
    if Compat.HasCallback("MC_PRE_PICKUP_RENDER") then
        registeredPrePickupRender = true
        modRef:AddCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, onPrePickupRender, PickupVariant.PICKUP_COLLECTIBLE)
    end
    modRef:AddCallback(ModCallbacks.MC_POST_PICKUP_RENDER, onPostPickupRender, PickupVariant.PICKUP_COLLECTIBLE)
end

function Q5Vfx.TriggerAwakening(player, relicDef)
    if type(relicDef) ~= "table" then
        return
    end

    if Isaac ~= nil and type(Isaac.GetSoundIdByName) == "function" and SFXManager ~= nil then
        local soundId = Isaac.GetSoundIdByName(AWAKEN_SFX)
        if type(soundId) == "number" and soundId > 0 then
            local okSfx, sfx = pcall(SFXManager)
            if okSfx and sfx and type(sfx.Play) == "function" then
                pcall(sfx.Play, sfx, soundId, 1.0, 0, false, 1.0)
            end
        end
    end

    local game = getGame()
    if game and type(game.GetHUD) == "function" then
        local okHud, hud = pcall(game.GetHUD, game)
        if okHud and hud and type(hud.ShowItemText) == "function" then
            pcall(hud.ShowItemText, hud, relicDef.nameEN or "Apex Relic", relicDef.subtitleEN or "", false)
        end
    end

    local cfg = SaveManager.GetConfig()
    if cfg and cfg.giantbookEnabled == true then
        Compat.ShowGiantbook(AWAKEN_BOOK, 3, player)
    end
end

return Q5Vfx
