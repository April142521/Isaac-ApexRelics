local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function setupBase()
    _G.EID = nil
    _G.ModConfigMenu = nil
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("ApexRelicsVfxEidMcmTest", 1)
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local PoolManager = loadFresh("scripts.core.pool_manager")
    PoolManager.Init(mod)
    local AltarManager = loadFresh("scripts.core.altar_manager")
    AltarManager.Init(mod)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, PoolManager, AltarManager
end

local function installMockEID(lang)
    local eid = {
        _icons = {},
        _collectibles = {},
        _modifiers = {},
        _lang = lang or "en_us",
        QualityToLocustDamageMultiplier = {
            [0] = 0.5,
            [1] = 0.75,
            [2] = 1,
            [3] = 1.5,
            [4] = 2,
        },
    }
    function eid:getLanguage()
        return self._lang
    end
    function eid:addIcon(shortcut, animName, animFrame, width, height, leftOffset, topOffset, spriteObj)
        self._icons[shortcut] = {
            shortcut = shortcut,
            animName = animName,
            animFrame = animFrame,
            width = width,
            height = height,
            leftOffset = leftOffset,
            topOffset = topOffset,
            sprite = spriteObj,
        }
    end
    function eid:addCollectible(id, desc, name, language)
        self._collectibles[language or "en_us"] = self._collectibles[language or "en_us"] or {}
        self._collectibles[language or "en_us"][id] = {
            id = id,
            desc = desc,
            name = name,
            lang = language or "en_us",
        }
    end
    function eid:addDescriptionModifier(key, condFn, modFn)
        self._modifiers[key] = {
            cond = condFn,
            mod = modFn,
        }
    end
    function eid:appendToDescription(descObj, text)
        descObj.Description = (descObj.Description or "") .. text
    end
    _G.EID = eid
    return eid
end

local function installMockMCM()
    local mcm = {
        OptionType = {
            TEXT = 0,
            SPACE = 1,
            BOOLEAN = 2,
            NUMBER = 3,
            KEYBIND_KEYBOARD = 4,
            KEYBIND_CONTROLLER = 5,
            SCROLL = 6,
        },
        _removedCategories = {},
        _settings = {},
    }
    function mcm.RemoveCategory(category)
        table.insert(mcm._removedCategories, category)
        mcm._settings[category] = nil
    end
    function mcm.AddSetting(category, subcategory, setting)
        local cat = mcm._settings[category] or {}
        mcm._settings[category] = cat
        table.insert(cat, {
            subcategory = subcategory,
            setting = setting,
        })
    end
    _G.ModConfigMenu = mcm
    return mcm
end

return {
    test_q5_vfx_awakening_plays_sfx_banner_and_giantbook_when_enabled = function()
        local mod, _, Registry, SaveManager = setupBase()
        local Q5Vfx = loadFresh("scripts.core.q5_vfx")
        Q5Vfx.Init(mod)

        SaveManager.GetConfig().giantbookEnabled = true
        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local genesis = Registry.GetByKey("isaac")
        Q5Vfx.TriggerAwakening(player, genesis)

        local expectedSfx = Isaac.GetSoundIdByName("ApexRelicAwakenSfx")
        assert(expectedSfx > 0, "Expected ApexRelicAwakenSfx ID from sounds.xml")
        local sfx = T.GetSfxPlayed()
        assert(#sfx == 1 and sfx[1].id == expectedSfx, "Expected awakening SFX to be played once")

        local expectedBook = Isaac.GetGiantBookIdByName("ApexRelicAwaken")
        assert(expectedBook > 0, "Expected ApexRelicAwaken giantbook ID")
        local overlays = T.GetOverlaysShown()
        assert(#overlays == 1 and overlays[1].id == expectedBook, "Expected Giantbook overlay to be shown")
        assert(overlays[1].player == player, "Expected player to be passed to Giantbook")

        local hudTexts = T.GetHudTexts()
        assert(#hudTexts == 1, "Expected HUD streak text to be shown")
        assert(hudTexts[1].title == genesis.nameEN, "Expected HUD title to match relic nameEN")
        assert(hudTexts[1].subtitle == genesis.subtitleEN, "Expected HUD subtitle to match relic subtitleEN")
    end,

    test_q5_vfx_awakening_skips_giantbook_when_disabled = function()
        local mod, _, Registry, SaveManager = setupBase()
        local Q5Vfx = loadFresh("scripts.core.q5_vfx")
        Q5Vfx.Init(mod)

        SaveManager.GetConfig().giantbookEnabled = false
        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local lantern = Registry.GetByKey("lost")
        Q5Vfx.TriggerAwakening(player, lantern)

        assert(#T.GetOverlaysShown() == 0, "Expected Giantbook to be skipped when giantbookEnabled == false")
        local expectedSfx = Isaac.GetSoundIdByName("ApexRelicAwakenSfx")
        assert(#T.GetSfxPlayed() == 1 and T.GetSfxPlayed()[1].id == expectedSfx, "Expected SFX to still play when Giantbook disabled")
        assert(#T.GetHudTexts() == 1 and T.GetHudTexts()[1].title == lantern.nameEN, "Expected HUD banner to still display")
    end,

    test_q5_vfx_render_caches_sprites_and_draws_aura_and_altar_base = function()
        local mod, _, Registry = setupBase()
        local Q5Vfx = loadFresh("scripts.core.q5_vfx")
        Q5Vfx.Init(mod)

        local genesis = Registry.GetByKey("isaac")
        local q5Pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesis.itemId, Vector(240, 220))
        q5Pedestal:GetData().ApexIsQ5 = true
        q5Pedestal:GetData().ApexIsAltar = true

        local normalPedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(160, 220))

        local createdSprites = {}
        local origSprite = _G.Sprite
        _G.Sprite = setmetatable({}, {
            __call = function()
                local s = origSprite()
                table.insert(createdSprites, s)
                return s
            end,
        })

        T.FireCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, normalPedestal, Vector(0, 0))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, normalPedestal, Vector(0, 0))
        assert(#createdSprites == 0, "Expected no sprite allocation for non-Q5 pedestal")

        -- MC_PRE_PICKUP_RENDER draws altar rune circle beneath the pedestal and returns nil
        local preRes = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, q5Pedestal, Vector(0, 0))
        assert(preRes == nil, "Expected MC_PRE_PICKUP_RENDER to return nil so vanilla pedestal draws on top")
        assert(#createdSprites == 1 and createdSprites[1]:GetFilename() == "gfx/effects/apex_altar_base.anm2",
            "Expected ONLY apex_altar_base.anm2 rendered during MC_PRE_PICKUP_RENDER")
        local altarSprite = createdSprites[1]
        assert(altarSprite._renderCount == 1, "Expected altar base rendered once in MC_PRE_PICKUP_RENDER")

        -- MC_POST_PICKUP_RENDER draws rotating aura and starlight particles on top without re-drawing altar base
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, q5Pedestal, Vector(0, 0))
        local countAfterFirst = #createdSprites
        assert(countAfterFirst >= 2 and countAfterFirst <= 3, "Expected cached aura/altar sprites to be allocated once")
        assert(altarSprite._renderCount == 1, "Expected altar base NOT re-rendered in MC_POST_PICKUP_RENDER")

        local renderedFirst = 0
        for _, s in ipairs(createdSprites) do
            renderedFirst = renderedFirst + (s._renderCount or 0)
        end
        assert(renderedFirst >= 3, "Expected aura, altar base, and starlight renders on altar Q5 pedestal")

        local hasAura = false
        local hasAltar = false
        for _, s in ipairs(createdSprites) do
            if s:GetFilename() == "gfx/effects/apex_q5_aura.anm2" then hasAura = true end
            if s:GetFilename() == "gfx/effects/apex_altar_base.anm2" then hasAltar = true end
        end
        assert(hasAura, "Expected apex_q5_aura.anm2 sprite")
        assert(hasAltar, "Expected apex_altar_base.anm2 sprite")

        T.AdvanceFrames(3)
        T.FireCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, q5Pedestal, Vector(0, 0))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, q5Pedestal, Vector(0, 0))
        assert(#createdSprites == countAfterFirst, "Expected Sprite instances to be reused across frames, never reallocated")
    end,

    test_q5_vfx_set_frame_indexes_full_anm2_timeline = function()
        local mod, _, Registry = setupBase()
        local Q5Vfx = loadFresh("scripts.core.q5_vfx")
        Q5Vfx.Init(mod)

        local genesis = Registry.GetByKey("isaac")
        local q5Pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesis.itemId, Vector(240, 220))
        q5Pedestal:GetData().ApexIsQ5 = true
        q5Pedestal:GetData().ApexIsAltar = true

        local recorded = {}
        local origSprite = _G.Sprite
        _G.Sprite = setmetatable({}, {
            __call = function()
                local s = origSprite()
                local origSetFrame = s.SetFrame
                function s:SetFrame(animOrFrame, maybeFrame)
                    origSetFrame(self, animOrFrame, maybeFrame)
                    local key = self:GetFilename() .. ":" .. tostring(animOrFrame)
                    recorded[key] = recorded[key] or {}
                    table.insert(recorded[key], maybeFrame)
                end
                return s
            end,
        })

        for step = 0, 15 do
            if step > 0 then
                T.AdvanceFrames(1)
            end
            T.FireCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, q5Pedestal, Vector(0, 0))
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, q5Pedestal, Vector(0, 0))
        end

        local function assertWindows(key, frameCount, bucketSize)
            local frames = recorded[key]
            assert(frames ~= nil and #frames > 0, "Expected SetFrame calls for " .. key)
            local buckets = {}
            for _, f in ipairs(frames) do
                assert(type(f) == "number" and f >= 0 and f < frameCount, "Out-of-range timeline frame " .. tostring(f) .. " for " .. key)
                buckets[math.floor(f / bucketSize)] = true
            end
            local expectedBuckets = math.floor(frameCount / bucketSize)
            for b = 0, expectedBuckets - 1 do
                assert(buckets[b] == true, "Missing timeline window " .. tostring(b * bucketSize) .. ".." .. tostring((b + 1) * bucketSize - 1) .. " for " .. key)
            end
        end

        assertWindows("gfx/effects/apex_altar_base.anm2:Idle", 16, 4)
        assertWindows("gfx/effects/apex_q5_aura.anm2:Idle", 12, 3)
        assertWindows("gfx/effects/apex_q5_aura.anm2:Particle", 12, 3)
    end,

    test_eid_noop_when_missing = function()
        local mod = setupBase()
        local EIDIntegration = loadFresh("scripts.core.eid_integration")
        EIDIntegration.Init(mod)
        assert(EID == nil, "Expected EID to remain nil")
    end,

    test_eid_registers_q5_icon_and_all_34_bilingual_descriptions = function()
        local mod, _, Registry = setupBase()
        local eid = installMockEID("zh_cn")
        local EIDIntegration = loadFresh("scripts.core.eid_integration")
        EIDIntegration.Init(mod)

        local q5Icon = eid._icons["Quality5"]
        assert(q5Icon ~= nil, "Expected Quality5 icon registration for EID title quality badge")
        assert(q5Icon.animName == "Idle", "Expected Idle animation")
        assert(q5Icon.animFrame == 0, "Expected frame 0")
        assert(q5Icon.width == 10 and q5Icon.height == 10, "Expected 10x10 icon size matching EID Quality0-4")
        assert(q5Icon.leftOffset == 0 and q5Icon.topOffset == 0, "Expected 0,0 offsets matching EID Quality0-4")
        assert(q5Icon.sprite ~= nil and q5Icon.sprite:GetFilename() == "gfx/ui/apex_q5_badge.anm2", "Expected badge sprite loaded")

        local icon = eid._icons["ApexQ5"]
        assert(icon ~= nil, "Expected ApexQ5 icon registration")
        assert(icon.width == 10 and icon.height == 10, "Expected 10x10 ApexQ5 icon size")
        assert(icon.leftOffset == 0 and icon.topOffset == 0, "Expected 0,0 ApexQ5 offsets")
        assert(icon.sprite ~= nil and icon.sprite:GetFilename() == "gfx/ui/apex_q5_badge.anm2", "Expected badge sprite loaded")

        assert(eid.QualityToLocustDamageMultiplier[5] == 2,
            "Expected QualityToLocustDamageMultiplier[5] populated for Rep+ Abyss safety")

        local all = Registry.GetAll()
        assert(#all == 34, "Expected 34 relics")
        local enMap = eid._collectibles["en_us"] or {}
        local cnMap = eid._collectibles["zh_cn"] or {}
        for _, def in ipairs(all) do
            assert(def.itemId > 0, "Expected resolved item ID for " .. def.key)
            local enEntry = enMap[def.itemId]
            local cnEntry = cnMap[def.itemId]
            assert(enEntry ~= nil and enEntry.name == def.nameEN, "Missing en_us entry for " .. def.key)
            assert(cnEntry ~= nil and cnEntry.name == def.nameCN, "Missing zh_cn entry for " .. def.key)
            assert(enEntry.desc:find("{{ApexQ5}}", 1, true) == nil, "Body en_us desc must NOT duplicate {{ApexQ5}} badge for " .. def.key)
            assert(cnEntry.desc:find("{{ApexQ5}}", 1, true) == nil, "Body zh_cn desc must NOT duplicate {{ApexQ5}} badge for " .. def.key)
            assert(#enEntry.desc > 20, "Expected substantive en_us description for " .. def.key)
            assert(#cnEntry.desc > 20, "Expected substantive zh_cn description for " .. def.key)
        end

        local q5Mod = eid._modifiers["ApexRelicsQuality5"]
        assert(q5Mod ~= nil, "Expected ApexRelicsQuality5 modifier")
        local genesis = Registry.GetByKey("isaac")
        local apexDescObj = {
            ObjType = EntityType.ENTITY_PICKUP,
            ObjVariant = PickupVariant.PICKUP_COLLECTIBLE,
            ObjSubType = genesis.itemId,
            Quality = 4,
            Description = "Base",
        }
        assert(q5Mod.cond(apexDescObj) == true, "ApexRelicsQuality5 must match Apex relics even when Entity is nil")
        q5Mod.mod(apexDescObj)
        assert(apexDescObj.Quality == 5, "ApexRelicsQuality5 must set descObj.Quality = 5")
        assert(q5Mod.cond({
            ObjType = EntityType.ENTITY_PICKUP,
            ObjVariant = PickupVariant.PICKUP_COLLECTIBLE,
            ObjSubType = CollectibleType.COLLECTIBLE_SAD_ONION,
            Quality = 3,
        }) == false, "ApexRelicsQuality5 must ignore non-Apex collectibles")

        assert(eid._modifiers["ApexRelicsAltarCost"] ~= nil, "Expected ApexRelicsAltarCost modifier")
    end,

    test_eid_altar_cost_line_covers_all_6_kinds_in_cn_and_en = function()
        local mod = setupBase()
        local EIDIntegration = loadFresh("scripts.core.eid_integration")
        EIDIntegration.Init(mod)

        local plans = {
            { kind = "passive" },
            { kind = "heart", hearts = 2 },
            { kind = "heart", hearts = 1 },
            { kind = "heart", hearts = 0 },
            { kind = "coins", coins = 30 },
            { kind = "coins_and_passive", coins = 17 },
            { kind = "coins_all", coins = 12 },
            { kind = "coins_all", coins = 0 },
            { kind = "free" },
        }

        for _, plan in ipairs(plans) do
            local en = EIDIntegration.GetAltarCostLine(plan, "en_us")
            local cn = EIDIntegration.GetAltarCostLine(plan, "zh_cn")
            assert(type(en) == "string" and #en > 0, "Expected non-empty EN line for " .. plan.kind)
            assert(type(cn) == "string" and #cn > 0, "Expected non-empty CN line for " .. plan.kind)
            assert(en ~= cn, "Expected localized EN vs CN strings for " .. plan.kind)
        end

        assert(EIDIntegration.GetAltarCostLine({ kind = "coins", coins = 30 }, "en_us"):find("30", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "coins", coins = 30 }, "zh_cn"):find("30", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "coins_and_passive", coins = 17 }, "en_us"):find("17", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "coins_all", coins = 12 }, "zh_cn"):find("12", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "passive" }, "en_us"):lower():find("passive", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "heart", hearts = 2 }, "zh_cn"):find("心", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "free" }, "en_us"):lower():find("free", 1, true) ~= nil)
        assert(EIDIntegration.GetAltarCostLine({ kind = "free" }, "zh_cn"):find("免费", 1, true) ~= nil)
    end,

    test_eid_altar_modifier_appends_cost_for_unpaid_altar_only = function()
        local mod, _, Registry, SaveManager = setupBase()
        local eid = installMockEID("zh_cn")
        local EIDIntegration = loadFresh("scripts.core.eid_integration")
        EIDIntegration.Init(mod)

        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SAD_ONION, { Name = "Sad Onion", Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_INNER_EYE, { Name = "Inner Eye", Type = ItemType.ITEM_PASSIVE })

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { hearts = 6, maxHearts = 6 })
        player:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION)
        player:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE)

        local slotKey = SaveManager.GetPlayerSlotKey(player)
        local genesis = Registry.GetByKey("isaac")
        local altar = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesis.itemId, Vector(240, 220))
        altar:GetData().ApexIsAltar = true
        altar:GetData().ApexOwnerSlotKey = slotKey
        altar:GetData().ApexOwnerRelicKey = genesis.key
        altar:GetData().ApexAltarPaid = false

        local modifier = eid._modifiers["ApexRelicsAltarCost"]
        local descObj = {
            ObjType = EntityType.ENTITY_PICKUP,
            ObjVariant = PickupVariant.PICKUP_COLLECTIBLE,
            ObjSubType = genesis.itemId,
            Entity = altar,
            Description = "{{ApexQ5}} Base description",
        }
        assert(modifier.cond(descObj) == true, "Expected modifier condition true for unpaid altar")
        modifier.mod(descObj)
        assert(descObj.Description:find("终焉祭坛", 1, true) ~= nil, "Expected Chinese altar cost label appended")
        assert(descObj.Description:find("1 件", 1, true) ~= nil or descObj.Description:find("1件", 1, true) ~= nil, "Expected passive sacrifice detail appended")

        altar:GetData().ApexAltarPaid = true
        assert(modifier.cond(descObj) == false, "Expected modifier condition false for paid altar")

        local normal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(160, 220))
        assert(modifier.cond({
            ObjType = EntityType.ENTITY_PICKUP,
            ObjVariant = PickupVariant.PICKUP_COLLECTIBLE,
            ObjSubType = CollectibleType.COLLECTIBLE_SAD_ONION,
            Entity = normal,
            Description = "Normal item",
        }) == false, "Expected modifier condition false for normal pedestal")
    end,

    test_mcm_noop_when_missing = function()
        local mod = setupBase()
        local MCMConfig = loadFresh("scripts.core.mcm_config")
        MCMConfig.Init(mod)
        assert(ModConfigMenu == nil, "Expected ModConfigMenu to remain nil")
    end,

    test_mcm_registers_3_settings_synced_with_save_manager = function()
        local mod, _, _, SaveManager = setupBase()
        local mcm = installMockMCM()
        local MCMConfig = loadFresh("scripts.core.mcm_config")
        MCMConfig.Init(mod)

        local saveCount = 0
        local origSave = SaveManager.Save
        SaveManager.Save = function()
            saveCount = saveCount + 1
            return origSave()
        end

        local entries = mcm._settings["Apex Relics"]
        assert(entries ~= nil and #entries == 3, "Expected exactly 3 settings in category 'Apex Relics'")

        local pity = entries[1].setting
        local rate = entries[2].setting
        local book = entries[3].setting

        assert(pity.Type == mcm.OptionType.BOOLEAN, "Expected Pity Altar BOOLEAN setting")
        assert(pity.CurrentSetting() == true, "Expected pityAltarEnabled default true")
        pity.OnChange(false)
        assert(SaveManager.GetConfig().pityAltarEnabled == false, "Expected pityAltarEnabled updated to false")
        assert(pity.CurrentSetting() == false, "Expected CurrentSetting synced")
        assert(saveCount == 1, "Expected SaveManager.Save called")

        assert(rate.Type == mcm.OptionType.NUMBER, "Expected Spawn Rate NUMBER setting")
        assert(rate.Minimum == 1 and rate.Maximum == 3, "Expected 1..3 preset range")
        assert(rate.CurrentSetting() == 2, "Expected default 'standard' preset -> 2")
        rate.OnChange(1)
        assert(SaveManager.GetConfig().spawnRatePreset == "low", "Expected preset 1 -> 'low'")
        assert(rate.Display():lower():find("low", 1, true) ~= nil, "Expected display label to mention Low")
        rate.OnChange(3)
        assert(SaveManager.GetConfig().spawnRatePreset == "high", "Expected preset 3 -> 'high'")
        assert(rate.Display():lower():find("high", 1, true) ~= nil, "Expected display label to mention High")
        rate.OnChange(2)
        assert(SaveManager.GetConfig().spawnRatePreset == "standard", "Expected preset 2 -> 'standard'")
        assert(saveCount == 4, "Expected SaveManager.Save called on each rate change")

        assert(book.Type == mcm.OptionType.BOOLEAN, "Expected Giantbook BOOLEAN setting")
        assert(book.CurrentSetting() == true, "Expected giantbookEnabled default true")
        book.OnChange(false)
        assert(SaveManager.GetConfig().giantbookEnabled == false, "Expected giantbookEnabled updated to false")
        assert(book.CurrentSetting() == false, "Expected CurrentSetting synced")
        assert(saveCount == 5, "Expected SaveManager.Save called on giantbook toggle")

        assert(mod:HasData() == true, "Expected persisted mod save envelope")
        SaveManager.Save = origSave
    end,

    test_scrolled_room_offset_water_reflect_skip_and_rehydrated_unpaid_altar_vfx_eid = function()
        local mod, _, Registry, SaveManager = setupBase()
        local eid = installMockEID("en_us")
        local Q5Vfx = loadFresh("scripts.core.q5_vfx")
        Q5Vfx.Init(mod)
        local EIDIntegration = loadFresh("scripts.core.eid_integration")
        EIDIntegration.Init(mod)

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { hearts = 6, maxHearts = 6 })
        local slotKey = SaveManager.GetPlayerSlotKey(player)
        local genesis = Registry.GetByKey("isaac")

        -- Spawn pedestal with wiped GetData, backed only by SaveManager.unpaidAltars
        local altar = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesis.itemId, Vector(240, 220), { seed = 6611 })
        SaveManager.GetRunState().unpaidAltars[tostring(altar.InitSeed)] = {
            slotKey = slotKey,
            relicKey = genesis.key,
            itemId = genesis.itemId,
        }
        altar._data = {}

        local spriteRenders = {}
        local origSprite = _G.Sprite
        _G.Sprite = setmetatable({}, {
            __call = function()
                local s = origSprite()
                local origRender = s.Render
                function s:Render(pos)
                    origRender(self, pos)
                    table.insert(spriteRenders, {
                        file = self:GetFilename(),
                        anim = self:GetAnimation(),
                        pos = Vector(pos.X, pos.Y),
                    })
                end
                return s
            end,
        })

        local textRenders = {}
        local origText = Isaac.RenderText
        Isaac.RenderText = function(str, x, y)
            table.insert(textRenders, { str = str, x = x, y = y })
        end

        -- Formula: WorldToScreen(240, 220) + renderOffset(30, 15) - scrollOffset(20, 10) = (250, 225)
        T.SetRenderScrollOffset(Vector(20, 10))
        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        local renderOffset = Vector(30, 15)

        local preRes = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, altar, renderOffset)
        assert(preRes == nil, "MC_PRE_PICKUP_RENDER must return nil")
        assert(#spriteRenders == 1 and spriteRenders[1].file == "gfx/effects/apex_altar_base.anm2",
            "Expected rehydrated altar base drawn in MC_PRE_PICKUP_RENDER")
        assert(math.abs(spriteRenders[1].pos.X - 250) < 1e-6 and math.abs(spriteRenders[1].pos.Y - 229) < 1e-6,
            "Expected altar base at (250, 229) = screenPos + (0, 4), got " .. tostring(spriteRenders[1].pos))

        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, altar, renderOffset)
        local auraFound = nil
        for _, r in ipairs(spriteRenders) do
            if r.file == "gfx/effects/apex_q5_aura.anm2" and r.anim == "Idle" then
                auraFound = r
            end
        end
        assert(auraFound ~= nil, "Expected aura drawn in MC_POST_PICKUP_RENDER")
        assert(math.abs(auraFound.pos.X - 250) < 1e-6 and math.abs(auraFound.pos.Y - 207) < 1e-6,
            "Expected aura at (250, 207) = screenPos + (0, -18), got " .. tostring(auraFound.pos))

        assert(#textRenders == 1 and textRenders[1].str == "1 Heart", "Expected AltarManager price text rendered")
        local expectedTextX = 250 - Isaac.GetTextWidth("1 Heart") * 0.5
        assert(math.abs(textRenders[1].x - expectedTextX) < 1e-6 and math.abs(textRenders[1].y - 237) < 1e-6,
            "Expected price text at scrolled screenPos + (0, 12)")

        -- EID altar modifier also rehydrates unpaid altar after GetData wipe
        altar._data = {}
        local modifier = eid._modifiers["ApexRelicsAltarCost"]
        local descObj = {
            ObjType = EntityType.ENTITY_PICKUP,
            ObjVariant = PickupVariant.PICKUP_COLLECTIBLE,
            ObjSubType = genesis.itemId,
            Entity = altar,
            Description = "{{ApexQ5}} Base",
        }
        assert(modifier.cond(descObj) == true, "EID modifier must detect GetData-wiped unpaid altar")
        modifier.mod(descObj)
        assert(descObj.Description:find("Apex Altar", 1, true) ~= nil, "EID modifier must append cost line after GetData wipe")

        -- RENDER_WATER_REFLECT (5) must skip ALL custom sprite and text renders
        local preCount = #spriteRenders
        local preTextCount = #textRenders
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        T.FireCallback(ModCallbacks.MC_PRE_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, altar, renderOffset)
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_RENDER, PickupVariant.PICKUP_COLLECTIBLE, altar, renderOffset)
        assert(#spriteRenders == preCount, "Q5Vfx must skip rendering during RENDER_WATER_REFLECT")
        assert(#textRenders == preTextCount, "AltarManager must skip price text during RENDER_WATER_REFLECT")

        Isaac.RenderText = origText
    end,
}
