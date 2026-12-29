-- Offline Lua 5.3 mock environment for The Binding of Isaac: Repentance / REPENTOGON.
-- Supports both "1.0.12e" (omitting v1.1.0+ callbacks) and "repentance_plus" profiles.

local MockIsaac = {}
_G.MockIsaac = MockIsaac

local function modRoot()
    return (_G.__APEX_MOD_ROOT or "."):gsub("\\", "/")
end

local function readFile(relPath)
    if type(_G.__APEX_READ_FILE) == "function" then
        return _G.__APEX_READ_FILE(relPath)
    end
    if io and io.open then
        local fullPath = modRoot() .. "/" .. relPath
        local fh = io.open(fullPath, "rb")
        if not fh then
            return nil
        end
        local content = fh:read("*a")
        fh:close()
        return content
    end
    return nil
end

local function unescapeXml(str)
    return (str
        :gsub("&quot;", '"')
        :gsub("&apos;", "'")
        :gsub("&lt;", "<")
        :gsub("&gt;", ">")
        :gsub("&amp;", "&"))
end

local function parseAttrs(attrText)
    local attrs = {}
    for key, val in attrText:gmatch('([%w_:%-]+)%s*=%s*"([^"]*)"') do
        attrs[key] = unescapeXml(val)
    end
    return attrs
end

local function parseItemsXml(startId)
    local byName = {}
    local byId = {}
    local content = readFile("content/items.xml")
    if not content then
        return byName, byId
    end
    local nextId = startId
    for tag, attrText in content:gmatch("<(passive)%s+(.-)/?>") do
        local attrs = parseAttrs(attrText)
        if attrs.name and attrs.name ~= "" then
            local id = nextId
            nextId = nextId + 1
            local tagSet = {}
            local tagMask = 0
            for t in (attrs.tags or ""):gmatch("%S+") do
                tagSet[t] = true
                if t == "quest" then
                    tagMask = tagMask | (1 << 15)
                end
            end
            local cfg = {
                ID = id,
                Type = 1, -- ITEM_PASSIVE
                Name = attrs.name,
                Description = attrs.description or "",
                GfxFileName = attrs.gfx or "",
                Quality = tonumber(attrs.quality) or 0,
                Tags = tagMask,
                TagSet = tagSet,
                CacheFlags = attrs.cache == "all" and 0xFFFF or 0,
                HasTags = function(self, mask)
                    return (self.Tags & mask) == mask
                end,
                IsCollectible = function()
                    return true
                end,
                _kind = tag,
            }
            byName[attrs.name] = id
            byId[id] = cfg
        end
    end
    return byName, byId
end

local function parseGiantBookXml(startId)
    local byName = {}
    local content = readFile("content/giantbook.xml")
    if not content then
        return byName
    end
    local nextId = startId
    for attrText in content:gmatch("<entry%s+(.-)/?>") do
        local attrs = parseAttrs(attrText)
        if attrs.name and attrs.name ~= "" then
            byName[attrs.name] = nextId
            nextId = nextId + 1
        end
    end
    return byName
end

local function parseSoundsXml(startId)
    local byName = {}
    local content = readFile("content/sounds.xml")
    if not content then
        return byName
    end
    local nextId = startId
    for attrText in content:gmatch("<sound%s+(.-)>") do
        local attrs = parseAttrs(attrText)
        if attrs.name and attrs.name ~= "" then
            byName[attrs.name] = nextId
            nextId = nextId + 1
        end
    end
    return byName
end

local function makeVectorClass()
    local VectorMT = {}
    VectorMT.__index = VectorMT

    local function newVec(x, y)
        return setmetatable({ X = x or 0, Y = y or 0 }, VectorMT)
    end

    function VectorMT:Length()
        return math.sqrt(self.X * self.X + self.Y * self.Y)
    end

    function VectorMT:LengthSquared()
        return self.X * self.X + self.Y * self.Y
    end

    function VectorMT:Normalized()
        local len = self:Length()
        if len == 0 then
            return newVec(0, 0)
        end
        return newVec(self.X / len, self.Y / len)
    end

    function VectorMT:Resize(length)
        local n = self:Normalized()
        self.X = n.X * length
        self.Y = n.Y * length
    end

    function VectorMT:Resized(length)
        local n = self:Normalized()
        return newVec(n.X * length, n.Y * length)
    end

    function VectorMT:Rotated(angleDegrees)
        local rad = math.rad(angleDegrees)
        local c, s = math.cos(rad), math.sin(rad)
        return newVec(self.X * c - self.Y * s, self.X * s + self.Y * c)
    end

    function VectorMT:Distance(other)
        local dx = self.X - other.X
        local dy = self.Y - other.Y
        return math.sqrt(dx * dx + dy * dy)
    end

    function VectorMT:DistanceSquared(other)
        local dx = self.X - other.X
        local dy = self.Y - other.Y
        return dx * dx + dy * dy
    end

    function VectorMT:Dot(other)
        return self.X * other.X + self.Y * other.Y
    end

    function VectorMT:Clamped(minX, minY, maxX, maxY)
        return newVec(
            math.max(minX, math.min(maxX, self.X)),
            math.max(minY, math.min(maxY, self.Y))
        )
    end

    function VectorMT.__add(a, b)
        return newVec(a.X + b.X, a.Y + b.Y)
    end

    function VectorMT.__sub(a, b)
        return newVec(a.X - b.X, a.Y - b.Y)
    end

    function VectorMT.__mul(a, b)
        if type(a) == "number" then
            return newVec(a * b.X, a * b.Y)
        elseif type(b) == "number" then
            return newVec(a.X * b, a.Y * b)
        end
        return newVec(a.X * b.X, a.Y * b.Y)
    end

    function VectorMT.__div(a, b)
        if type(b) == "number" then
            return newVec(a.X / b, a.Y / b)
        end
        return newVec(a.X / b.X, a.Y / b.Y)
    end

    function VectorMT.__unm(a)
        return newVec(-a.X, -a.Y)
    end

    function VectorMT.__eq(a, b)
        return a.X == b.X and a.Y == b.Y
    end

    function VectorMT.__tostring(a)
        return string.format("Vector(%g, %g)", a.X, a.Y)
    end

    return setmetatable({
        Zero = newVec(0, 0),
        One = newVec(1, 1),
        FromAngle = function(deg)
            local rad = math.rad(deg)
            return newVec(math.cos(rad), math.sin(rad))
        end,
    }, {
        __call = function(_, x, y)
            return newVec(x, y)
        end,
    })
end

local function makeColorClass()
    local ColorMT = {}
    ColorMT.__index = ColorMT

    local function newColor(r, g, b, a, ro, go, bo)
        return setmetatable({
            R = r ~= nil and r or 1,
            G = g ~= nil and g or 1,
            B = b ~= nil and b or 1,
            A = a ~= nil and a or 1,
            RO = ro or 0,
            GO = go or 0,
            BO = bo or 0,
        }, ColorMT)
    end

    function ColorMT:SetColorize(r, g, b, a)
        self._colorize = { r, g, b, a }
    end

    function ColorMT:SetTint(r, g, b, a)
        self.R, self.G, self.B, self.A = r, g, b, a
    end

    function ColorMT:SetOffset(r, g, b)
        self.RO, self.GO, self.BO = r, g, b
    end

    local function lerp(a, b, t)
        return a + (b - a) * t
    end

    return setmetatable({
        Default = newColor(1, 1, 1, 1, 0, 0, 0),
        Lerp = function(a, b, t)
            return newColor(
                lerp(a.R, b.R, t),
                lerp(a.G, b.G, t),
                lerp(a.B, b.B, t),
                lerp(a.A, b.A, t),
                lerp(a.RO, b.RO, t),
                lerp(a.GO, b.GO, t),
                lerp(a.BO, b.BO, t)
            )
        end,
    }, {
        __call = function(_, r, g, b, a, ro, go, bo)
            return newColor(r, g, b, a, ro, go, bo)
        end,
    })
end

local function makeSpriteClass(VectorCtor, ColorCtor)
    local SpriteMT = {}
    SpriteMT.__index = SpriteMT

    function SpriteMT:Load(filename, loadGfx)
        self._filename = filename
        self._gfxLoaded = loadGfx ~= false
    end

    function SpriteMT:LoadGraphics()
        self._gfxLoaded = true
    end

    function SpriteMT:Play(anim, force)
        if force or self._anim ~= anim then
            self._anim = anim
            self._frame = 0
            self._playing = true
            self._finished = false
        end
    end

    function SpriteMT:PlayRandom()
        self._playing = true
    end

    function SpriteMT:SetFrame(animOrFrame, maybeFrame)
        if type(animOrFrame) == "string" then
            self._anim = animOrFrame
            self._frame = maybeFrame or 0
        else
            self._frame = animOrFrame or 0
        end
    end

    function SpriteMT:Update()
        if self._playing then
            self._frame = self._frame + 1
        end
    end

    function SpriteMT:Render(pos)
        self._lastRenderPos = pos
        self._renderCount = (self._renderCount or 0) + 1
    end

    function SpriteMT:RenderLayer(layer, pos)
        self._lastRenderLayer = layer
        self._lastRenderPos = pos
        self._renderCount = (self._renderCount or 0) + 1
    end

    function SpriteMT:IsFinished(anim)
        return self._finished and (anim == nil or anim == self._anim)
    end

    function SpriteMT:IsPlaying(anim)
        return self._playing and (anim == nil or anim == self._anim)
    end

    function SpriteMT:GetAnimation()
        return self._anim or ""
    end

    function SpriteMT:GetFrame()
        return self._frame or 0
    end

    function SpriteMT:GetFilename()
        return self._filename or ""
    end

    return setmetatable({}, {
        __call = function()
            return setmetatable({
                Color = ColorCtor(1, 1, 1, 1),
                Scale = VectorCtor(1, 1),
                Offset = VectorCtor(0, 0),
                Rotation = 0,
                PlaybackSpeed = 1,
                FlipX = false,
                FlipY = false,
                _frame = 0,
                _playing = false,
                _finished = false,
                _renderCount = 0,
            }, SpriteMT)
        end,
    })
end

local function makeRngClass()
    local RngMT = {}
    RngMT.__index = RngMT

    function RngMT:SetSeed(seed, shiftIdx)
        self._seed = (tonumber(seed) or 1) & 0x7FFFFFFF
        if self._seed == 0 then
            self._seed = 1
        end
        self._shiftIdx = shiftIdx or 35
    end

    function RngMT:GetSeed()
        return self._seed
    end

    function RngMT:GetShiftIdx()
        return self._shiftIdx
    end

    function RngMT:Next()
        -- Deterministic 31-bit non-negative LCG (safe under fengari 32-bit signed ints and Lua 5.3 64-bit ints).
        self._seed = ((self._seed * 1664525) + 1013904223) & 0x7FFFFFFF
        return self._seed
    end

    function RngMT:RandomInt(max)
        if max <= 0 then
            return 0
        end
        return self:Next() % max
    end

    function RngMT:RandomFloat()
        return self:Next() / 2147483648.0
    end

    return setmetatable({}, {
        __call = function()
            local r = setmetatable({}, RngMT)
            r:SetSeed(1, 35)
            return r
        end,
    })
end

local function makeEntityRefClass()
    return setmetatable({}, {
        __call = function(_, entity)
            return { Entity = entity, _isEntityRef = true }
        end,
    })
end

local function makeBitSet128Class()
    local BitSetMT = {}
    BitSetMT.__index = BitSetMT

    local function toParts(v)
        if type(v) == "table" and v._isBitSet128 then
            return v.l or 0, v.h or 0
        elseif type(v) == "number" then
            return v, 0
        end
        return 0, 0
    end

    local function newBitSet(l, h)
        return setmetatable({ l = l or 0, h = h or 0, _isBitSet128 = true }, BitSetMT)
    end

    function BitSetMT.__bor(a, b)
        local al, ah = toParts(a)
        local bl, bh = toParts(b)
        return newBitSet(al | bl, ah | bh)
    end

    function BitSetMT.__band(a, b)
        local al, ah = toParts(a)
        local bl, bh = toParts(b)
        return newBitSet(al & bl, ah & bh)
    end

    function BitSetMT.__bnot(a)
        local al, ah = toParts(a)
        return newBitSet(~al, ~ah)
    end

    function BitSetMT.__eq(a, b)
        local al, ah = toParts(a)
        local bl, bh = toParts(b)
        return al == bl and ah == bh
    end

    return setmetatable({}, {
        __call = function(_, l, h)
            return newBitSet(l, h)
        end,
    })
end

local function installEnums(profile)
    local callbacks = {
        MC_NPC_UPDATE = 0,
        MC_POST_UPDATE = 1,
        MC_POST_RENDER = 2,
        MC_USE_ITEM = 3,
        MC_POST_PEFFECT_UPDATE = 4,
        MC_USE_CARD = 5,
        MC_FAMILIAR_UPDATE = 6,
        MC_FAMILIAR_INIT = 7,
        MC_EVALUATE_CACHE = 8,
        MC_POST_PLAYER_INIT = 9,
        MC_USE_PILL = 10,
        MC_ENTITY_TAKE_DMG = 11,
        MC_POST_CURSE_EVAL = 12,
        MC_INPUT_ACTION = 13,
        MC_POST_GAME_STARTED = 15,
        MC_POST_GAME_END = 16,
        MC_PRE_GAME_EXIT = 17,
        MC_POST_NEW_LEVEL = 18,
        MC_POST_NEW_ROOM = 19,
        MC_GET_CARD = 20,
        MC_GET_SHADER_PARAMS = 21,
        MC_EXECUTE_CMD = 22,
        MC_PRE_USE_ITEM = 23,
        MC_PRE_ENTITY_SPAWN = 24,
        MC_POST_FAMILIAR_RENDER = 25,
        MC_PRE_FAMILIAR_COLLISION = 26,
        MC_POST_NPC_INIT = 27,
        MC_POST_NPC_RENDER = 28,
        MC_POST_NPC_DEATH = 29,
        MC_PRE_NPC_COLLISION = 30,
        MC_POST_PLAYER_UPDATE = 31,
        MC_POST_PLAYER_RENDER = 32,
        MC_PRE_PLAYER_COLLISION = 33,
        MC_POST_PICKUP_INIT = 34,
        MC_POST_PICKUP_UPDATE = 35,
        MC_POST_PICKUP_RENDER = 36,
        MC_POST_PICKUP_SELECTION = 37,
        MC_PRE_PICKUP_COLLISION = 38,
        MC_POST_TEAR_INIT = 39,
        MC_POST_TEAR_UPDATE = 40,
        MC_POST_TEAR_RENDER = 41,
        MC_PRE_TEAR_COLLISION = 42,
        MC_POST_PROJECTILE_INIT = 43,
        MC_POST_PROJECTILE_UPDATE = 44,
        MC_PRE_PROJECTILE_COLLISION = 46,
        MC_POST_LASER_INIT = 47,
        MC_POST_LASER_UPDATE = 48,
        MC_POST_KNIFE_INIT = 50,
        MC_POST_KNIFE_UPDATE = 51,
        MC_PRE_KNIFE_COLLISION = 53,
        MC_POST_BOMB_INIT = 57,
        MC_POST_BOMB_UPDATE = 58,
        MC_POST_FIRE_TEAR = 61,
        MC_PRE_GET_COLLECTIBLE = 62,
        MC_POST_GET_COLLECTIBLE = 63,
        MC_PRE_ROOM_ENTITY_SPAWN = 71,
        MC_PRE_SPAWN_CLEAN_AWARD = 70,
        MC_POST_ENTITY_KILL = 68,
        MC_POST_ENTITY_REMOVE = 67,
        MC_POST_EFFECT_INIT = 54,
        MC_POST_EFFECT_UPDATE = 55,
        MC_POST_EFFECT_RENDER = 56,
        MC_PRE_NPC_UPDATE = 69,
        -- REPENTOGON 1.0.12e callbacks
        MC_PRE_PICKUP_RENDER = 1083,
        MC_PRE_ADD_COLLECTIBLE = 1004,
        MC_POST_ADD_COLLECTIBLE = 1005,
        MC_POST_ENTITY_TAKE_DMG = 1006,
        MC_PRE_PLAYER_TAKE_DMG = 1008,
        MC_POST_PLAYER_ADD_HEARTS = 1010,
        MC_POST_PLAYER_REVIVE = 1012,
        MC_PRE_PICKUP_MORPH = 1213,
        MC_POST_TRIGGER_COLLECTIBLE_REMOVED = 1020,
        MC_PRE_TRIGGER_PLAYER_DEATH = 1022,
        MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS = 1025,
        MC_PRE_CHANGE_ROOM = 1061,
        MC_POST_TEAR_DEATH = 1033,
        MC_PRE_ENTITY_THROW = 1040,
        MC_POST_ENTITY_THROW = 1041,
        MC_PRE_ROOM_EXIT = 1043,
        MC_PRE_ITEM_OVERLAY_SHOW = 1076,
        MC_PRE_GLOWING_HOURGLASS_LOAD = 1050,
        MC_POST_GLOWING_HOURGLASS_LOAD = 1051,
        MC_POST_GLOWING_HOURGLASS_SAVE = 1052,
        -- Real REPENTOGON 1.0.12e ID is 1051; remapped in mock to avoid collision with MC_POST_GLOWING_HOURGLASS_LOAD.
        MC_TRIGGER_PLAYER_DEATH_POST_CHECK_REVIVES = 1053,
        MC_PRE_USE_CARD = 1060,
        MC_POST_PICKUP_SHOP_PURCHASE = 1062,
        MC_PRE_USE_PILL = 1065,
        MC_GET_SHOP_ITEM_PRICE = 1066,
        MC_PRE_PLAYER_TRIGGER_ROOM_CLEAR = 1069,
        MC_PRE_PLAYER_ADD_COSTUME = 1070,
        MC_PRE_PLAYER_APPLY_INNATE_COLLECTIBLE_NUM = 1092,
        -- Real REPENTOGON 1.0.12e ID is 1101; remapped in mock to avoid collision with Rep+ MC_TRY_ADD_TO_BAG_OF_CRAFTING.
        MC_POST_GRID_ENTITY_SPAWN = 1104,
        MC_POST_SLOT_UPDATE = 1122,
        MC_POST_DEVIL_CALCULATE = 1133,
        MC_PRE_LASER_UPDATE = 1167,
        MC_PLAYER_GRID_COLLISION = 1172,
        MC_EVALUATE_FAMILIAR_MULTIPLIER = 1225,
        MC_POST_PLAYER_COLLISION = 1231,
        MC_POST_FAMILIAR_COLLISION = 1235,
        MC_POST_PICKUP_COLLISION = 1239,
        MC_POST_NPC_COLLISION = 1247,
        MC_POST_LASER_COLLISION = 1249,
        MC_PICKUP_GET_COIN_VALUE = 1250,
        MC_POST_PLAYER_GET_MULTI_SHOT_PARAMS = 1251,
        MC_POST_FAMILIAR_FIRE_PROJECTILE = 1252,
        MC_POST_FIRE_BONE_CLUB = 1254,
        MC_POST_FIRE_BRIMSTONE = 1255,
        MC_PRE_PICKUP_VOIDED = 1265,
        MC_PRE_PICKUP_VOIDED_ABYSS = 1266,
        MC_POST_GRID_ENTITY_POOP_UPDATE = 1413,
        MC_PRE_PLAYER_REVIVE = 1481,
    }

    if profile == "repentance_plus" then
        -- REPENTOGON v1.1.0+ / Repentance+ callbacks
        callbacks.MC_POST_BRIMSTONE_SNEEZE = 1037
        callbacks.MC_TRY_ADD_TO_BAG_OF_CRAFTING = 1101
        callbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING = 1102
        callbacks.MC_EVALUATE_MULTI_SHOT_PARAMS = 1103
    end

    _G.ModCallbacks = callbacks

    _G.PlayerType = {
        PLAYER_POSSESSOR = -1,
        PLAYER_ISAAC = 0,
        PLAYER_MAGDALENE = 1,
        PLAYER_CAIN = 2,
        PLAYER_JUDAS = 3,
        PLAYER_BLUEBABY = 4,
        PLAYER_EVE = 5,
        PLAYER_SAMSON = 6,
        PLAYER_AZAZEL = 7,
        PLAYER_LAZARUS = 8,
        PLAYER_EDEN = 9,
        PLAYER_THELOST = 10,
        PLAYER_LAZARUS2 = 11,
        PLAYER_BLACKJUDAS = 12,
        PLAYER_LILITH = 13,
        PLAYER_KEEPER = 14,
        PLAYER_APOLLYON = 15,
        PLAYER_THEFORGOTTEN = 16,
        PLAYER_THESOUL = 17,
        PLAYER_BETHANY = 18,
        PLAYER_JACOB = 19,
        PLAYER_ESAU = 20,
        PLAYER_ISAAC_B = 21,
        PLAYER_MAGDALENE_B = 22,
        PLAYER_CAIN_B = 23,
        PLAYER_JUDAS_B = 24,
        PLAYER_BLUEBABY_B = 25,
        PLAYER_EVE_B = 26,
        PLAYER_SAMSON_B = 27,
        PLAYER_AZAZEL_B = 28,
        PLAYER_LAZARUS_B = 29,
        PLAYER_EDEN_B = 30,
        PLAYER_THELOST_B = 31,
        PLAYER_LILITH_B = 32,
        PLAYER_KEEPER_B = 33,
        PLAYER_APOLLYON_B = 34,
        PLAYER_THEFORGOTTEN_B = 35,
        PLAYER_BETHANY_B = 36,
        PLAYER_JACOB_B = 37,
        PLAYER_LAZARUS2_B = 38,
        PLAYER_JACOB2_B = 39,
        PLAYER_THESOUL_B = 40,
    }

    _G.ItemPoolType = {
        POOL_NULL = -1,
        POOL_TREASURE = 0,
        POOL_SHOP = 1,
        POOL_BOSS = 2,
        POOL_DEVIL = 3,
        POOL_ANGEL = 4,
        POOL_SECRET = 5,
        POOL_LIBRARY = 6,
        POOL_SHELL_GAME = 7,
        POOL_GOLDEN_CHEST = 8,
        POOL_RED_CHEST = 9,
        POOL_BEGGAR = 10,
        POOL_DEMON_BEGGAR = 11,
        POOL_CURSE = 12,
        POOL_KEY_MASTER = 13,
        POOL_BATTERY_BUM = 14,
        POOL_MOMS_CHEST = 15,
        POOL_GREED_TREASURE = 16,
        POOL_GREED_BOSS = 17,
        POOL_GREED_SHOP = 18,
        POOL_GREED_DEVIL = 19,
        POOL_GREED_ANGEL = 20,
        POOL_GREED_CURSE = 21,
        POOL_GREED_SECRET = 22,
        POOL_CRANE_GAME = 23,
        POOL_ULTRA_SECRET = 24,
        POOL_BOMB_BUM = 25,
        POOL_PLANETARIUM = 26,
        POOL_OLD_CHEST = 27,
        POOL_BABY_SHOP = 28,
        POOL_WOODEN_CHEST = 29,
        POOL_ROTTEN_BEGGAR = 30,
    }

    _G.CollectibleType = {
        COLLECTIBLE_NULL = 0,
        COLLECTIBLE_SAD_ONION = 1,
        COLLECTIBLE_INNER_EYE = 2,
        COLLECTIBLE_SPOON_BENDER = 3,
        COLLECTIBLE_MAGIC_MUSHROOM = 12,
        COLLECTIBLE_BREAKFAST = 25,
        COLLECTIBLE_BOOK_OF_BELIAL = 34,
        COLLECTIBLE_TAMMYS_HEAD = 38,
        COLLECTIBLE_YUM_HEART = 45,
        COLLECTIBLE_SHOOP_DA_WHOOP = 49,
        COLLECTIBLE_CHARM_VAMPIRE = 62,
        COLLECTIBLE_BOOK_OF_REVELATIONS = 78,
        COLLECTIBLE_SPIDER_BITE = 89,
        COLLECTIBLE_COMMON_COLD = 103,
        COLLECTIBLE_D6 = 105,
        COLLECTIBLE_MOMS_CONTACTS = 110,
        COLLECTIBLE_BRIMSTONE = 118,
        COLLECTIBLE_RAZOR_BLADE = 126,
        COLLECTIBLE_PRAYER_CARD = 146,
        COLLECTIBLE_TOUGH_LOVE = 150,
        COLLECTIBLE_BLOODY_LUST = 157,
        COLLECTIBLE_CRACK_THE_SKY = 160,
        COLLECTIBLE_POLYPHEMUS = 169,
        COLLECTIBLE_SACRED_HEART = 182,
        COLLECTIBLE_MOMS_EYESHADOW = 200,
        COLLECTIBLE_IRON_BAR = 201,
        COLLECTIBLE_MOMS_PERFUME = 228,
        COLLECTIBLE_FIRE_MIND = 257,
        COLLECTIBLE_DARK_MATTER = 259,
        COLLECTIBLE_D100 = 283,
        COLLECTIBLE_D4 = 284,
        COLLECTIBLE_THE_JAR = 290,
        COLLECTIBLE_HOLY_MANTLE = 313,
        COLLECTIBLE_GODHEAD = 331,
        COLLECTIBLE_POLAROID = 327,
        COLLECTIBLE_NEGATIVE = 328,
        COLLECTIBLE_KEY_PIECE_1 = 238,
        COLLECTIBLE_KEY_PIECE_2 = 239,
        COLLECTIBLE_HOLY_LIGHT = 374,
        COLLECTIBLE_EXPLOSIVO = 401,
        COLLECTIBLE_HEAD_OF_THE_KEEPER = 429,
        COLLECTIBLE_APPLE = 443,
        COLLECTIBLE_GHOST_PEPPER = 495,
        COLLECTIBLE_BROKEN_SHOVEL_1 = 550,
        COLLECTIBLE_BROKEN_SHOVEL_2 = 551,
        COLLECTIBLE_OCULAR_RIFT = 606,
        COLLECTIBLE_KNIFE_PIECE_1 = 626,
        COLLECTIBLE_KNIFE_PIECE_2 = 627,
        COLLECTIBLE_DOGMA = 633,
        COLLECTIBLE_KNOCKOUT_DROPS = 637,
        COLLECTIBLE_DADS_NOTE = 668,
        COLLECTIBLE_BOX_OF_FRIENDS = 357,
        COLLECTIBLE_INCUBUS = 360,
        COLLECTIBLE_CHAOS = 402,
        COLLECTIBLE_DEEP_POCKETS = 416,
        COLLECTIBLE_GLOWING_HOUR_GLASS = 422,
        COLLECTIBLE_PLAN_C = 475,
        COLLECTIBLE_VOID = 477,
        COLLECTIBLE_CLICKER = 482,
        COLLECTIBLE_METRONOME = 488,
        COLLECTIBLE_BLACK_HOLE = 512,
        COLLECTIBLE_DAMOCLES = 577,
        COLLECTIBLE_BOOK_OF_VIRTUES = 584,
        COLLECTIBLE_ETERNAL_D6 = 609,
        COLLECTIBLE_BIRTHRIGHT = 619,
        COLLECTIBLE_GENESIS = 622,
        COLLECTIBLE_DEATH_CERTIFICATE = 628,
        COLLECTIBLE_R_KEY = 636,
        COLLECTIBLE_C_SECTION = 678,
        COLLECTIBLE_BERSERK = 704,
        COLLECTIBLE_DARK_ARTS = 705,
        COLLECTIBLE_ABYSS = 706,
        COLLECTIBLE_BAG_OF_CRAFTING = 710,
        COLLECTIBLE_FLIP = 711,
        COLLECTIBLE_LEMEGETON = 712,
        COLLECTIBLE_SUMPTORIUM = 713,
        COLLECTIBLE_ANIMA_SOLA = 722,
        COLLECTIBLE_SPINDOWN_DICE = 723,
        COLLECTIBLE_HEMOPTYSIS = 726,
        NUM_COLLECTIBLES = 733,
    }

    _G.PickupVariant = {
        PICKUP_NULL = 0,
        PICKUP_HEART = 10,
        PICKUP_COIN = 20,
        PICKUP_KEY = 30,
        PICKUP_BOMB = 40,
        PICKUP_POOP = 42,
        PICKUP_CHEST = 50,
        PICKUP_BOMBCHEST = 51,
        PICKUP_SPIKEDCHEST = 52,
        PICKUP_ETERNALCHEST = 53,
        PICKUP_MIMICCHEST = 54,
        PICKUP_OLDCHEST = 55,
        PICKUP_WOODENCHEST = 56,
        PICKUP_MEGACHEST = 57,
        PICKUP_HAUNTEDCHEST = 58,
        PICKUP_LOCKEDCHEST = 60,
        PICKUP_GRAB_BAG = 69,
        PICKUP_PILL = 70,
        PICKUP_LIL_BATTERY = 90,
        PICKUP_COLLECTIBLE = 100,
        PICKUP_BROKEN_SHOVEL = 110,
        PICKUP_SHOPITEM = 150,
        PICKUP_TAROTCARD = 300,
        PICKUP_BIGCHEST = 340,
        PICKUP_TRINKET = 350,
        PICKUP_REDCHEST = 360,
        PICKUP_TROPHY = 370,
        PICKUP_BED = 380,
        PICKUP_MOMSCHEST = 390,
    }

    _G.EntityType = {
        ENTITY_NULL = 0,
        ENTITY_PLAYER = 1,
        ENTITY_TEAR = 2,
        ENTITY_FAMILIAR = 3,
        ENTITY_BOMBDROP = 4,
        ENTITY_PICKUP = 5,
        ENTITY_SLOT = 6,
        ENTITY_LASER = 7,
        ENTITY_KNIFE = 8,
        ENTITY_PROJECTILE = 9,
        ENTITY_GAPER = 10,
        ENTITY_FLY = 13,
        ENTITY_CLOTTY = 15,
        ENTITY_MULLIGAN = 16,
        ENTITY_MONSTRO = 20,
        ENTITY_MOM = 45,
        ENTITY_POOP = 245,
        ENTITY_DARK_ESAU = 866,
        ENTITY_EFFECT = 1000,
    }

    _G.EntityPoopVariant = {
        NORMAL = 0,
        GOLDEN = 1,
        STONE = 11,
        PETRIFIED = 11,
        CHUNKY = 12,
        CORN = 12,
        FLAMING = 13,
        STINKY = 14,
        POISON = 14,
        BLACK = 15,
        HOLY = 16,
        WHITE = 16,
    }

    _G.GridPoopVariant = {
        NORMAL = 0,
        RED = 1,
        CHUNKY = 2,
        CORN = 2,
        GOLDEN = 3,
        RAINBOW = 4,
        BLACK = 5,
        HOLY = 6,
        WHITE = 6,
        GIANT_TL = 7,
        GIANT_TR = 8,
        GIANT_BL = 9,
        GIANT_BR = 10,
        CHARMING = 11,
    }

    _G.PoopSpellType = {
        SPELL_NONE = 0,
        SPELL_POOP = 1,
        SPELL_CORNY = 2,
        SPELL_BURNING = 3,
        SPELL_STONE = 4,
        SPELL_STINKY = 5,
        SPELL_BLACK = 6,
        SPELL_HOLY = 7,
        SPELL_LIQUID = 8,
        SPELL_FART = 9,
        SPELL_BOMB = 10,
        SPELL_DIARRHEA = 11,
        NUM_POOP_SPELLS = 12,
        SPELL_BAG_SIZE = 20,
        SPELL_QUEUE_SIZE = 6,
    }

    _G.NullItemID = {
        ID_NULL = -1,
        ID_BERSERK_SAMSON = 103,
        ID_DARK_ARTS = 111,
        ID_HEMOPTYSIS = 117,
        ID_HEMOPTYSIS_BOOST = 127,
    }

    _G.CacheFlag = {
        CACHE_DAMAGE = 1 << 0,
        CACHE_FIREDELAY = 1 << 1,
        CACHE_SHOTSPEED = 1 << 2,
        CACHE_RANGE = 1 << 3,
        CACHE_SPEED = 1 << 4,
        CACHE_TEARFLAG = 1 << 5,
        CACHE_TEARCOLOR = 1 << 6,
        CACHE_FLYING = 1 << 7,
        CACHE_WEAPON = 1 << 8,
        CACHE_FAMILIARS = 1 << 9,
        CACHE_LUCK = 1 << 10,
        CACHE_SIZE = 1 << 11,
        CACHE_COLOR = 1 << 12,
        CACHE_PICKUP_VISION = 1 << 13,
        CACHE_ALL = 0xFFFF,
    }

    _G.LevelStage = {
        STAGE_NULL = 0,
        STAGE1_1 = 1,
        STAGE1_2 = 2,
        STAGE2_1 = 3,
        STAGE2_2 = 4,
        STAGE3_1 = 5,
        STAGE3_2 = 6,
        STAGE4_1 = 7,
        STAGE4_2 = 8,
        STAGE4_3 = 9,
        STAGE5 = 10,
        STAGE6 = 11,
        STAGE7 = 12,
        STAGE8 = 13,
    }

    _G.StageType = {
        STAGETYPE_ORIGINAL = 0,
        STAGETYPE_WOTL = 1,
        STAGETYPE_AFTERBIRTH = 2,
        STAGETYPE_REPENTANCE = 4,
        STAGETYPE_REPENTANCE_B = 5,
    }

    _G.LevelCurse = {
        CURSE_NONE = 0,
        CURSE_OF_DARKNESS = 1 << 0,
        CURSE_OF_LABYRINTH = 1 << 1,
        CURSE_OF_THE_LOST = 1 << 2,
        CURSE_OF_THE_UNKNOWN = 1 << 3,
        CURSE_OF_CURSED = 1 << 4,
        CURSE_OF_MAZE = 1 << 5,
        CURSE_OF_BLIND = 1 << 6,
        CURSE_OF_GIANT = 1 << 7,
    }

    _G.RoomType = {
        ROOM_NULL = 0,
        ROOM_DEFAULT = 1,
        ROOM_SHOP = 2,
        ROOM_ERROR = 3,
        ROOM_TREASURE = 4,
        ROOM_BOSS = 5,
        ROOM_MINIBOSS = 6,
        ROOM_SECRET = 7,
        ROOM_SUPERSECRET = 8,
        ROOM_ARCADE = 9,
        ROOM_CURSE = 10,
        ROOM_CHALLENGE = 11,
        ROOM_LIBRARY = 12,
        ROOM_SACRIFICE = 13,
        ROOM_DEVIL = 14,
        ROOM_ANGEL = 15,
        ROOM_DUNGEON = 16,
        ROOM_BOSSRUSH = 17,
        ROOM_ISAACS = 18,
        ROOM_BARREN = 19,
        ROOM_CHEST = 20,
        ROOM_DICE = 21,
        ROOM_BLACK_MARKET = 22,
        ROOM_GREED_EXIT = 23,
        ROOM_PLANETARIUM = 24,
        ROOM_ULTRASECRET = 29,
    }

    _G.Dimension = {
        CURRENT = -1,
        NORMAL = 0,
        KNIFE_PUZZLE = 1,
        DEATH_CERTIFICATE = 2,
    }

    _G.UseFlag = {
        USE_NOANIM = 1 << 0,
        USE_NOCOSTUME = 1 << 1,
        USE_OWNED = 1 << 2,
        USE_ALLOWNONMAIN = 1 << 3,
        USE_REMOVEACTIVE = 1 << 4,
        USE_CARBATTERY = 1 << 5,
        USE_VOID = 1 << 6,
        USE_MIMIC = 1 << 7,
        USE_NOANNOUNCER = 1 << 8,
        USE_ALLOWWISP = 1 << 9,
        USE_CUSTOMSOUND = 1 << 10,
        USE_NOHUD = 1 << 11,
    }

    _G.DamageFlag = {
        DAMAGE_NOKILL = 1 << 0,
        DAMAGE_FIRE = 1 << 1,
        DAMAGE_EXPLOSION = 1 << 2,
        DAMAGE_LASER = 1 << 3,
        DAMAGE_ACID = 1 << 4,
        DAMAGE_RED_HEARTS = 1 << 5,
        DAMAGE_COUNTDOWN = 1 << 6,
        DAMAGE_SPIKES = 1 << 7,
        DAMAGE_CLONES = 1 << 8,
        DAMAGE_POOP = 1 << 9,
        DAMAGE_DEVIL = 1 << 10,
        DAMAGE_ISSAC_HEART = 1 << 11,
        DAMAGE_TNT = 1 << 12,
        DAMAGE_INVINCIBLE = 1 << 13,
        DAMAGE_SPAWN_FLY = 1 << 14,
        DAMAGE_POISON_BURN = 1 << 15,
        DAMAGE_CURSED_DOOR = 1 << 16,
        DAMAGE_TIMER = 1 << 17,
        DAMAGE_IV_BAG = 1 << 18,
        DAMAGE_PITFALL = 1 << 19,
        DAMAGE_CHEST = 1 << 20,
        DAMAGE_FAKE = 1 << 21,
        DAMAGE_NO_MODIFIERS = 1 << 22,
        DAMAGE_SPAWN_TEMP_HEART = 1 << 29,
        DAMAGE_IGNORE_ARMOR = 1 << 30,
        DAMAGE_NO_PENALTIES = 1 << 24,
    }

    _G.TearFlags = {
        TEAR_NORMAL = 0,
        TEAR_SPECTRAL = 1 << 0,
        TEAR_PIERCING = 1 << 1,
        TEAR_HOMING = 1 << 2,
        TEAR_SLOW = 1 << 3,
        TEAR_POISON = 1 << 4,
        TEAR_FREEZE = 1 << 5,
        TEAR_SPLIT = 1 << 6,
        TEAR_GROW = 1 << 7,
        TEAR_BOMBS = 1 << 8,
        TEAR_PERSISTENT = 1 << 9,
        TEAR_WIGGLE = 1 << 10,
        TEAR_EXPLOSIVE = 1 << 12,
        TEAR_CHARM = 1 << 13,
        TEAR_CONFUSION = 1 << 14,
        TEAR_BOUNCE = 1 << 19,
        TEAR_FEAR = 1 << 20,
        TEAR_BURN = 1 << 22,
        -- Fengari uses 32-bit signed Lua integers (real BitSet128 bits >=31 overflow); map to unused low bits in mock.
        TEAR_BACKSTAB = 1 << 25,
        TEAR_SHIELDED = 1 << 26,
        TEAR_LIGHT_FROM_HEAVEN = 1 << 27,
        TEAR_MIDAS = 1 << 28,
        TEAR_RIFT = 1 << 29,
        TEAR_GREED_COIN = 1 << 30,
    }

    _G.SoundEffect = {
        SOUND_NULL = 0,
        SOUND_BLOOD_LASER = 5,
        SOUND_GOLD_HEART = 15,
        SOUND_DEVILROOM_APPEAR = 27,
        SOUND_DEATH_BURST_LARGE = 28,
        SOUND_ANGEL_ROOM = 28,
        SOUND_FART = 37,
        SOUND_HOLY = 54,
        SOUND_MEAT_IMPACTS = 69,
        SOUND_BLACK_POOF = 80,
        SOUND_STATIC = 81,
        SOUND_POWERUP1 = 128,
        SOUND_POWERUP_SPEWER = 132,
        SOUND_ROCK_CRUMBLE = 137,
        SOUND_LIGHTBOLT = 172,
        SOUND_BLOODSHOOT = 178,
        SOUND_EXPLOSION_STRONG = 184,
        SOUND_HEARTIN = 212,
        SOUND_HEARTOUT = 213,
        SOUND_PENNYPICKUP = 234,
        SOUND_SUPERHOLY = 266,
        SOUND_THUMBSUP = 267,
        SOUND_THUMBS_DOWN = 268,
        SOUND_CASH_REGISTER = 274,
        SOUND_HOLY_MANTLE = 277,
        SOUND_BONE_SNAP = 462,
        SOUND_WHIP = 494,
        SOUND_WHIP_HIT = 495,
        SOUND_BONE_BOUNCE = 499,
        SOUND_SWORD_SPIN = 538,
        SOUND_LAZARUS_FLIP_DEAD = 582,
        SOUND_LAZARUS_FLIP_ALIVE = 583,
        SOUND_POOP_LASER = 589,
        SOUND_BERSERK_START = 592,
        SOUND_BERSERK_TICK = 593,
        SOUND_BERSERK_END = 594,
        SOUND_EDEN_GLITCH = 595,
        SOUND_POOPITEM_THROW = 605,
        SOUND_POOPITEM_STORE = 606,
        SOUND_ANIMA_TRAP = 611,
        SOUND_ANIMA_BREAK = 613,
        SOUND_DARK_ESAU_OPEN = 616,
    }

    _G.PillColor = {
        PILL_NULL = 0,
        PILL_BLUE_BLUE = 1,
        PILL_WHITE_BLUE = 2,
        PILL_ORANGE_ORANGE = 3,
        PILL_GOLD = 14,
        PILL_GIANT_FLAG = 2048,
    }

    _G.Card = {
        CARD_NULL = 0,
        CARD_FOOL = 1,
        CARD_MAGICIAN = 2,
        CARD_HIGH_PRIESTESS = 3,
        CARD_JUSTICE = 9,
        CARD_HERMIT = 10,
        CARD_WHEEL_OF_FORTUNE = 11,
        CARD_TEMPERANCE = 15,
        CARD_TOWER = 17,
        CARD_SUN = 19,
        CARD_JUDGEMENT = 21,
        CARD_QUEEN_OF_HEARTS = 22,
        RUNE_PERTHRO = 37,
        CARD_CHAOS = 42,
        CARD_DICE_SHARD = 49,
        CARD_HOLY = 51,
        CARD_REVERSE_WHEEL_OF_FORTUNE = 66,
        CARD_SOUL_ISAAC = 81,
    }

    _G.SlotVariant = {
        SLOT_MACHINE = 1,
        BLOOD_DONATION_MACHINE = 2,
        TEMPERANCE_MACHINE = 2,
        FORTUNE_TELLING_MACHINE = 3,
        BEGGAR = 4,
        DEVIL_BEGGAR = 5,
        SHELL_GAME = 6,
        KEY_MASTER = 7,
        DONATION_MACHINE = 8,
        BOMB_BUM = 9,
        SHOP_RESTOCK_MACHINE = 10,
        GREED_DONATION_MACHINE = 11,
        MOMS_DRESSING_TABLE = 12,
        BATTERY_BUM = 13,
        HOME_CLOSET_PLAYER = 14,
        HELL_GAME = 15,
        CRANE_GAME = 16,
        CONFESSIONAL = 17,
        ROTTEN_BEGGAR = 18,
    }

    _G.PickupPrice = {
        PRICE_ONE_HEART = -1,
        PRICE_TWO_HEARTS = -2,
        PRICE_THREE_SOULHEARTS = -3,
        PRICE_ONE_HEART_AND_TWO_SOULHEARTS = -4,
        PRICE_SPIKES = -5,
        PRICE_SOUL = -6,
        PRICE_ONE_SOUL_HEART = -7,
        PRICE_TWO_SOUL_HEARTS = -8,
        PRICE_ONE_HEART_AND_ONE_SOUL_HEART = -9,
        PRICE_DEVIL_SACRIFICE_SPIKES = -10,
        PRICE_FREE = -1000,
    }

    _G.LaserVariant = {
        LASER_NULL = 0,
        THICK_RED = 1,
        THIN_RED = 2,
        SHOOP = 3,
        PRIDE = 4,
        LIGHT_BEAM = 5,
        GIANT_RED = 6,
        TRACTOR_BEAM = 7,
        LIGHT_RING = 8,
        BRIM_TECH = 9,
        ELECTRIC = 10,
        THICKER_RED = 11,
        THICK_BROWN = 12,
        BEAST = 13,
        THICKER_BRIM_TECH = 14,
        GIANT_BRIM_TECH = 15,
    }

    _G.TearVariant = {
        BLUE = 0,
        BLOOD = 1,
        TOOTH = 2,
        METALLIC = 3,
        FIRE_MIND = 5,
        DARK_MATTER = 6,
        MYSTERIOUS = 7,
        SCHYTHE = 8,
        CUPID_BLUE = 11,
        CUPID_BLOOD = 12,
        EXPLOSIVO = 19,
        COIN = 20,
        STONE = 22,
        BONE = 29,
        BELIAL = 32,
        FIST = 39,
        ICE = 41,
        ROCK = 42,
        FIRE = 46,
        SWORD_BEAM = 47,
        TECH_SWORD_BEAM = 49,
        FETUS = 50,
    }

    _G.FamiliarVariant = {
        FAMILIAR_NULL = 0,
        DEAD_BIRD = 14,
        FLY_ORBITAL = 33,
        BLUE_FLY = 43,
        BLUE_SPIDER = 73,
        INCUBUS = 80,
        SUCCUBUS = 96,
        WISP = 206,
        ABYSS_LOCUST = 231,
        TWISTED_BABY = 235,
        ITEM_WISP = 237,
        BLOOD_BABY = 238,
        UMBILICAL_BABY = 240,
        FORGOTTEN_BODY = 900,
    }

    _G.PillEffect = {
        PILLEFFECT_BAD_GAS = 0,
        PILLEFFECT_BAD_TRIP = 1,
        PILLEFFECT_BALLS_OF_STEEL = 2,
        PILLEFFECT_FULL_HEALTH = 5,
        PILLEFFECT_HEALTH_DOWN = 6,
        PILLEFFECT_HEALTH_UP = 7,
        PILLEFFECT_RANGE_DOWN = 11,
        PILLEFFECT_RANGE_UP = 12,
        PILLEFFECT_SPEED_DOWN = 13,
        PILLEFFECT_SPEED_UP = 14,
        PILLEFFECT_TEARS_DOWN = 15,
        PILLEFFECT_TEARS_UP = 16,
        PILLEFFECT_LUCK_DOWN = 17,
        PILLEFFECT_LUCK_UP = 18,
        PILLEFFECT_48HOUR_ENERGY = 20,
        PILLEFFECT_PARALYSIS = 22,
        PILLEFFECT_SEE_FOREVER = 23,
        PILLEFFECT_PHEROMONES = 24,
        PILLEFFECT_AMNESIA = 25,
        PILLEFFECT_WIZARD = 27,
        PILLEFFECT_PERCS = 28,
        PILLEFFECT_ADDICTED = 29,
        PILLEFFECT_QUESTIONMARK = 31,
        PILLEFFECT_POWER = 36,
        PILLEFFECT_SHOT_SPEED_DOWN = 47,
        PILLEFFECT_SHOT_SPEED_UP = 48,
    }

    _G.HeartSubType = {
        HEART_FULL = 1,
        HEART_HALF = 2,
        HEART_SOUL = 3,
        HEART_ETERNAL = 4,
        HEART_DOUBLEPACK = 5,
        HEART_BLACK = 6,
        HEART_GOLDEN = 7,
        HEART_HALF_SOUL = 8,
        HEART_SCARED = 9,
        HEART_BLENDED = 10,
        HEART_BONE = 11,
        HEART_ROTTEN = 12,
    }

    _G.CoinSubType = {
        COIN_PENNY = 1,
        COIN_NICKEL = 2,
        COIN_DIME = 3,
        COIN_DOUBLEPACK = 4,
        COIN_LUCKYPENNY = 5,
        COIN_STICKYNICKEL = 6,
        COIN_GOLDEN = 7,
    }

    _G.KeySubType = {
        KEY_NORMAL = 1,
        KEY_GOLDEN = 2,
        KEY_DOUBLEPACK = 3,
        KEY_CHARGED = 4,
    }

    _G.BombSubType = {
        BOMB_NORMAL = 1,
        BOMB_DOUBLEPACK = 2,
        BOMB_TROLL = 3,
        BOMB_GOLDEN = 4,
        BOMB_SUPERTROLL = 5,
        BOMB_GOLDENTROLL = 6,
        BOMB_GIGA = 7,
    }

    _G.BatterySubType = {
        BATTERY_NORMAL = 1,
        BATTERY_MICRO = 2,
        BATTERY_MEGA = 3,
        BATTERY_GOLDEN = 4,
    }

    _G.BagOfCraftingPickup = {
        BOC_NONE = 0,
        BOC_RED_HEART = 1,
        BOC_SOUL_HEART = 2,
        BOC_BLACK_HEART = 3,
        BOC_ETERNAL_HEART = 4,
        BOC_GOLD_HEART = 5,
        BOC_BONE_HEART = 6,
        BOC_ROTTEN_HEART = 7,
        BOC_PENNY = 8,
        BOC_NICKEL = 9,
        BOC_DIME = 10,
        BOC_LUCKY_PENNY = 11,
        BOC_KEY = 12,
        BOC_GOLD_KEY = 13,
        BOC_CHARGED_KEY = 14,
        BOC_BOMB = 15,
        BOC_GOLD_BOMB = 16,
        BOC_GIGA_BOMB = 17,
        BOC_MINI_BATTERY = 18,
        BOC_BATTERY = 19,
        BOC_MEGA_BATTERY = 20,
        BOC_CARD = 21,
        BOC_PILL = 22,
        BOC_RUNE = 23,
        BOC_DICE_SHARD = 24,
        BOC_CRACKED_KEY = 25,
        BOC_GOLD_PENNY = 26,
        BOC_GOLD_PILL = 27,
        BOC_GOLD_BATTERY = 28,
        BOC_POOP = 29,
    }

    _G.ItemConfig = {
        TAG_QUEST = 1 << 15,
        -- Fengari 32-bit int mapping (real TAG_NO_EDEN is 1 << 32)
        TAG_NO_EDEN = 1 << 25,
    }

    _G.KnifeVariant = {
        MOMS_KNIFE = 0,
        BONE_CLUB = 1,
        BONE_SCYTHE = 2,
        DONKEY_JAWBONE = 3,
        BERSERK_CLUB = 3,
        BAG_OF_CRAFTING = 4,
        SUMPTORIUM = 5,
        NOTCHED_AXE = 9,
        SPIRIT_SWORD = 10,
        TECH_SWORD = 11,
    }

    _G.KnifeSubType = {
        PROJECTILE = 1,
        CLUB_HITBOX = 4,
    }

    _G.ItemType = {
        ITEM_NULL = 0,
        ITEM_PASSIVE = 1,
        ITEM_TRINKET = 2,
        ITEM_ACTIVE = 3,
        ITEM_FAMILIAR = 4,
    }

    _G.ActiveSlot = {
        SLOT_PRIMARY = 0,
        SLOT_SECONDARY = 1,
        SLOT_POCKET = 2,
        SLOT_POCKET2 = 3,
    }

    _G.GridEntityType = {
        GRID_NULL = 0,
        GRID_DECORATION = 1,
        GRID_ROCK = 2,
        GRID_ROCKB = 3,
        GRID_ROCKT = 4,
        GRID_ROCK_BOMB = 5,
        GRID_ROCK_ALT = 6,
        GRID_PIT = 7,
        GRID_SPIKES = 8,
        GRID_SPIKES_ONOFF = 9,
        GRID_SPIDERWEB = 10,
        GRID_LOCK = 11,
        GRID_TNT = 12,
        GRID_FIREPLACE = 13,
        GRID_POOP = 14,
        GRID_WALL = 15,
        GRID_DOOR = 16,
        GRID_TRAPDOOR = 17,
        GRID_STAIRS = 18,
        GRID_GRAVITY = 19,
        GRID_PRESSURE_PLATE = 20,
        GRID_STATUE = 21,
        GRID_ROCK_SS = 22,
        GRID_TELEPORTER = 23,
        GRID_PILLAR = 24,
        GRID_ROCK_SPIKED = 25,
        GRID_ROCK_ALT2 = 26,
        GRID_ROCK_GOLD = 27,
    }

    _G.GridCollisionClass = {
        COLLISION_NONE = 0,
        COLLISION_PIT = 1,
        COLLISION_OBJECT = 2,
        COLLISION_SOLID = 3,
        COLLISION_WALL = 4,
        COLLISION_WALL_EXCEPT_PLAYER = 5,
    }

    _G.CallbackPriority = {
        IMPORTANT = -200,
        EARLY = -100,
        DEFAULT = 0,
        LATE = 100,
    }

    _G.RenderMode = {
        RENDER_NORMAL = 0,
        RENDER_WATER_ABOVE = 1,
        RENDER_WATER_TEXTURES = 2,
        RENDER_WATER_REFRACT = 3,
        RENDER_WATER_REFLECT = 5,
    }

    _G.EffectVariant = {
        BLOOD_EXPLOSION = 2,
        ROCK_PARTICLE = 4,
        BLOOD_SPLAT = 7,
        POOF01 = 15,
        CRACK_THE_SKY = 19,
        CREEP_RED = 22,
        FART = 34,
        PLAYER_CREEP_HOLYWATER = 37,
        PLAYER_CREEP_RED = 46,
        HOT_BOMB_FIRE = 51,
        RED_CANDLE_FLAME = 52,
        PLAYER_CREEP_GREEN = 53,
        PLAYER_CREEP_HOLYWATER_TRAIL = 54,
        CREEP_BROWN = 56,
        SHOCKWAVE = 61,
        ROCK_EXPLOSION = 62,
        SHOCKWAVE_DIRECTIONAL = 67,
        DICE_FLOOR = 76,
        CREEP_SLIPPERY_BROWN = 94,
        BROWN_CLOUD = 105,
        FART_RING = 106,
        BLACK_HOLE = 107,
        HALLOWED_GROUND = 112,
        MIST = 138,
        SMOKE_CLOUD = 141,
        FARTWAVE = 143,
        FIRE_JET = 147,
        FIRE_WAVE = 148,
        CREEP_SLIPPERY_BROWN_GROWING = 155,
        CLEAVER_SLASH = 176,
        ANIMA_CHAIN = 193,
        CREEP_LIQUID_POOP = 195,
    }

    _G.EntityFlag = {
        FLAG_NO_STATUS_EFFECTS = 1,
        FLAG_FREEZE = 1 << 5,
        FLAG_POISON = 1 << 6,
        FLAG_SLOW = 1 << 7,
        FLAG_CHARM = 1 << 8,
        FLAG_CONFUSION = 1 << 9,
        FLAG_MIDAS_FREEZE = 1 << 10,
        FLAG_FEAR = 1 << 11,
        FLAG_BURN = 1 << 12,
        -- Fengari uses 32-bit signed ints (real bits >= 31 overflow); map to unused bits 22..28 in mock.
        FLAG_GLITCH = 1 << 22,
        FLAG_ICE = 1 << 23,
        FLAG_HELD = 1 << 24,
        FLAG_THROWN = 1 << 25,
        FLAG_BRIMSTONE_MARKED = 1 << 26,
        FLAG_BLEED_OUT = 1 << 27,
        FLAG_WEAKNESS = 1 << 28,
        FLAG_FRIENDLY = 1 << 29,
    }

    _G.ProjectileFlags = {
        CANT_HIT_PLAYER = 1 << 20,
    }
end

local state = {}

function MockIsaac.Reset(profile)
    profile = profile or _G.__APEX_TEST_PROFILE or "1.0.12e"
    assert(profile == "1.0.12e" or profile == "repentance_plus", "Unknown profile: " .. tostring(profile))

    local VectorCtor = makeVectorClass()
    local ColorCtor = makeColorClass()
    local SpriteCtor = makeSpriteClass(VectorCtor, ColorCtor)
    local RngCtor = makeRngClass()
    local EntityRefCtor = makeEntityRefClass()
    local BitSet128Ctor = makeBitSet128Class()

    _G.Vector = VectorCtor
    _G.Color = ColorCtor
    _G.Sprite = SpriteCtor
    _G.RNG = RngCtor
    _G.EntityRef = EntityRefCtor
    _G.BitSet128 = BitSet128Ctor
    _G.REPENTOGON = true

    installEnums(profile)

    local itemsByName, itemsById = parseItemsXml(CollectibleType.NUM_COLLECTIBLES)
    local giantBooksByName = parseGiantBookXml(100)
    local soundsByName = parseSoundsXml(1000)

    state = {
        profile = profile,
        callbacks = {},
        players = {},
        entities = {},
        modData = {},
        frameCount = 0,
        nextEntityIndex = 1,
        nextSeed = 1000,
        itemsByName = itemsByName,
        itemsById = itemsById,
        giantBooksByName = giantBooksByName,
        soundsByName = soundsByName,
        sfxPlayed = {},
        overlayShown = {},
        hudTexts = {},
        roomType = RoomType.ROOM_DEFAULT,
        roomClear = false,
        roomFirstVisit = true,
        roomBossId = 0,
        roomIndex = 84,
        stage = LevelStage.STAGE1_1,
        stageType = StageType.STAGETYPE_ORIGINAL,
        curses = 0,
        doors = {},
        gridEntities = {},
        dimension = 0,
        greedMode = false,
        difficulty = 0,
        lastPool = ItemPoolType.POOL_TREASURE,
        poolBlacklist = {},
        poolItems = {},
        debugLogs = {},
        renderScrollOffset = VectorCtor(0, 0),
        renderMode = RenderMode.RENDER_NORMAL,
        nextCallbackSeq = 0,
    }

    local function allocSeed()
        state.nextSeed = state.nextSeed + 1
        return state.nextSeed
    end

    local function allocIndex()
        local idx = state.nextEntityIndex
        state.nextEntityIndex = idx + 1
        return idx
    end

    -- SFXManager singleton
    local sfxInstance = {
        _played = state.sfxPlayed,
        Play = function(self, id, volume, frameDelay, loop, pitch)
            table.insert(state.sfxPlayed, {
                id = id,
                volume = volume or 1,
                frameDelay = frameDelay or 0,
                loop = loop or false,
                pitch = pitch or 1,
            })
        end,
        Stop = function() end,
        IsPlaying = function()
            return false
        end,
        AdjustVolume = function() end,
    }
    _G.SFXManager = setmetatable({}, {
        __call = function()
            return sfxInstance
        end,
    })

    -- ItemOverlay global
    _G.ItemOverlay = {
        _shown = state.overlayShown,
        Show = function(bookId, delay, player)
            table.insert(state.overlayShown, {
                id = bookId,
                delay = delay or 0,
                player = player,
            })
        end,
        IsShowing = function()
            return false
        end,
        Update = function() end,
        Render = function() end,
    }

    local hudObj = {
        _shown = state.hudTexts,
        ShowItemText = function(self, title, subtitle, isCurseDisplay)
            table.insert(state.hudTexts, {
                title = title,
                subtitle = subtitle,
                isCurseDisplay = isCurseDisplay == true,
            })
        end,
        IsVisible = function()
            return true
        end,
    }

    -- Entity metatables
    local EntityPlayerMT = {}
    EntityPlayerMT.__index = EntityPlayerMT
    function EntityPlayerMT:GetPlayerType() return self._playerType end
    function EntityPlayerMT:ChangePlayerType(pt) self._playerType = pt end
    function EntityPlayerMT:GetName() return self._name end
    function EntityPlayerMT:GetData() return self._data end
    function EntityPlayerMT:ToPlayer() return self end
    function EntityPlayerMT:GetOtherTwin() return self._otherTwin end
    function EntityPlayerMT:SetOtherTwin(twin)
        self._otherTwin = twin
        if twin ~= nil and self._mainTwin == nil then
            self._mainTwin = self
        end
    end
    function EntityPlayerMT:GetMainTwin() return self._mainTwin or self end
    function EntityPlayerMT:SetMainTwin(main) self._mainTwin = main end
    function EntityPlayerMT:GetFlippedForm() return self._flippedForm end
    function EntityPlayerMT:SetFlippedForm(other)
        self._flippedForm = other
        if other ~= nil and other._flippedForm ~= self then
            other._flippedForm = self
        end
    end
    function EntityPlayerMT:GetSubPlayer() return self._subPlayer end
    function EntityPlayerMT:SetSubPlayer(sub) self._subPlayer = sub end
    function EntityPlayerMT:GetControllerIndex() return self._controllerIndex end
    function EntityPlayerMT:GetFireDirection() return self._fireDirection ~= nil and self._fireDirection or -1 end
    function EntityPlayerMT:GetAimDirection() return self._aimDirection or VectorCtor(1, 0) end
    function EntityPlayerMT:SetAimDirection(vec) self._aimDirection = vec end
    function EntityPlayerMT:GetPoopMana() return self._poopMana or 0 end
    function EntityPlayerMT:AddPoopMana(n)
        local cap = self:HasCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT) and 29 or 9
        self._poopMana = math.max(0, math.min(cap, (self._poopMana or 0) + (n or 0)))
    end
    function EntityPlayerMT:GetPoopSpell(slot)
        local spells = self._poopSpells or {}
        return spells[slot or 0] or PoopSpellType.SPELL_NONE
    end
    function EntityPlayerMT:SetPoopSpell(slot, spellType)
        self._poopSpells = self._poopSpells or {}
        self._poopSpells[slot or 0] = spellType or PoopSpellType.SPELL_NONE
    end
    function EntityPlayerMT:AddInnateCollectible(id, amount, groupKey)
        if type(id) ~= "number" or id <= 0 then
            return
        end
        local delta = (amount == nil) and 1 or amount
        if state.profile == "repentance_plus" then
            -- Real Rep+ ItemSpoof::AddInnate ignores amount <= 0 (requires RemoveInnateCollectible).
            if delta <= 0 then
                return
            end
            local gk = (type(groupKey) == "string" and groupKey ~= "") and groupKey or "__default"
            self._innateGroups = self._innateGroups or {}
            self._innateGroups[gk] = self._innateGroups[gk] or {}
            self._innateGroups[gk][id] = (self._innateGroups[gk][id] or 0) + delta
        else
            -- Real 1.0.12e CollSpoofList allows negative entries when removing absent IDs.
            self._innateCollectibles = self._innateCollectibles or {}
            local nextVal = (self._innateCollectibles[id] or 0) + delta
            if nextVal == 0 then
                self._innateCollectibles[id] = nil
            else
                self._innateCollectibles[id] = nextVal
            end
        end
    end
    if state.profile == "repentance_plus" then
        function EntityPlayerMT:RemoveInnateCollectible(id, amount, groupKey)
            if type(id) ~= "number" or id <= 0 then
                return
            end
            local rem = (amount == nil) and 1 or math.max(0, amount)
            if rem <= 0 then
                return
            end
            local gk = (type(groupKey) == "string" and groupKey ~= "") and groupKey or "__default"
            if not self._innateGroups or not self._innateGroups[gk] then
                return
            end
            local cur = self._innateGroups[gk][id] or 0
            local nextVal = cur - rem
            if nextVal <= 0 then
                self._innateGroups[gk][id] = nil
            else
                self._innateGroups[gk][id] = nextVal
            end
        end
        function EntityPlayerMT:GetInnateCollectibleCount(id, groupKey)
            if type(id) ~= "number" or id <= 0 then
                return 0
            end
            if not self._innateGroups then
                return 0
            end
            if type(groupKey) == "string" and groupKey ~= "" then
                return (self._innateGroups[groupKey] and self._innateGroups[groupKey][id]) or 0
            end
            local total = 0
            for _, grp in pairs(self._innateGroups) do
                total = total + (grp[id] or 0)
            end
            return total
        end
    end
    function EntityPlayerMT:GetCollectibleNum(id, _ignoreModifiers, ignoreSpoof)
        local owned = self._collectibles[id] or 0
        if ignoreSpoof == true then
            return owned
        end
        local innate = 0
        if state.profile == "repentance_plus" then
            if self._innateGroups then
                for _, grp in pairs(self._innateGroups) do
                    innate = innate + (grp[id] or 0)
                end
            end
            innate = innate + ((self._innateCollectibles and self._innateCollectibles[id]) or 0)
        else
            innate = (self._innateCollectibles and self._innateCollectibles[id]) or 0
        end
        return math.max(0, owned + innate)
    end
    function EntityPlayerMT:GetCollectiblesList()
        local copy = {}
        for id, count in pairs(self._collectibles) do
            if type(count) == "number" and count > 0 then
                copy[id] = count
            end
        end
        return copy
    end
    function EntityPlayerMT:HasCollectible(id, ignoreModifiers)
        return self:GetCollectibleNum(id, ignoreModifiers, false) > 0
    end
    function EntityPlayerMT:AddCollectible(id, charge, firstTime, poolType)
        local cancel = MockIsaac.FireCallback(ModCallbacks.MC_PRE_ADD_COLLECTIBLE, id, id, charge or 0, firstTime ~= false, ActiveSlot.SLOT_PRIMARY, 0, self)
        if cancel == false then
            return
        end
        self._collectibles[id] = (self._collectibles[id] or 0) + 1
        table.insert(self._collectibleHistory, id)
        self._collectibleHistoryItems = self._collectibleHistoryItems or {}
        local resolvedPool = poolType ~= nil and poolType or (state.lastPool or ItemPoolType.POOL_TREASURE)
        table.insert(self._collectibleHistoryItems, {
            _itemId = id,
            _poolType = resolvedPool,
            _isTrinket = false,
            _time = state.frameCount,
            GetItemID = function(entry) return entry._itemId end,
            GetItemPoolType = function(entry) return entry._poolType end,
            IsTrinket = function(entry) return entry._isTrinket == true end,
            GetTime = function(entry) return entry._time or 0 end,
        })
        MockIsaac.FireCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, id, id, charge or 0, firstTime ~= false, ActiveSlot.SLOT_PRIMARY, 0, self)
    end
    function EntityPlayerMT:RemoveCollectible(id)
        local count = self._collectibles[id] or 0
        if count > 0 then
            if count == 1 then
                self._collectibles[id] = nil
            else
                self._collectibles[id] = count - 1
            end
            if self._collectibleHistoryItems then
                for i = #self._collectibleHistoryItems, 1, -1 do
                    if self._collectibleHistoryItems[i]._itemId == id then
                        table.remove(self._collectibleHistoryItems, i)
                        break
                    end
                end
            end
            MockIsaac.FireCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, id, self, id)
        end
    end
    function EntityPlayerMT:GetHistory()
        local pl = self
        return {
            GetCollectiblesHistory = function()
                local copy = {}
                for i, entry in ipairs(pl._collectibleHistoryItems or {}) do
                    copy[i] = entry
                end
                return copy
            end,
        }
    end
    function EntityPlayerMT:GetHeldEntity() return self._heldEntity end
    function EntityPlayerMT:SetHeldEntity(ent)
        if self._heldEntity ~= nil and self._heldEntity ~= ent and type(self._heldEntity.ClearEntityFlags) == "function" then
            self._heldEntity:ClearEntityFlags(EntityFlag.FLAG_HELD)
        end
        self._heldEntity = ent
        if ent ~= nil and type(ent.AddEntityFlags) == "function" then
            ent:AddEntityFlags(EntityFlag.FLAG_HELD)
        end
    end
    function EntityPlayerMT:AddItemWisp(collectibleId, pos, _adjustOrbitLayer)
        local spawnPos = pos or self.Position or VectorCtor(320, 280)
        return MockIsaac.SpawnFamiliar(FamiliarVariant.ITEM_WISP, collectibleId or 0, spawnPos, self, {
            maxHp = 4,
            hp = 4,
        })
    end
    function EntityPlayerMT:AddLocust(collectibleId, pos)
        local spawnPos = pos or self.Position or VectorCtor(320, 280)
        local loc = MockIsaac.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, collectibleId or 0, spawnPos, self)
        loc._addedViaAddLocust = true
        -- Real REPENTOGON EntityPlayer:AddLocust returns void (nil) on both 1.0.12e and Rep+.
        return nil
    end
    function EntityPlayerMT:GetCollectibleCount()
        local total = 0
        for _, n in pairs(self._collectibles) do
            total = total + n
        end
        return total
    end
    function EntityPlayerMT:GetCollectibleRNG(id)
        if not self._itemRngs[id] then
            local r = RngCtor()
            r:SetSeed(self.InitSeed + (id or 0) * 31, 35)
            self._itemRngs[id] = r
        end
        return self._itemRngs[id]
    end
    function EntityPlayerMT:GetDropRNG() return self._dropRng end
    function EntityPlayerMT:GetHearts() return self._hearts end
    function EntityPlayerMT:GetMaxHearts() return self._maxHearts end
    function EntityPlayerMT:GetEffectiveMaxHearts() return self._maxHearts + (self._boneHearts or 0) * 2 end
    function EntityPlayerMT:AddHearts(n) self._hearts = math.max(0, math.min(self:GetEffectiveMaxHearts(), self._hearts + n)) end
    function EntityPlayerMT:AddMaxHearts(n)
        self._maxHearts = math.max(0, self._maxHearts + n)
        local effMax = self:GetEffectiveMaxHearts()
        if self._hearts > effMax then self._hearts = effMax end
    end
    function EntityPlayerMT:GetSoulHearts() return self._soulHearts end
    function EntityPlayerMT:AddSoulHearts(n) self._soulHearts = math.max(0, self._soulHearts + n) end
    function EntityPlayerMT:AddBlackHearts(n)
        local delta = math.floor(n or 0)
        if delta == 0 then return end
        self._soulHearts = math.max(0, (self._soulHearts or 0) + delta)
        if delta > 0 then
            local full = math.max(1, math.ceil(delta / 2))
            local slot = math.max(0, math.ceil(self._soulHearts / 2) - 1)
            local mask = self._blackHeartsMask or 0
            for i = 0, full - 1 do
                local bitIdx = math.max(0, math.min(11, slot - i))
                mask = mask | (1 << bitIdx)
            end
            self._blackHeartsMask = mask
        end
    end
    function EntityPlayerMT:GetBoneHearts() return self._boneHearts end
    function EntityPlayerMT:AddBoneHearts(n) self._boneHearts = math.max(0, self._boneHearts + n) end
    function EntityPlayerMT:GetBlackHearts() return self._blackHeartsMask or 0 end
    function EntityPlayerMT:GetEternalHearts() return self._eternalHearts or 0 end
    function EntityPlayerMT:GetMaxCoins()
        if CollectibleType ~= nil and CollectibleType.COLLECTIBLE_DEEP_POCKETS ~= nil
            and self:HasCollectible(CollectibleType.COLLECTIBLE_DEEP_POCKETS) then
            return 999
        end
        return self._maxCoins or 99
    end
    function EntityPlayerMT:GetNumCoins() return self._coins end
    function EntityPlayerMT:AddCoins(n) self._coins = math.max(0, math.min(self:GetMaxCoins(), self._coins + n)) end
    function EntityPlayerMT:GetNumBombs() return self._bombs end
    function EntityPlayerMT:AddBombs(n) self._bombs = math.max(0, self._bombs + n) end
    function EntityPlayerMT:GetNumKeys() return self._keys end
    function EntityPlayerMT:AddKeys(n) self._keys = math.max(0, self._keys + n) end
    function EntityPlayerMT:AddCacheFlags(flags) self._pendingCache = (self._pendingCache or 0) | flags end
    function EntityPlayerMT:EvaluateItems()
        local flags = self._pendingCache or 0
        self._pendingCache = 0
        if flags == 0 then
            return
        end
        for i = 0, 30 do
            local bit = 1 << i
            if (flags & bit) ~= 0 then
                MockIsaac.FireCallback(ModCallbacks.MC_EVALUATE_CACHE, bit, self, bit)
            end
        end
    end
    function EntityPlayerMT:CanPickRedHearts() return self._hearts < self:GetEffectiveMaxHearts() end
    function EntityPlayerMT:CanPickSoulHearts() return (self._maxHearts + self._soulHearts + (self._boneHearts or 0) * 2) < 24 end
    function EntityPlayerMT:Exists() return not self._removed end
    function EntityPlayerMT:GetActiveItem(slot) return self._activeItems[slot or ActiveSlot.SLOT_PRIMARY] or 0 end
    function EntityPlayerMT:GetActiveCharge(slot) return self._activeCharges[slot or ActiveSlot.SLOT_PRIMARY] or 0 end
    function EntityPlayerMT:SetActiveCharge(c, slot) self._activeCharges[slot or ActiveSlot.SLOT_PRIMARY] = c end
    function EntityPlayerMT:GetBatteryCharge(slot) return (self._batteryCharges and self._batteryCharges[slot or ActiveSlot.SLOT_PRIMARY]) or 0 end
    function EntityPlayerMT:GetActiveMaxCharge(slot)
        slot = slot or ActiveSlot.SLOT_PRIMARY
        local activeId = self:GetActiveItem(slot)
        if type(activeId) ~= "number" or activeId <= 0 then
            return 0
        end
        if self._maxCharges and type(self._maxCharges[slot]) == "number" then
            return self._maxCharges[slot]
        end
        local cfg = state.itemsById[activeId]
        if cfg and type(cfg.MaxCharges) == "number" and cfg.MaxCharges > 0 then
            return cfg.MaxCharges
        end
        return 6
    end
    function EntityPlayerMT:NeedsCharge(slot)
        slot = slot or ActiveSlot.SLOT_PRIMARY
        local activeId = self:GetActiveItem(slot)
        if type(activeId) ~= "number" or activeId <= 0 then
            return false
        end
        return self:GetActiveCharge(slot) < self:GetActiveMaxCharge(slot)
    end
    function EntityPlayerMT:AddWisp(collectibleId, pos, _adjustOrbitLayer)
        local spawnPos = pos or self.Position or VectorCtor(320, 280)
        return MockIsaac.SpawnFamiliar(FamiliarVariant.WISP, collectibleId or 0, spawnPos, self, {
            maxHp = 4,
            hp = 4,
        })
    end
    function EntityPlayerMT:AddActiveCharge(charge, slot, _flashHUD, overcharge, _force)
        slot = slot or ActiveSlot.SLOT_PRIMARY
        local activeId = self:GetActiveItem(slot)
        if type(activeId) ~= "number" or activeId <= 0 then
            return 0
        end
        local current = self._activeCharges[slot] or 0
        local target = current + (charge or 0)
        local cfg = state.itemsById[activeId]
        if cfg and type(cfg.MaxCharges) == "number" then
            local cap = cfg.MaxCharges
            if overcharge == true and cap > 0 then
                cap = cap * 2
            end
            target = math.max(0, math.min(cap, target))
        else
            target = math.max(0, target)
        end
        self._activeCharges[slot] = target
        return target - current
    end
    function EntityPlayerMT:DischargeActiveItem(slot) self._activeCharges[slot or ActiveSlot.SLOT_PRIMARY] = 0 end
    function EntityPlayerMT:GetEffects() return self._effects end
    function EntityPlayerMT:HasInvincibility() return self._invulnFrames > 0 end
    function EntityPlayerMT:IsInvincible() return self._invincible == true or (self._invulnFrames or 0) > 0 end
    function EntityPlayerMT:GetDamageCooldown() return self._damageCooldown ~= nil and self._damageCooldown or (self._invulnFrames or 0) end
    function EntityPlayerMT:SetMinDamageCooldown(frames) self._invulnFrames = math.max(self._invulnFrames, frames or 0) end
    function EntityPlayerMT:TakeDamage(amount, flags, source, countdown)
        local dmgAmount = amount or 1
        local dmgFlags = flags or 0
        local dmgCountdown = countdown or 0
        local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, self, dmgAmount, dmgFlags, source, dmgCountdown)
        if pre == false then
            return false
        end
        if self:IsInvincible() or self:GetDamageCooldown() > 0 then
            return false
        end
        local res = MockIsaac.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, self.Type, self, dmgAmount, dmgFlags, source, dmgCountdown)
        if res == false then
            return false
        elseif type(res) == "table" and res.Damage ~= nil then
            dmgAmount = res.Damage
        end
        -- Real Isaac applies damage i-frames before firing MC_POST_ENTITY_TAKE_DMG.
        if (dmgFlags & DamageFlag.DAMAGE_FAKE) == 0 then
            self._invulnFrames = math.max(self._invulnFrames or 0, 60)
        end
        MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, self.Type, self, dmgAmount, dmgFlags, source, dmgCountdown)
        return true
    end
    function EntityPlayerMT:GetPill(slot) return self._pills[slot or 0] or 0 end
    function EntityPlayerMT:SetPill(slot, color) self._pills[slot or 0] = color or 0 end
    function EntityPlayerMT:GetCard(slot) return self._cards[slot or 0] or 0 end
    function EntityPlayerMT:AddCard(cardId) self._cards[0] = cardId end
    function EntityPlayerMT:SetCard(slot, cardId) self._cards[slot or 0] = cardId or 0 end
    function EntityPlayerMT:IsDead() return self._dead end
    function EntityPlayerMT:IsCoopGhost() return false end
    function EntityPlayerMT:AnimateCollectible(id) self._lastAnimatedCollectible = id end
    function EntityPlayerMT:UseActiveItem(id, useFlags, slot)
        return MockIsaac.FireCallback(ModCallbacks.MC_USE_ITEM, id, id, self:GetCollectibleRNG(id), self, useFlags or 0, slot or ActiveSlot.SLOT_PRIMARY, 0)
    end
    function EntityPlayerMT:UsePill(effect, color, flags)
        local cancel = MockIsaac.FireCallback(ModCallbacks.MC_PRE_USE_PILL, effect, effect, color or 0, self, flags or 0)
        if cancel == true then
            return false
        end
        MockIsaac.FireCallback(ModCallbacks.MC_USE_PILL, effect, effect, self, flags or 0, color or 0)
        return true
    end
    function EntityPlayerMT:UseCard(card, flags)
        local cancel = MockIsaac.FireCallback(ModCallbacks.MC_PRE_USE_CARD, card, card, self, flags or 0)
        if cancel == true then
            return false
        end
        MockIsaac.FireCallback(ModCallbacks.MC_USE_CARD, card, card, self, flags or 0)
        return true
    end
    function EntityPlayerMT:AddBlueFlies(amount, pos, target)
        local count = math.max(0, math.floor(amount or 0))
        local lastFly = nil
        local spawnPos = pos or self.Position or VectorCtor(0, 0)
        for _ = 1, count do
            local fly = {
                Type = EntityType.ENTITY_FAMILIAR,
                Variant = FamiliarVariant.BLUE_FLY,
                SubType = 0,
                Position = VectorCtor(spawnPos.X, spawnPos.Y),
                Velocity = VectorCtor(0, 0),
                SpawnerEntity = self,
                Player = self,
                Target = target,
                InitSeed = allocSeed(),
                Index = allocIndex(),
                _data = {},
                _sprite = SpriteCtor(),
                _removed = false,
                GetData = function(f) return f._data end,
                GetSprite = function(f) return f._sprite end,
                ToFamiliar = function(f) return f end,
                Exists = function(f) return not f._removed end,
                Remove = function(f)
                    f._removed = true
                    for i, e in ipairs(state.entities) do
                        if e == f then
                            table.remove(state.entities, i)
                            break
                        end
                    end
                end,
            }
            table.insert(state.entities, fly)
            lastFly = fly
        end
        return lastFly
    end
    function EntityPlayerMT:GetNumBlueFlies()
        local count = 0
        for _, e in ipairs(state.entities) do
            if not e._removed
                and e.Type == EntityType.ENTITY_FAMILIAR
                and e.Variant == FamiliarVariant.BLUE_FLY
                and (e.SpawnerEntity == self or e.Player == self) then
                count = count + 1
            end
        end
        return count
    end
    function EntityPlayerMT:HasEntityFlags(flag) return ((self.EntityFlags or 0) & flag) == flag end
    function EntityPlayerMT:AddEntityFlags(flag) self.EntityFlags = (self.EntityFlags or 0) | flag end
    function EntityPlayerMT:ClearEntityFlags(flag) self.EntityFlags = (self.EntityFlags or 0) & (~flag) end
    function EntityPlayerMT:GetBagOfCraftingContent()
        local copy = {}
        for i, v in ipairs(self._bagContent or {}) do
            copy[i] = v
        end
        return copy
    end
    function EntityPlayerMT:SetBagOfCraftingContent(tbl)
        local copy = {}
        if type(tbl) == "table" then
            for i, v in ipairs(tbl) do
                copy[i] = v
            end
        end
        self._bagContent = copy
    end
    function EntityPlayerMT:GetBagOfCraftingOutput()
        return self._bagOutput or 0
    end
    function EntityPlayerMT:SetBagOfCraftingOutput(itemId)
        self._bagOutput = itemId or 0
    end
    _G.EntityPlayer = EntityPlayerMT

    local EntityPickupMT = {}
    EntityPickupMT.__index = EntityPickupMT
    function EntityPickupMT:GetData() return self._data end
    function EntityPickupMT:GetSprite() return self._sprite end
    function EntityPickupMT:ToPickup() return self end
    function EntityPickupMT:IsShopItem() return self.Price ~= nil and self.Price ~= 0 end
    function EntityPickupMT:IsDead() return self._dead == true or self._removed == true end
    function EntityPickupMT:Exists() return not self._removed end
    function EntityPickupMT:Remove()
        self._removed = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
    end
    function EntityPickupMT:Morph(eType, variant, subType, keepPrice, keepSeed, ignoreModifiers)
        if not ignoreModifiers then
            -- Real REPENTOGON fires MC_PRE_PICKUP_MORPH with no optional filter parameter (param = nil).
            local res = MockIsaac.FireCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, nil, self, eType, variant, subType, keepPrice, keepSeed, ignoreModifiers)
            if res == false then
                return false
            elseif type(res) == "table" then
                eType = res[1] or eType
                variant = res[2] or variant
                subType = res[3] or subType
            end
        end
        self.Type = eType or self.Type
        self.Variant = variant or self.Variant
        self.SubType = subType ~= nil and subType or self.SubType
        if not keepPrice then
            self.Price = 0
        end
        return true
    end
    function EntityPickupMT:TriggerTheresOptionsPickup()
        local group = self.OptionsPickupIndex or 0
        if group == 0 then
            return
        end
        local toRemove = {}
        for _, ent in ipairs(state.entities) do
            if ent ~= self and not ent._removed and ent.Type == EntityType.ENTITY_PICKUP
                and (ent.OptionsPickupIndex or 0) == group then
                toRemove[#toRemove + 1] = ent
            end
        end
        for _, ent in ipairs(toRemove) do
            ent:Remove()
        end
    end
    _G.EntityPickup = EntityPickupMT

    local EntityFamiliarMT = {}
    EntityFamiliarMT.__index = EntityFamiliarMT
    function EntityFamiliarMT:GetData() return self._data end
    function EntityFamiliarMT:GetSprite() return self._sprite end
    function EntityFamiliarMT:ToFamiliar() return self end
    function EntityFamiliarMT:Exists() return not self._removed end
    function EntityFamiliarMT:IsDead() return self._dead == true end
    function EntityFamiliarMT:GetMultiplier()
        if self._cachedMultiplier == nil then
            self._cachedMultiplier = MockIsaac.TriggerFamiliarMultiplier(self, 1.0)
        end
        return self._cachedMultiplier
    end
    function EntityFamiliarMT:InvalidateCachedMultiplier()
        self._cachedMultiplier = nil
    end
    function EntityFamiliarMT:TakeDamage(amount, flags, source, countdown)
        local dmgAmount = amount or 0
        local dmgFlags = flags or 0
        local dmgCountdown = countdown or 0
        local res = MockIsaac.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, self.Type, self, dmgAmount, dmgFlags, source, dmgCountdown)
        if res == false then
            return false
        elseif type(res) == "table" and res.Damage ~= nil then
            dmgAmount = res.Damage
        end
        self.HitPoints = math.max(0, (self.HitPoints or 1) - dmgAmount)
        MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, self.Type, self, dmgAmount, dmgFlags, source, dmgCountdown)
        if self.HitPoints <= 0 and not self._removed then
            self._dead = true
            MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_KILL, self.Type, self)
            self:Remove()
        end
        return true
    end
    function EntityFamiliarMT:Remove()
        if self._removed then
            return
        end
        self._removed = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
        MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, self.Type, self)
    end
    _G.EntityFamiliar = EntityFamiliarMT

    local EntityTearMT = {}
    EntityTearMT.__index = EntityTearMT
    function EntityTearMT:GetData() return self._data end
    function EntityTearMT:ToTear() return self end
    function EntityTearMT:Exists() return not self._removed end
    function EntityTearMT:HasTearFlags(flag)
        if type(self.TearFlags) == "table" and self.TearFlags._isBitSet128 then
            local fl = (type(flag) == "table" and flag._isBitSet128) and flag or _G.BitSet128(flag or 0, 0)
            return (self.TearFlags & fl) == fl
        end
        return (self.TearFlags & flag) == flag
    end
    function EntityTearMT:AddTearFlags(flag) self.TearFlags = self.TearFlags | flag end
    function EntityTearMT:ClearTearFlags(flag) self.TearFlags = self.TearFlags & (~flag) end
    function EntityTearMT:Remove()
        self._removed = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
    end
    _G.EntityTear = EntityTearMT

    local EntityNPCMT = {}
    EntityNPCMT.__index = EntityNPCMT
    function EntityNPCMT:GetData() return self._data end
    function EntityNPCMT:ToNPC() return self end
    function EntityNPCMT:Exists() return not self._removed end
    function EntityNPCMT:IsBoss() return self._isBoss == true end
    function EntityNPCMT:IsDead() return self._dead == true end
    function EntityNPCMT:IsFlying() return self._isFlying == true end
    function EntityNPCMT:IsVulnerableEnemy() return not self._dead end
    function EntityNPCMT:IsActiveEnemy() return not self._dead end
    function EntityNPCMT:HasEntityFlags(flag) return ((self.EntityFlags or 0) & flag) == flag end
    function EntityNPCMT:AddEntityFlags(flag) self.EntityFlags = (self.EntityFlags or 0) | flag end
    function EntityNPCMT:ClearEntityFlags(flag) self.EntityFlags = (self.EntityFlags or 0) & (~flag) end
    local function setStatus(npc, key, flag, info)
        -- Real Isaac ignores status effects when FLAG_NO_STATUS_EFFECTS is set (e.g. Dark Esau).
        if npc:HasEntityFlags(EntityFlag.FLAG_NO_STATUS_EFFECTS) then
            return
        end
        npc:AddEntityFlags(flag)
        npc._statusEffects = npc._statusEffects or {}
        npc._statusEffects[key] = info
    end
    function EntityNPCMT:AddFreeze(source, duration)
        setStatus(self, "freeze", EntityFlag.FLAG_FREEZE, { source = source, duration = duration or 0 })
    end
    function EntityNPCMT:AddConfusion(source, duration, isIgnoreBosses)
        setStatus(self, "confusion", EntityFlag.FLAG_CONFUSION, { source = source, duration = duration or 0, isIgnoreBosses = isIgnoreBosses == true })
    end
    function EntityNPCMT:AddSlowing(source, duration, slowValue, color)
        setStatus(self, "slow", EntityFlag.FLAG_SLOW, { source = source, duration = duration or 0, slowValue = slowValue, color = color })
    end
    function EntityNPCMT:AddBurn(source, duration, damage)
        setStatus(self, "burn", EntityFlag.FLAG_BURN, { source = source, duration = duration or 0, damage = damage or 0 })
    end
    function EntityNPCMT:AddPoison(source, duration, damage)
        setStatus(self, "poison", EntityFlag.FLAG_POISON, { source = source, duration = duration or 0, damage = damage or 0 })
    end
    function EntityNPCMT:AddFear(source, duration)
        setStatus(self, "fear", EntityFlag.FLAG_FEAR, { source = source, duration = duration or 0 })
    end
    function EntityNPCMT:AddCharmed(source, duration)
        setStatus(self, "charmed", EntityFlag.FLAG_CHARM, { source = source, duration = duration or 0 })
    end
    function EntityNPCMT:TakeDamage(amount, flags, source, countdown, extraSource)
        local dmgAmount = amount or 0
        local dmgFlags = flags or 0
        local dmgCountdown = countdown or 0
        self._lastDamageAmount = dmgAmount
        self._lastDamageFlags = dmgFlags
        self._lastDamageSource = source
        self._lastDamageCountdown = dmgCountdown
        local res = MockIsaac.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, self.Type, self, dmgAmount, dmgFlags, source, dmgCountdown, extraSource)
        if res == false then
            return false
        elseif type(res) == "table" then
            if res.Damage ~= nil then
                dmgAmount = res.Damage
            end
            if res.DamageFlags ~= nil then
                dmgFlags = res.DamageFlags
            end
            if res.DamageCountdown ~= nil then
                dmgCountdown = res.DamageCountdown
            end
            self._lastDamageAmount = dmgAmount
            self._lastDamageFlags = dmgFlags
            self._lastDamageCountdown = dmgCountdown
        end
        self.HitPoints = math.max(0, self.HitPoints - dmgAmount)
        MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, self.Type, self, dmgAmount, dmgFlags, source, dmgCountdown, extraSource)
        if self.HitPoints <= 0 and not self._dead then
            self:Kill()
        end
        return true
    end
    function EntityNPCMT:Kill()
        self._dead = true
        MockIsaac.FireCallback(ModCallbacks.MC_POST_NPC_DEATH, self.Type, self)
        MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_KILL, self.Type, self)
    end
    function EntityNPCMT:Remove()
        self._removed = true
        self._dead = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
    end
    _G.EntityNPC = EntityNPCMT

    local EntityLaserMT = {}
    EntityLaserMT.__index = EntityLaserMT
    function EntityLaserMT:GetData() return self._data end
    function EntityLaserMT:GetSprite() return self._sprite end
    function EntityLaserMT:ToLaser() return self end
    function EntityLaserMT:Exists() return not self._removed end
    function EntityLaserMT:HasEntityFlags(flag) return ((self.EntityFlags or 0) & flag) == flag end
    function EntityLaserMT:AddEntityFlags(flag) self.EntityFlags = (self.EntityFlags or 0) | flag end
    function EntityLaserMT:HasTearFlags(flag) return ((self.TearFlags or 0) & flag) == flag end
    function EntityLaserMT:AddTearFlags(flag) self.TearFlags = (self.TearFlags or 0) | flag end
    function EntityLaserMT:SetTimeout(t) self.Timeout = t end
    function EntityLaserMT:GetTimeout() return self.Timeout end
    function EntityLaserMT:SetMaxDistance(d) self.MaxDistance = d end
    function EntityLaserMT:RecalculateSamplesNextUpdate() self._recalcSamplesCalled = true end
    function EntityLaserMT:IsActive() return not self._removed and (self.Timeout == nil or self.Timeout > 0 or self.Timeout == -1) end
    function EntityLaserMT:Remove()
        self._removed = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
    end
    EntityLaserMT.ShootAngle = function(variant, pos, angle, timeout, posOffset, spawner)
        return MockIsaac.SpawnLaser(variant, pos, angle, spawner, {
            timeout = timeout,
            posOffset = posOffset,
        })
    end
    _G.EntityLaser = EntityLaserMT

    local EntitySlotMT = {}
    EntitySlotMT.__index = EntitySlotMT
    function EntitySlotMT:GetData() return self._data end
    function EntitySlotMT:GetSprite() return self._sprite end
    function EntitySlotMT:ToSlot() return self end
    function EntitySlotMT:Exists() return not self._removed end
    function EntitySlotMT:GetState() return self.State or 0 end
    function EntitySlotMT:SetState(s) self.State = s or 0 end
    function EntitySlotMT:GetTouch() return self.Touch or 0 end
    function EntitySlotMT:GetPrizeType() return self.PrizeType or 0 end
    function EntitySlotMT:SetPrizeType(p) self.PrizeType = p or 0 end
    function EntitySlotMT:Remove()
        self._removed = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
    end
    _G.EntitySlot = EntitySlotMT

    local EntityProjectileMT = {}
    EntityProjectileMT.__index = EntityProjectileMT
    function EntityProjectileMT:GetData() return self._data end
    function EntityProjectileMT:ToProjectile() return self end
    function EntityProjectileMT:Exists() return not self._removed end
    function EntityProjectileMT:HasEntityFlags(flag) return ((self.EntityFlags or 0) & flag) == flag end
    function EntityProjectileMT:AddEntityFlags(flag) self.EntityFlags = (self.EntityFlags or 0) | flag end
    function EntityProjectileMT:HasProjectileFlags(flag) return ((self.ProjectileFlags or 0) & flag) == flag end
    function EntityProjectileMT:AddProjectileFlags(flag) self.ProjectileFlags = (self.ProjectileFlags or 0) | flag end
    function EntityProjectileMT:Die()
        self._dieCalls = (self._dieCalls or 0) + 1
        self:Remove()
    end
    function EntityProjectileMT:Remove()
        self._removed = true
        for i, e in ipairs(state.entities) do
            if e == self then
                table.remove(state.entities, i)
                break
            end
        end
    end
    _G.EntityProjectile = EntityProjectileMT

    -- ItemPool, Room, Level, Game singletons
    local itemPoolObj = {
        GetCollectible = function(self, poolType, decrease, seed, defaultItem)
            state.lastPool = poolType
            local chosen = defaultItem or CollectibleType.COLLECTIBLE_BREAKFAST
            local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_GET_COLLECTIBLE, nil, poolType, decrease, seed)
            if type(pre) == "number" then
                chosen = pre
            end
            local post = MockIsaac.FireCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, nil, chosen, poolType, decrease, seed)
            if type(post) == "number" then
                chosen = post
            end
            return chosen
        end,
        AddRoomBlacklist = function(_, id)
            state.poolBlacklist[id] = true
        end,
        RemoveCollectible = function(_, id)
            state.poolBlacklist[id] = true
            return true
        end,
        GetPoolForRoom = function(_, roomType)
            if roomType == RoomType.ROOM_DEVIL then return ItemPoolType.POOL_DEVIL end
            if roomType == RoomType.ROOM_ANGEL then return ItemPoolType.POOL_ANGEL end
            if roomType == RoomType.ROOM_SHOP then return ItemPoolType.POOL_SHOP end
            if roomType == RoomType.ROOM_SECRET then return ItemPoolType.POOL_SECRET end
            if roomType == RoomType.ROOM_ULTRASECRET then return ItemPoolType.POOL_ULTRA_SECRET end
            if roomType == RoomType.ROOM_LIBRARY then return ItemPoolType.POOL_LIBRARY end
            if roomType == RoomType.ROOM_CURSE then return ItemPoolType.POOL_CURSE end
            if roomType == RoomType.ROOM_PLANETARIUM then return ItemPoolType.POOL_PLANETARIUM end
            if roomType == RoomType.ROOM_BOSS then return ItemPoolType.POOL_BOSS end
            return ItemPoolType.POOL_TREASURE
        end,
        GetLastPool = function()
            return state.lastPool
        end,
        GetSeed = function()
            return 12345
        end,
        GetCollectiblesFromPool = function(_, poolType)
            local list = state.poolItems[poolType]
            if not list then
                return {}
            end
            local out = {}
            for _, item in ipairs(list) do
                local id = (type(item) == "table") and (item.itemID or item.ItemID) or item
                if id == nil or not state.poolBlacklist[id] then
                    if type(item) == "number" then
                        out[#out + 1] = {
                            itemID = item,
                            initialWeight = 1.0,
                            weight = 1.0,
                            decreaseBy = 1.0,
                            removeOn = 0.1,
                            isUnlocked = true,
                        }
                    elseif type(item) == "table" then
                        out[#out + 1] = item
                    end
                end
            end
            return out
        end,
    }
    _G.ItemPool = itemPoolObj

    local roomObj = {
        GetType = function() return state.roomType end,
        SetType = function(_, rt) state.roomType = rt end,
        GetBossID = function() return state.roomBossId end,
        SetBossID = function(_, id) state.roomBossId = id end,
        IsClear = function() return state.roomClear end,
        SetClear = function(_, c) state.roomClear = c == true end,
        IsFirstVisit = function() return state.roomFirstVisit end,
        GetDecorationSeed = function() return 4242 end,
        GetSpawnSeed = function() return 4243 end,
        GetFrameCount = function() return state.frameCount end,
        GetCenterPos = function() return VectorCtor(320, 280) end,
        GetTopLeftPos = function() return VectorCtor(60, 140) end,
        GetBottomRightPos = function() return VectorCtor(580, 420) end,
        GetDoor = function(_, slot) return state.doors[slot] end,
        FindFreePickupSpawnPosition = function(_, pos) return VectorCtor(pos.X, pos.Y) end,
        GetGridSize = function() return 135 end,
        GetGridWidth = function() return 15 end,
        GetGridHeight = function() return 9 end,
        GetGridPosition = function(_, idx)
            local w = 15
            local col = idx % w
            local row = math.floor(idx / w)
            return VectorCtor(40 + col * 40, 120 + row * 40)
        end,
        GetGridIndex = function(_, pos)
            if not pos then
                return -1
            end
            local col = math.floor((pos.X - 40) / 40 + 0.5)
            local row = math.floor((pos.Y - 120) / 40 + 0.5)
            return row * 15 + col
        end,
        GetGridEntity = function(_, idx)
            return state.gridEntities[idx]
        end,
        GetGridEntityFromPos = function(self, pos)
            if not pos then
                return nil
            end
            return state.gridEntities[self:GetGridIndex(pos)]
        end,
        GetGridCollisionAtPos = function(self, pos)
            local grid = self:GetGridEntityFromPos(pos)
            if grid == nil then
                return GridCollisionClass.COLLISION_NONE
            end
            return grid.CollisionClass or GridCollisionClass.COLLISION_NONE
        end,
        SpawnGridEntity = function() return true end,
        DestroyGrid = function(_, idx, immediate)
            local grid = state.gridEntities[idx]
            if not grid then
                return false
            end
            grid.State = 1000
            grid.CollisionClass = GridCollisionClass.COLLISION_NONE
            grid._destroyed = true
            grid._destroyedImmediate = immediate == true
            return true
        end,
        GetEntities = function() return state.entities end,
        GetRenderScrollOffset = function()
            return VectorCtor(state.renderScrollOffset.X, state.renderScrollOffset.Y)
        end,
        GetRenderMode = function()
            return state.renderMode
        end,
    }
    _G.Room = roomObj

    local levelObj = {
        GetStage = function() return state.stage end,
        GetStageType = function() return state.stageType end,
        SetStage = function(_, s, st)
            state.stage = s
            state.stageType = st or state.stageType
        end,
        GetCurrentRoomIndex = function() return state.roomIndex end,
        ChangeRoom = function(_, idx) state.roomIndex = idx end,
        GetCurrentRoomDesc = function()
            return { SafeGridIndex = state.roomIndex, ListIndex = state.roomIndex, Data = { Type = state.roomType } }
        end,
        GetAbsoluteStageName = function() return "Stage " .. tostring(state.stage) end,
        GetDimension = function() return state.dimension end,
        IsAscent = function() return false end,
        GetCurses = function() return state.curses end,
        AddCurse = function(_, curse) state.curses = state.curses | (curse or 0) end,
        RemoveCurses = function(_, curses)
            if curses == nil then
                state.curses = 0
            else
                state.curses = state.curses & (~curses)
            end
        end,
    }
    _G.Level = levelObj

    local gameInstance = {
        Difficulty = 0,
        GetLevel = function() return levelObj end,
        GetRoom = function() return roomObj end,
        GetHUD = function() return hudObj end,
        GetItemPool = function() return itemPoolObj end,
        GetNumPlayers = function() return #state.players end,
        GetPlayer = function(_, idx) return state.players[(idx or 0) + 1] end,
        GetFrameCount = function() return state.frameCount end,
        GetSeeds = function()
            return {
                GetStartSeed = function() return 987654321 end,
                GetStartSeedString = function() return "APEX TEST" end,
                IsCustomRun = function() return false end,
            }
        end,
        IsGreedMode = function() return state.greedMode end,
        GetVictoryLap = function() return 0 end,
        AddEncounteredBoss = function() end,
        ShakeScreen = function() end,
        Darken = function() end,
        BombExplosionEffects = function() end,
        Spawn = function(_, eType, variant, pos, vel, spawner, subType, seed)
            if eType == EntityType.ENTITY_PICKUP then
                return MockIsaac.SpawnPickup(variant, subType, pos, { velocity = vel, spawner = spawner, seed = seed })
            elseif eType == EntityType.ENTITY_FAMILIAR then
                return MockIsaac.SpawnFamiliar(variant, subType, pos, spawner, { velocity = vel, seed = seed })
            elseif eType == EntityType.ENTITY_TEAR then
                -- Real Isaac.Spawn(ENTITY_TEAR) defaults Height to -5 (near floor) unless explicitly raised.
                return MockIsaac.SpawnTear(pos, vel, spawner, { variant = variant, subType = subType, seed = seed, height = -5 })
            elseif eType == EntityType.ENTITY_PROJECTILE then
                return MockIsaac.SpawnProjectile(pos, vel, spawner, { variant = variant, subType = subType, seed = seed })
            elseif eType == EntityType.ENTITY_LASER then
                return MockIsaac.SpawnLaser(variant, pos, 0, spawner, { subType = subType, seed = seed })
            elseif eType == EntityType.ENTITY_SLOT then
                return MockIsaac.SpawnSlot(variant, pos, { subType = subType, seed = seed })
            elseif eType == EntityType.ENTITY_EFFECT then
                local fx = MockIsaac.SpawnEffect(variant, pos, spawner, { velocity = vel, subType = subType, seed = seed })
                -- Real Isaac.Spawn(ENTITY_EFFECT) returns base Entity userdata (no .Scale/.Timeout/:SetTimeout without :ToEffect()).
                local baseProxy = setmetatable({ _effect = fx }, {
                    __index = function(self, k)
                        if k == "Scale" or k == "Timeout" or k == "SetTimeout" then
                            return nil
                        end
                        if k == "ToEffect" then
                            return function()
                                return self._effect
                            end
                        end
                        return self._effect[k]
                    end,
                    __newindex = function(self, k, v)
                        if k == "Scale" or k == "Timeout" then
                            error("LuaBridge base Entity has no field '" .. tostring(k) .. "' (call :ToEffect() first)", 2)
                        end
                        self._effect[k] = v
                    end,
                })
                return baseProxy
            elseif eType == EntityType.ENTITY_POOP then
                return MockIsaac.SpawnEntityPoop(variant, pos, spawner, { velocity = vel, subType = subType, seed = seed })
            elseif eType >= 10 and eType < 1000 then
                return MockIsaac.AddEnemy(eType, variant, pos, 20, { velocity = vel, subType = subType, seed = seed })
            end
            local e = {
                Type = eType,
                Variant = variant or 0,
                SubType = subType or 0,
                Position = pos or VectorCtor(0, 0),
                Velocity = vel or VectorCtor(0, 0),
                SpawnerEntity = spawner,
                InitSeed = seed or allocSeed(),
                Index = allocIndex(),
                _data = {},
                _sprite = SpriteCtor(),
                _removed = false,
                GetData = function(self) return self._data end,
                GetSprite = function(self) return self._sprite end,
                Exists = function(self) return not self._removed end,
                Remove = function(self)
                    self._removed = true
                    for i, ent in ipairs(state.entities) do
                        if ent == self then
                            table.remove(state.entities, i)
                            break
                        end
                    end
                end,
            }
            table.insert(state.entities, e)
            return e
        end,
    }
    _G.Game = setmetatable({}, {
        __call = function()
            return gameInstance
        end,
    })

    -- Isaac namespace
    local itemConfigObj = {
        GetCollectible = function(_, id)
            return state.itemsById[id]
        end,
        GetCollectibles = function()
            return {
                Size = CollectibleType.NUM_COLLECTIBLES + 34,
            }
        end,
    }

    _G.Isaac = {
        GetItemIdByName = function(name)
            return state.itemsByName[name] or -1
        end,
        GetGiantBookIdByName = function(name)
            return state.giantBooksByName[name] or -1
        end,
        GetSoundIdByName = function(name)
            return state.soundsByName[name] or -1
        end,
        GetItemConfig = function()
            return itemConfigObj
        end,
        Spawn = function(eType, variant, subType, pos, vel, spawner)
            return gameInstance:Spawn(eType, variant, pos, vel, spawner, subType)
        end,
        GetRoomEntities = function()
            return state.entities
        end,
        FindByType = function(eType, variant, subType)
            local out = {}
            for _, e in ipairs(state.entities) do
                if (eType == nil or eType < 0 or e.Type == eType)
                    and (variant == nil or variant < 0 or e.Variant == variant)
                    and (subType == nil or subType < 0 or e.SubType == subType) then
                    table.insert(out, e)
                end
            end
            return out
        end,
        FindInRadius = function(pos, radius)
            local out = {}
            for _, e in ipairs(state.entities) do
                if e.Position and e.Position:Distance(pos) <= radius then
                    table.insert(out, e)
                end
            end
            return out
        end,
        GetPlayer = function(idx)
            return state.players[(idx or 0) + 1]
        end,
        GetNumPlayers = function()
            return #state.players
        end,
        GetFrameCount = function()
            return state.frameCount
        end,
        GetScreenWidth = function() return 480 end,
        GetScreenHeight = function() return 270 end,
        WorldToScreen = function(pos) return VectorCtor(pos.X, pos.Y) end,
        GetTextWidth = function(s) return #(s or "") * 6 end,
        RenderText = function() end,
        RenderScaledText = function() end,
        DebugString = function(s) table.insert(state.debugLogs, tostring(s)) end,
        ConsoleOutput = function(s) table.insert(state.debugLogs, tostring(s)) end,
        SaveModData = function(mod, data) state.modData[mod.Name] = data end,
        LoadModData = function(mod) return state.modData[mod.Name] or "" end,
        HasModData = function(mod) return state.modData[mod.Name] ~= nil end,
        RemoveModData = function(mod) state.modData[mod.Name] = nil end,
        GetRandomPosition = function() return VectorCtor(320, 280) end,
    }

    _G.GetPtrHash = function(entity)
        if entity == nil then
            return 0
        end
        if type(entity) == "table" then
            if entity._ptrHash ~= nil then
                return entity._ptrHash
            end
            if type(entity.Index) == "number" then
                return entity.Index
            end
        end
        return 0
    end

    -- RegisterMod
    _G.RegisterMod = function(name, apiVersion)
        local mod = {
            Name = name,
            APIVersion = apiVersion,
        }
        local function addCb(self, callbackId, priority, fn, param)
            state.callbacks[callbackId] = state.callbacks[callbackId] or {}
            state.nextCallbackSeq = (state.nextCallbackSeq or 0) + 1
            table.insert(state.callbacks[callbackId], {
                mod = self,
                fn = fn,
                param = param,
                priority = priority or 0,
                seq = state.nextCallbackSeq,
            })
            table.sort(state.callbacks[callbackId], function(a, b)
                if a.priority ~= b.priority then
                    return a.priority < b.priority
                end
                return a.seq < b.seq
            end)
        end
        function mod:AddCallback(callbackId, fn, param)
            addCb(self, callbackId, 0, fn, param)
        end
        function mod:AddPriorityCallback(callbackId, priority, fn, param)
            addCb(self, callbackId, priority, fn, param)
        end
        function mod:RemoveCallback(callbackId, fn)
            local list = state.callbacks[callbackId]
            if not list then return end
            for i = #list, 1, -1 do
                if list[i].fn == fn then
                    table.remove(list, i)
                end
            end
        end
        function mod:SaveData(data) Isaac.SaveModData(self, data) end
        function mod:LoadData() return Isaac.LoadModData(self) end
        function mod:HasData() return Isaac.HasModData(self) end
        function mod:RemoveData() Isaac.RemoveModData(self) end
        return mod
    end

    MockIsaac._allocSeed = allocSeed
    MockIsaac._allocIndex = allocIndex
    return MockIsaac
end

function MockIsaac.SetRepentogonEnabled(enabled)
    if enabled then
        _G.REPENTOGON = true
    else
        _G.REPENTOGON = nil
    end
end

function MockIsaac.GetProfile()
    return state.profile
end

function MockIsaac.SetGreedMode(enabled)
    state.greedMode = enabled == true
end

function MockIsaac.SetDimension(dim)
    state.dimension = dim or 0
end

function MockIsaac.SetCurses(mask)
    state.curses = mask or 0
end

function MockIsaac.SetRenderScrollOffset(vec)
    if vec == nil then
        state.renderScrollOffset = Vector(0, 0)
    else
        state.renderScrollOffset = Vector(vec.X or 0, vec.Y or 0)
    end
end

function MockIsaac.SetRenderMode(mode)
    state.renderMode = mode ~= nil and mode or RenderMode.RENDER_NORMAL
end

function MockIsaac.SetDoor(slot, pos)
    if pos == nil then
        state.doors[slot] = nil
    else
        state.doors[slot] = { Slot = slot, Position = pos }
    end
end

function MockIsaac.SetGridEntity(idxOrPos, gridType, opts)
    opts = opts or {}
    local room = Game():GetRoom()
    local idx = (type(idxOrPos) == "number") and idxOrPos or room:GetGridIndex(idxOrPos)
    if gridType == nil then
        state.gridEntities[idx] = nil
        return nil
    end
    local defaultCollision = GridCollisionClass.COLLISION_SOLID
    if gridType == GridEntityType.GRID_PIT then
        defaultCollision = GridCollisionClass.COLLISION_PIT
    elseif gridType == GridEntityType.GRID_WALL then
        defaultCollision = GridCollisionClass.COLLISION_WALL
    elseif gridType == GridEntityType.GRID_NULL or gridType == GridEntityType.GRID_DECORATION then
        defaultCollision = GridCollisionClass.COLLISION_NONE
    end
    local isRockType = gridType == GridEntityType.GRID_ROCK
        or gridType == GridEntityType.GRID_ROCKB
        or gridType == GridEntityType.GRID_ROCKT
        or gridType == GridEntityType.GRID_ROCK_BOMB
        or gridType == GridEntityType.GRID_ROCK_ALT
        or gridType == GridEntityType.GRID_ROCK_SS
        or gridType == GridEntityType.GRID_ROCK_SPIKED
        or gridType == GridEntityType.GRID_ROCK_ALT2
        or gridType == GridEntityType.GRID_ROCK_GOLD
    local grid = {
        Desc = { Type = gridType, Variant = opts.variant or 0 },
        State = opts.state or 0,
        CollisionClass = opts.collisionClass ~= nil and opts.collisionClass or defaultCollision,
        Position = room:GetGridPosition(idx),
        GetType = function(self) return self.Desc.Type end,
        GetVariant = function(self) return self.Desc.Variant or 0 end,
        GetGridIndex = function() return idx end,
        GetSaveState = function(self) return { State = self.State } end,
        ToRock = function(self)
            if isRockType then
                return self
            end
            return nil
        end,
    }
    state.gridEntities[idx] = grid
    return grid
end

function MockIsaac.SetPoolItems(poolType, items)
    state.poolItems[poolType] = items
end

function MockIsaac.RegisterCollectibleConfig(id, cfg)
    local tags = cfg.Tags or 0
    local isAvail = (cfg.Available ~= false)
    local entry = {
        ID = id,
        Type = cfg.Type ~= nil and cfg.Type or ItemType.ITEM_PASSIVE,
        Name = cfg.Name or ("Item " .. tostring(id)),
        Description = cfg.Description or "",
        Quality = cfg.Quality or 0,
        MaxCharges = cfg.MaxCharges or 0,
        ChargeType = cfg.ChargeType or 0,
        Hidden = cfg.Hidden == true,
        Tags = tags,
        HasTags = function(self, mask)
            return (self.Tags & mask) == mask
        end,
        IsAvailable = function()
            return isAvail
        end,
        IsCollectible = function()
            return true
        end,
    }
    state.itemsById[id] = entry
    return entry
end

function MockIsaac.CreatePlayer(playerType, opts)
    opts = opts or {}
    local controllerIndex = opts.controllerIndex or #state.players
    local dropRng = _G.RNG()
    dropRng:SetSeed(opts.seed or MockIsaac._allocSeed(), 35)
    local player = setmetatable({
        Type = EntityType.ENTITY_PLAYER,
        Variant = 0,
        SubType = 0,
        _playerType = playerType or PlayerType.PLAYER_ISAAC,
        _name = opts.name or "Isaac",
        _controllerIndex = controllerIndex,
        ControllerIndex = controllerIndex,
        _data = {},
        _collectibles = {},
        _innateCollectibles = opts.innateCollectibles or {},
        _collectibleHistory = {},
        _itemRngs = {},
        _dropRng = dropRng,
        _bagOutput = opts.bagOutput or 0,
        _hearts = opts.hearts ~= nil and opts.hearts or 6,
        _maxHearts = opts.maxHearts ~= nil and opts.maxHearts or 6,
        _soulHearts = opts.soulHearts or 0,
        _boneHearts = opts.boneHearts or 0,
        _coins = opts.coins or 0,
        _maxCoins = opts.maxCoins or 99,
        _bombs = opts.bombs or 1,
        _keys = opts.keys or 1,
        _activeItems = opts.activeItems or {},
        _activeCharges = opts.activeCharges or {},
        _batteryCharges = opts.batteryCharges or {},
        _maxCharges = opts.maxCharges or {},
        _cards = opts.cards or {},
        _pills = opts.pills or {},
        _invincible = opts.invincible == true,
        _damageCooldown = opts.damageCooldown,
        _bagContent = (function()
            local copy = {}
            if type(opts.bagContent) == "table" then
                for i, v in ipairs(opts.bagContent) do
                    copy[i] = v
                end
            end
            return copy
        end)(),
        _effects = (function()
            local effectCounts = {}
            local nullEffectCounts = {}
            if opts.holyMantle and opts.holyMantle > 0 then
                effectCounts[CollectibleType.COLLECTIBLE_HOLY_MANTLE] = opts.holyMantle
            end
            return {
                _collectibleEffects = effectCounts,
                _nullEffects = nullEffectCounts,
                GetCollectibleEffectNum = function(self, id)
                    return self._collectibleEffects[id] or 0
                end,
                HasCollectibleEffect = function(self, id)
                    return (self._collectibleEffects[id] or 0) > 0
                end,
                AddCollectibleEffect = function(self, id, _addCostume, count)
                    local addCount = (count == nil) and 1 or math.max(0, count)
                    if addCount > 0 then
                        self._collectibleEffects[id] = (self._collectibleEffects[id] or 0) + addCount
                    end
                end,
                RemoveCollectibleEffect = function(self, id, count)
                    local current = self._collectibleEffects[id] or 0
                    if current <= 0 then
                        return
                    end
                    local rem = (count == nil) and 1 or math.max(0, count)
                    local nextVal = current - rem
                    if nextVal <= 0 then
                        self._collectibleEffects[id] = nil
                    else
                        self._collectibleEffects[id] = nextVal
                    end
                end,
                GetNullEffectNum = function(self, id)
                    return self._nullEffects[id] or 0
                end,
                HasNullEffect = function(self, id)
                    return (self._nullEffects[id] or 0) > 0
                end,
                AddNullEffect = function(self, id, _addCostume, count)
                    local addCount = (count == nil) and 1 or math.max(0, count)
                    if addCount > 0 then
                        self._nullEffects[id] = (self._nullEffects[id] or 0) + addCount
                    end
                end,
                RemoveNullEffect = function(self, id, count)
                    local current = self._nullEffects[id] or 0
                    if current <= 0 then
                        return
                    end
                    local rem = (count == nil) and 1 or math.max(0, count)
                    local nextVal = current - rem
                    if nextVal <= 0 then
                        self._nullEffects[id] = nil
                    else
                        self._nullEffects[id] = nextVal
                    end
                end,
            }
        end)(),
        _poopMana = opts.poopMana or 0,
        _poopSpells = opts.poopSpells or {},
        _aimDirection = opts.aimDirection or Vector(1, 0),
        _invulnFrames = 0,
        _dead = false,
        _otherTwin = nil,
        _flippedForm = nil,
        _subPlayer = nil,
        Parent = opts.parent,
        _pendingCache = 0,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        Position = opts.position or Vector(320, 280),
        Velocity = Vector(0, 0),
        Damage = opts.damage or 3.5,
        MaxFireDelay = opts.maxFireDelay or 10,
        MoveSpeed = opts.moveSpeed or 1.0,
        Luck = opts.luck or 0,
        TearRange = opts.tearRange or 260,
        ShotSpeed = opts.shotSpeed or 1.0,
        TearFlags = 0,
    }, EntityPlayer)
    table.insert(state.players, player)
    table.insert(state.entities, player)
    return player
end

function MockIsaac.SpawnPickup(variant, subType, pos, opts)
    opts = opts or {}
    local pickup = setmetatable({
        Type = EntityType.ENTITY_PICKUP,
        Variant = variant or PickupVariant.PICKUP_COLLECTIBLE,
        SubType = subType or 0,
        Position = pos or Vector(320, 280),
        Velocity = opts.velocity or Vector(0, 0),
        SpawnerEntity = opts.spawner,
        Price = opts.price or 0,
        AutoUpdatePrice = opts.autoUpdatePrice ~= false,
        OptionsPickupIndex = opts.optionsPickupIndex or 0,
        Wait = opts.wait or 0,
        Timeout = opts.timeout or -1,
        ShopItemId = opts.shopItemId or -1,
        Touched = opts.touched or false,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
        _sprite = Sprite(),
    }, EntityPickup)
    table.insert(state.entities, pickup)
    return pickup
end

function MockIsaac.AddEnemy(entityType, variant, pos, hp, opts)
    opts = opts or {}
    local enemy = setmetatable({
        Type = entityType or EntityType.ENTITY_GAPER,
        Variant = variant or 0,
        SubType = opts.subType or 0,
        Position = pos or Vector(320, 200),
        Velocity = opts.velocity or Vector(0, 0),
        HitPoints = hp or 20,
        MaxHitPoints = opts.maxHp or hp or 20,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _isBoss = opts.isBoss == true,
        _dead = false,
        EntityFlags = opts.entityFlags or 0,
        _statusEffects = {},
        _data = {},
    }, EntityNPC)
    table.insert(state.entities, enemy)
    return enemy
end

function MockIsaac.SpawnLaser(variant, pos, angle, spawner, opts)
    opts = opts or {}
    local laser = setmetatable({
        Type = EntityType.ENTITY_LASER,
        Variant = variant or LaserVariant.THICK_RED,
        SubType = opts.subType or 0,
        Position = pos or Vector(320, 280),
        Velocity = Vector(0, 0),
        Angle = angle or 0,
        Timeout = opts.timeout ~= nil and opts.timeout or 15,
        PositionOffset = opts.posOffset or Vector(0, 0),
        MaxDistance = opts.maxDistance or 0,
        Parent = spawner,
        SpawnerEntity = spawner,
        CollisionDamage = opts.damage or (spawner and spawner.Damage) or 3.5,
        TearFlags = opts.tearFlags or 0,
        EntityFlags = opts.entityFlags or 0,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
        _sprite = Sprite(),
        _removed = false,
    }, EntityLaser)
    table.insert(state.entities, laser)
    return laser
end

function MockIsaac.SpawnSlot(variant, pos, opts)
    opts = opts or {}
    local spr = Sprite()
    if opts.anim then
        spr:Play(opts.anim, true)
    end
    local slot = setmetatable({
        Type = EntityType.ENTITY_SLOT,
        Variant = variant or SlotVariant.SLOT_MACHINE,
        SubType = opts.subType or 0,
        Position = pos or Vector(320, 280),
        Velocity = Vector(0, 0),
        State = opts.state or 0,
        Touch = opts.touch or 0,
        PrizeType = opts.prizeType or 0,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
        _sprite = spr,
        _removed = false,
    }, EntitySlot)
    table.insert(state.entities, slot)
    return slot
end

function MockIsaac.AddPoop(idxOrPos, opts)
    opts = opts or {}
    local room = Game():GetRoom()
    local idx = (type(idxOrPos) == "number") and idxOrPos or room:GetGridIndex(idxOrPos)
    local grid = MockIsaac.SetGridEntity(idx, GridEntityType.GRID_POOP, opts)
    grid.Desc.Variant = opts.variant or 0
    grid.Desc.SpawnSeed = opts.seed or MockIsaac._allocSeed()
    grid.ToPoop = function(self) return self end
    grid.Destroy = function(self, immediate)
        return room:DestroyGrid(idx, immediate)
    end
    MockIsaac.FireCallback(ModCallbacks.MC_POST_GRID_ENTITY_SPAWN, GridEntityType.GRID_POOP, grid)
    return grid
end

function MockIsaac.TriggerPoopUpdate(poop)
    if not poop then return nil end
    local variant = (type(poop.GetVariant) == "function" and poop:GetVariant()) or (poop.Desc and poop.Desc.Variant) or 0
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_GRID_ENTITY_POOP_UPDATE, variant, poop)
end

function MockIsaac.TriggerSlotUpdate(slot)
    if not slot then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_SLOT_UPDATE, slot.Variant, slot)
end

function MockIsaac.TriggerBrimstone(laser)
    if not laser then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_FIRE_BRIMSTONE, laser.Variant, laser)
end

function MockIsaac.TriggerLaserCollision(laser, collider)
    if not laser then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_LASER_COLLISION, laser.Variant, laser, collider)
end

-- TriggerPoopUpdate moved above alongside AddPoop

function MockIsaac.TriggerPlayerRevive(player)
    if not player then return false end
    local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_PLAYER_REVIVE, player.Variant or 0, player)
    if pre == false then
        return false
    end
    MockIsaac.FireCallback(ModCallbacks.MC_POST_PLAYER_REVIVE, player.Variant or 0, player)
    return true
end

function MockIsaac.TriggerShopPurchase(pickup, player, moneySpent)
    if not pickup then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_PICKUP_SHOP_PURCHASE, pickup.Variant, pickup, player, moneySpent or pickup.Price or 0)
end

function MockIsaac.TriggerDevilCalculate(chance)
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_DEVIL_CALCULATE, nil, chance)
end

function MockIsaac.SpawnFamiliar(variant, subType, pos, player, opts)
    opts = opts or {}
    local spawnPos = pos or (player and player.Position) or Vector(320, 280)
    local familiar = setmetatable({
        Type = EntityType.ENTITY_FAMILIAR,
        Variant = variant or FamiliarVariant.INCUBUS,
        SubType = subType or 0,
        Position = Vector(spawnPos.X, spawnPos.Y),
        Velocity = opts.velocity or Vector(0, 0),
        Player = player,
        SpawnerEntity = player,
        Parent = opts.parent,
        MaxHitPoints = opts.maxHp or 4,
        HitPoints = opts.hp or opts.maxHp or 4,
        OrbitDistance = opts.orbitDistance or Vector(40, 40),
        OrbitLayer = opts.orbitLayer or 0,
        SpriteScale = opts.spriteScale or Vector(1, 1),
        SizeMulti = opts.sizeMulti or Vector(1, 1),
        Color = opts.color or Color(1, 1, 1, 1),
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
        _sprite = Sprite(),
        _removed = false,
        _cachedMultiplier = nil,
    }, EntityFamiliar)
    table.insert(state.entities, familiar)
    MockIsaac.FireCallback(ModCallbacks.MC_FAMILIAR_INIT, familiar.Variant, familiar)
    return familiar
end

function MockIsaac.TriggerFamiliarMultiplier(familiar, baseMult)
    local mult = (type(baseMult) == "number") and baseMult or 1.0
    if not familiar then
        return mult
    end
    local list = state.callbacks[ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER]
    if not list then
        return mult
    end
    for _, entry in ipairs(list) do
        if entry.param == nil or familiar.Variant == nil or entry.param == familiar.Variant then
            local res = entry.fn(entry.mod, familiar, mult, familiar.Player)
            if type(res) == "number" then
                mult = res
            end
        end
    end
    return mult
end

function MockIsaac.TriggerFamiliarFireProjectile(tear, familiar)
    if not tear then return nil end
    if familiar ~= nil and tear.SpawnerEntity == nil then
        tear.SpawnerEntity = familiar
    end
    local famVariant = familiar and familiar.Variant or nil
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_FAMILIAR_FIRE_PROJECTILE, famVariant, tear)
end

function MockIsaac.TriggerFireBoneClub(knife, player)
    local club = knife
    if club == nil then
        club = {
            Type = EntityType.ENTITY_KNIFE,
            Variant = 1,
            SubType = 0,
            Position = (player and player.Position) or Vector(320, 280),
            Velocity = Vector(0, 0),
            SpawnerEntity = player,
            Parent = player,
            InitSeed = MockIsaac._allocSeed(),
            Index = MockIsaac._allocIndex(),
            _data = {},
            GetData = function(self) return self._data end,
            Exists = function() return true end,
        }
    end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_FIRE_BONE_CLUB, nil, club)
end

function MockIsaac.TriggerPickupVoided(pickup, isBlackRune)
    if not pickup then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED, pickup.Variant, pickup, isBlackRune == true)
end

function MockIsaac.TriggerEntityRemove(entity)
    if not entity then return nil end
    if not entity._removed then
        entity._removed = true
        for i, e in ipairs(state.entities) do
            if e == entity then
                table.remove(state.entities, i)
                break
            end
        end
    end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, entity.Type, entity)
end

function MockIsaac.TriggerPreChangeRoom()
    return MockIsaac.FireCallback(ModCallbacks.MC_PRE_CHANGE_ROOM)
end

function MockIsaac.TriggerPreRoomExit()
    return MockIsaac.FireCallback(ModCallbacks.MC_PRE_ROOM_EXIT)
end

function MockIsaac.SpawnKnife(variant, subType, pos, player, opts)
    opts = opts or {}
    local spawnPos = pos or (player and player.Position) or Vector(320, 280)
    local knife = {
        Type = EntityType.ENTITY_KNIFE,
        Variant = variant ~= nil and variant or KnifeVariant.BONE_CLUB,
        SubType = subType or 0,
        Position = Vector(spawnPos.X, spawnPos.Y),
        Velocity = opts.velocity or Vector(0, 0),
        SpawnerEntity = player,
        Parent = player,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _swinging = opts.swinging == true,
        _flying = opts.flying == true,
        _data = {},
        _removed = false,
        GetData = function(self) return self._data end,
        Exists = function(self) return not self._removed end,
        GetIsSwinging = function(self) return self._swinging == true end,
        SetSwinging = function(self, v) self._swinging = v == true end,
        IsFlying = function(self) return self._flying == true end,
        SetFlying = function(self, v) self._flying = v == true end,
        Remove = function(self)
            self._removed = true
            for i, e in ipairs(state.entities) do
                if e == self then
                    table.remove(state.entities, i)
                    break
                end
            end
        end,
    }
    table.insert(state.entities, knife)
    MockIsaac.FireCallback(ModCallbacks.MC_POST_KNIFE_INIT, knife.Variant, knife)
    return knife
end

function MockIsaac.TriggerKnifeUpdate(knife)
    if not knife then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_KNIFE_UPDATE, knife.Variant, knife)
end

function MockIsaac.TriggerPickupCollision(pickup, collider, low)
    if not pickup then return nil end
    local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, pickup.Variant, pickup, collider, low == true)
    if pre == false then
        return false
    end
    MockIsaac.FireCallback(ModCallbacks.MC_POST_PICKUP_COLLISION, pickup.Variant, pickup, collider, low == true)
    return pre
end

function MockIsaac.SpawnEffect(variant, pos, spawner, opts)
    opts = opts or {}
    local spawnPos = pos or (spawner and spawner.Position) or Vector(320, 280)
    local eff = {
        Type = EntityType.ENTITY_EFFECT,
        Variant = variant or 0,
        SubType = opts.subType or 0,
        Position = Vector(spawnPos.X, spawnPos.Y),
        Velocity = opts.velocity or Vector(0, 0),
        SpawnerEntity = spawner,
        Parent = opts.parent,
        Timeout = opts.timeout or -1,
        Scale = opts.scale or 1.0,
        SpriteScale = opts.spriteScale or Vector(1, 1),
        CollisionDamage = opts.damage or 0,
        Color = opts.color or Color(1, 1, 1, 1),
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
        _sprite = Sprite(),
        _removed = false,
        GetData = function(self) return self._data end,
        GetSprite = function(self) return self._sprite end,
        ToEffect = function(self) return self end,
        SetTimeout = function(self, t) self.Timeout = t end,
        Exists = function(self) return not self._removed end,
        Remove = function(self)
            if self._removed then return end
            self._removed = true
            for i, e in ipairs(state.entities) do
                if e == self then
                    table.remove(state.entities, i)
                    break
                end
            end
            MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, self.Type, self)
        end,
    }
    table.insert(state.entities, eff)
    MockIsaac.FireCallback(ModCallbacks.MC_POST_EFFECT_INIT, eff.Variant, eff)
    return eff
end

function MockIsaac.SpawnEntityPoop(variant, pos, spawner, opts)
    opts = opts or {}
    local spawnPos = pos or (spawner and spawner.Position) or Vector(320, 280)
    local poop = setmetatable({
        Type = EntityType.ENTITY_POOP,
        Variant = variant or EntityPoopVariant.NORMAL,
        SubType = opts.subType or 0,
        Position = Vector(spawnPos.X, spawnPos.Y),
        Velocity = opts.velocity or Vector(0, 0),
        SpawnerEntity = spawner,
        HitPoints = opts.hp or 4,
        MaxHitPoints = opts.maxHp or 4,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _isBoss = false,
        _dead = false,
        EntityFlags = opts.entityFlags or 0,
        _statusEffects = {},
        _data = {},
    }, EntityNPC)
    table.insert(state.entities, poop)
    return poop
end

function MockIsaac.TriggerPlayerCollision(player, collider, low)
    if not player then return nil end
    local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, player.Variant or 0, player, collider, low == true)
    -- Real Isaac/REPENTOGON: returning true (or { Collide = false }) ignores collision; false forces physical collision.
    if pre == true or (type(pre) == "table" and pre.Collide == false) then
        return pre
    end
    MockIsaac.FireCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, player.Variant or 0, player, collider, low == true)
    return pre
end

function MockIsaac.TriggerEntityThrow(player, heldEntity, velocity)
    if not player or not heldEntity then return nil end
    local vel = velocity or Vector(10, 0)
    local override = MockIsaac.FireCallback(ModCallbacks.MC_PRE_ENTITY_THROW, nil, player, heldEntity, vel)
    if override ~= nil and type(override.X) == "number" and type(override.Y) == "number" then
        vel = override
    end
    if type(player.SetHeldEntity) == "function" then
        player:SetHeldEntity(nil)
    end
    if type(heldEntity.ClearEntityFlags) == "function" then
        heldEntity:ClearEntityFlags(EntityFlag.FLAG_HELD)
    end
    if type(heldEntity.AddEntityFlags) == "function" then
        heldEntity:AddEntityFlags(EntityFlag.FLAG_THROWN)
    end
    heldEntity.Velocity = Vector(vel.X, vel.Y)
    MockIsaac.FireCallback(ModCallbacks.MC_POST_ENTITY_THROW, nil, player, heldEntity, vel)
    return vel
end

function MockIsaac.TriggerPickupVoidedAbyss(pickup)
    if not pickup then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED_ABYSS, pickup.Variant, pickup)
end

function MockIsaac.TriggerNpcCollision(npc, collider, low)
    if not npc then return nil end
    local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_NPC_COLLISION, npc.Type, npc, collider, low == true)
    if pre == true or (type(pre) == "table" and pre.Collide == false) then
        return pre
    end
    MockIsaac.FireCallback(ModCallbacks.MC_POST_NPC_COLLISION, npc.Type, npc, collider, low == true)
    return pre
end

function MockIsaac.TriggerPlayerGridCollision(player, gridIdx, gridEntity)
    if not player then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_PLAYER_GRID_COLLISION, player.Variant or 0, player, gridIdx, gridEntity)
end

function MockIsaac.SpawnDarkEsau(pos, opts)
    opts = opts or {}
    local defaultFlags = EntityFlag.FLAG_NO_STATUS_EFFECTS
    local flags = (opts.entityFlags ~= nil) and (opts.entityFlags | defaultFlags) or defaultFlags
    return MockIsaac.AddEnemy(EntityType.ENTITY_DARK_ESAU, 0, pos or Vector(260, 260), opts.hp or 1000, {
        maxHp = opts.maxHp or 1000,
        velocity = opts.velocity or Vector(0, 0),
        isBoss = opts.isBoss == true,
        entityFlags = flags,
        seed = opts.seed,
    })
end

function MockIsaac.TriggerFamiliarUpdate(familiar)
    if not familiar then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_FAMILIAR_UPDATE, familiar.Variant, familiar)
end

function MockIsaac.TriggerFamiliarCollision(familiar, collider, low)
    if not familiar then return nil end
    local pre = MockIsaac.FireCallback(ModCallbacks.MC_PRE_FAMILIAR_COLLISION, familiar.Variant, familiar, collider, low == true)
    -- Real Isaac/REPENTOGON: returning true (or { Collide = false }) ignores collision; false forces physical collision.
    if pre == true or (type(pre) == "table" and pre.Collide == false) then
        return pre
    end
    MockIsaac.FireCallback(ModCallbacks.MC_POST_FAMILIAR_COLLISION, familiar.Variant, familiar, collider, low == true)
    return pre
end

function MockIsaac.TriggerLaserInit(laser)
    if not laser then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_LASER_INIT, laser.Variant, laser)
end

function MockIsaac.TriggerLaserUpdate(laser)
    if not laser then return nil end
    return MockIsaac.FireCallback(ModCallbacks.MC_POST_LASER_UPDATE, laser.Variant, laser)
end

function MockIsaac.SpawnTear(pos, vel, spawner, opts)
    opts = opts or {}
    local tear = setmetatable({
        Type = EntityType.ENTITY_TEAR,
        Variant = opts.variant or 0,
        SubType = opts.subType or 0,
        Position = pos or Vector(320, 280),
        Velocity = vel or Vector(0, -10),
        SpawnerEntity = spawner,
        CollisionDamage = opts.damage or 3.5,
        Scale = opts.scale or 1.0,
        TearFlags = opts.tearFlags or 0,
        Height = opts.height or -23,
        FallingSpeed = opts.fallingSpeed or 0,
        FallingAcceleration = opts.fallingAcceleration or 0,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
    }, EntityTear)
    table.insert(state.entities, tear)
    return tear
end

function MockIsaac.SpawnProjectile(pos, vel, spawner, opts)
    opts = opts or {}
    local proj = setmetatable({
        Type = EntityType.ENTITY_PROJECTILE,
        Variant = opts.variant or 0,
        SubType = opts.subType or 0,
        Position = pos or Vector(320, 200),
        Velocity = vel or Vector(0, 5),
        SpawnerEntity = spawner,
        Damage = opts.damage or 1,
        EntityFlags = opts.entityFlags or 0,
        ProjectileFlags = opts.projectileFlags or 0,
        _dieCalls = 0,
        InitSeed = opts.seed or MockIsaac._allocSeed(),
        Index = MockIsaac._allocIndex(),
        _data = {},
    }, EntityProjectile)
    table.insert(state.entities, proj)
    return proj
end

function MockIsaac.FireCallback(callbackId, param, ...)
    -- Faithfully mirror REPENTOGON rgon_changelog.txt: AddInnateCollectible does not persist across Save & Continue.
    if callbackId == ModCallbacks.MC_POST_GAME_STARTED and select(1, ...) == true then
        for _, p in ipairs(state.players) do
            p._innateCollectibles = {}
            p._innateGroups = {}
        end
    end
    local list = state.callbacks[callbackId]
    if not list then
        return nil
    end
    if callbackId == ModCallbacks.MC_PRE_PICKUP_MORPH then
        -- Real REPENTOGON MC_PRE_PICKUP_MORPH has NO optional filter param; callbacks registered with a non-nil param never run.
        for _, entry in ipairs(list) do
            if entry.param == nil then
                local res = entry.fn(entry.mod, ...)
                if res ~= nil then
                    return res
                end
            end
        end
        return nil
    end
    if callbackId == ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER then
        local familiar, mult, player = ...
        mult = (type(mult) == "number") and mult or 1.0
        for _, entry in ipairs(list) do
            if entry.param == nil or param == nil or entry.param == param then
                local res = entry.fn(entry.mod, familiar, mult, player)
                if type(res) == "number" then
                    mult = res
                end
            end
        end
        return mult
    end
    if callbackId == ModCallbacks.MC_ENTITY_TAKE_DMG then
        local n = select("#", ...)
        local args = { ... }
        -- Real REPENTOGON 1.0.12e main_ex.lua:1339 passes strictly 5 args and drops extraSource (arg 6).
        if state.profile == "1.0.12e" and n > 5 then
            n = 5
            args[6] = nil
        end
        local modified = false
        local outTable = nil
        for _, entry in ipairs(list) do
            if entry.param == nil or param == nil or entry.param == param then
                local res = entry.fn(entry.mod, table.unpack(args, 1, n))
                if res == false then
                    return false
                elseif type(res) == "table" then
                    modified = true
                    outTable = outTable or {}
                    if res.Damage ~= nil then
                        args[2] = res.Damage
                        outTable.Damage = res.Damage
                    end
                    if res.DamageFlags ~= nil then
                        args[3] = res.DamageFlags
                        outTable.DamageFlags = res.DamageFlags
                    end
                    if res.DamageCountdown ~= nil then
                        args[5] = res.DamageCountdown
                        outTable.DamageCountdown = res.DamageCountdown
                    end
                end
            end
        end
        if modified then
            return outTable
        end
        return nil
    end
    local invokeAll = (callbackId == ModCallbacks.MC_EVALUATE_CACHE)
    for _, entry in ipairs(list) do
        if entry.param == nil or param == nil or entry.param == param then
            local res = entry.fn(entry.mod, ...)
            if not invokeAll and res ~= nil then
                return res
            end
        end
    end
    return nil
end

function MockIsaac.AdvanceFrames(n)
    state.frameCount = state.frameCount + (n or 1)
end

function MockIsaac.GetOverlaysShown()
    return state.overlayShown
end

function MockIsaac.GetSfxPlayed()
    return state.sfxPlayed
end

function MockIsaac.GetHudTexts()
    return state.hudTexts
end

function MockIsaac.ClearRoomEntities()
    state.entities = {}
    for _, p in ipairs(state.players) do
        table.insert(state.entities, p)
    end
end

return MockIsaac
