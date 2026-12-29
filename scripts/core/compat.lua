-- Dual-version REPENTOGON compatibility shim (1.0.12e <-> Repentance+).

local Compat = {}

local MAX_JSON_DEPTH = 128

local ESCAPE_MAP = {
    ['"'] = '\\"',
    ['\\'] = '\\\\',
    ['\b'] = '\\b',
    ['\f'] = '\\f',
    ['\n'] = '\\n',
    ['\r'] = '\\r',
    ['\t'] = '\\t',
}

local UNESCAPE_MAP = {
    ['"'] = '"',
    ['\\'] = '\\',
    ['/'] = '/',
    b = '\b',
    f = '\f',
    n = '\n',
    r = '\r',
    t = '\t',
}

local function getNativeJson()
    local ok, mod = pcall(require, "json")
    if ok and type(mod) == "table" and type(mod.encode) == "function" and type(mod.decode) == "function" then
        return mod
    end
    return nil
end

local function encodeString(str)
    local escaped = str:gsub('[%z\1-\31\\"]', function(ch)
        return ESCAPE_MAP[ch] or string.format("\\u%04x", string.byte(ch))
    end)
    return '"' .. escaped .. '"'
end

local function classifyTable(tbl)
    local count = 0
    local maxIndex = 0
    local isArray = true
    for k in pairs(tbl) do
        count = count + 1
        if type(k) == "number" and k >= 1 and k == math.floor(k) and k < math.huge then
            if k > maxIndex then
                maxIndex = k
            end
        else
            isArray = false
        end
    end
    if isArray and maxIndex > 0 and count == maxIndex then
        return true, maxIndex
    end
    return false, 0
end

local function encodeValue(val, seen, depth)
    local t = type(val)
    if val == nil then
        return "null"
    elseif t == "boolean" then
        return val and "true" or "false"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return "null"
        end
        if math.type(val) == "integer" then
            return string.format("%d", val)
        end
        return tostring(val)
    elseif t == "string" then
        return encodeString(val)
    elseif t == "table" then
        if depth > MAX_JSON_DEPTH then
            error("JSON encoding exceeded maximum nesting depth")
        end
        if seen[val] then
            error("JSON encoding encountered a circular table reference")
        end
        seen[val] = true
        local isArray, arrayLen = classifyTable(val)
        local parts = {}
        if isArray then
            for i = 1, arrayLen do
                parts[i] = encodeValue(val[i], seen, depth + 1)
            end
            seen[val] = nil
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local keys = {}
            for k in pairs(val) do
                keys[#keys + 1] = { raw = k, str = tostring(k) }
            end
            table.sort(keys, function(a, b)
                return a.str < b.str
            end)
            for i = 1, #keys do
                local entry = keys[i]
                parts[i] = encodeString(entry.str) .. ":" .. encodeValue(val[entry.raw], seen, depth + 1)
            end
            seen[val] = nil
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    error("Unsupported JSON value type: " .. t)
end

local function codepointToUtf8(cp)
    -- Pure arithmetic avoids >=31-bit shifts under fengari's 32-bit signed Lua integers.
    if cp <= 0x7F then
        return string.char(cp)
    elseif cp <= 0x7FF then
        return string.char(
            192 + math.floor(cp / 64),
            128 + (cp % 64)
        )
    elseif cp <= 0xFFFF then
        return string.char(
            224 + math.floor(cp / 4096),
            128 + (math.floor(cp / 64) % 64),
            128 + (cp % 64)
        )
    elseif cp <= 0x10FFFF then
        return string.char(
            240 + math.floor(cp / 262144),
            128 + (math.floor(cp / 4096) % 64),
            128 + (math.floor(cp / 64) % 64),
            128 + (cp % 64)
        )
    end
    error("Invalid Unicode codepoint")
end

local function decodePureLua(str)
    local len = #str
    local pos = 1

    local function skipWhitespace()
        while pos <= len do
            local b = string.byte(str, pos)
            if b == 32 or b == 9 or b == 10 or b == 13 then
                pos = pos + 1
            else
                break
            end
        end
    end

    local function parseHex4()
        local hex = string.sub(str, pos, pos + 3)
        if #hex ~= 4 or not hex:match("^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]$") then
            error("Invalid unicode escape")
        end
        pos = pos + 4
        return tonumber(hex, 16)
    end

    local parseValue

    local function parseString()
        pos = pos + 1 -- skip opening quote
        local chunks = {}
        local chunkStart = pos
        while pos <= len do
            local b = string.byte(str, pos)
            if b == 34 then -- '"'
                if pos > chunkStart then
                    chunks[#chunks + 1] = string.sub(str, chunkStart, pos - 1)
                end
                pos = pos + 1
                return table.concat(chunks)
            elseif b == 92 then -- '\\'
                if pos > chunkStart then
                    chunks[#chunks + 1] = string.sub(str, chunkStart, pos - 1)
                end
                pos = pos + 1
                if pos > len then
                    error("Unterminated escape sequence")
                end
                local esc = string.sub(str, pos, pos)
                pos = pos + 1
                local mapped = UNESCAPE_MAP[esc]
                if mapped then
                    chunks[#chunks + 1] = mapped
                elseif esc == "u" then
                    local cp = parseHex4()
                    if cp >= 0xD800 and cp <= 0xDBFF then
                        if string.sub(str, pos, pos + 1) ~= "\\u" then
                            error("Missing low surrogate")
                        end
                        pos = pos + 2
                        local low = parseHex4()
                        if low < 0xDC00 or low > 0xDFFF then
                            error("Invalid low surrogate")
                        end
                        cp = 0x10000 + (cp - 0xD800) * 1024 + (low - 0xDC00)
                    elseif cp >= 0xDC00 and cp <= 0xDFFF then
                        error("Unexpected low surrogate")
                    end
                    chunks[#chunks + 1] = codepointToUtf8(cp)
                else
                    error("Invalid escape character")
                end
                chunkStart = pos
            elseif b < 32 then
                error("Unescaped control character in string")
            else
                pos = pos + 1
            end
        end
        error("Unterminated string")
    end

    local function parseNumber()
        local startPos = pos
        if string.byte(str, pos) == 45 then -- '-'
            pos = pos + 1
        end
        local firstDigit = string.byte(str, pos)
        if not firstDigit then
            error("Invalid number")
        elseif firstDigit == 48 then -- '0'
            pos = pos + 1
        elseif firstDigit >= 49 and firstDigit <= 57 then -- '1'..'9'
            pos = pos + 1
            while pos <= len do
                local d = string.byte(str, pos)
                if d >= 48 and d <= 57 then
                    pos = pos + 1
                else
                    break
                end
            end
        else
            error("Invalid number")
        end

        if string.byte(str, pos) == 46 then -- '.'
            pos = pos + 1
            local fracStart = pos
            while pos <= len do
                local d = string.byte(str, pos)
                if d >= 48 and d <= 57 then
                    pos = pos + 1
                else
                    break
                end
            end
            if pos == fracStart then
                error("Invalid fractional number")
            end
        end

        local expChar = string.byte(str, pos)
        if expChar == 101 or expChar == 69 then -- 'e' or 'E'
            pos = pos + 1
            local signChar = string.byte(str, pos)
            if signChar == 43 or signChar == 45 then -- '+' or '-'
                pos = pos + 1
            end
            local expStart = pos
            while pos <= len do
                local d = string.byte(str, pos)
                if d >= 48 and d <= 57 then
                    pos = pos + 1
                else
                    break
                end
            end
            if pos == expStart then
                error("Invalid exponent")
            end
        end

        local num = tonumber(string.sub(str, startPos, pos - 1))
        if num == nil then
            error("Failed to parse number")
        end
        return num
    end

    local function parseArray(depth)
        if depth > MAX_JSON_DEPTH then
            error("JSON decoding exceeded maximum nesting depth")
        end
        pos = pos + 1 -- skip '['
        local arr = {}
        skipWhitespace()
        if string.byte(str, pos) == 93 then -- ']'
            pos = pos + 1
            return arr
        end
        local idx = 1
        while true do
            skipWhitespace()
            arr[idx] = parseValue(depth + 1)
            idx = idx + 1
            skipWhitespace()
            local sep = string.byte(str, pos)
            if sep == 44 then -- ','
                pos = pos + 1
            elseif sep == 93 then -- ']'
                pos = pos + 1
                return arr
            else
                error("Expected ',' or ']' in array")
            end
        end
    end

    local function parseObject(depth)
        if depth > MAX_JSON_DEPTH then
            error("JSON decoding exceeded maximum nesting depth")
        end
        pos = pos + 1 -- skip '{'
        local obj = {}
        skipWhitespace()
        if string.byte(str, pos) == 125 then -- '}'
            pos = pos + 1
            return obj
        end
        while true do
            skipWhitespace()
            if string.byte(str, pos) ~= 34 then -- '"'
                error("Expected string key in object")
            end
            local key = parseString()
            skipWhitespace()
            if string.byte(str, pos) ~= 58 then -- ':'
                error("Expected ':' after object key")
            end
            pos = pos + 1
            skipWhitespace()
            obj[key] = parseValue(depth + 1)
            skipWhitespace()
            local sep = string.byte(str, pos)
            if sep == 44 then -- ','
                pos = pos + 1
            elseif sep == 125 then -- '}'
                pos = pos + 1
                return obj
            else
                error("Expected ',' or '}' in object")
            end
        end
    end

    parseValue = function(depth)
        skipWhitespace()
        local b = string.byte(str, pos)
        if not b then
            error("Unexpected end of JSON")
        elseif b == 123 then -- '{'
            return parseObject(depth)
        elseif b == 91 then -- '['
            return parseArray(depth)
        elseif b == 34 then -- '"'
            return parseString()
        elseif b == 116 then -- 't'
            if string.sub(str, pos, pos + 3) == "true" then
                pos = pos + 4
                return true
            end
            error("Invalid literal")
        elseif b == 102 then -- 'f'
            if string.sub(str, pos, pos + 4) == "false" then
                pos = pos + 5
                return false
            end
            error("Invalid literal")
        elseif b == 110 then -- 'n'
            if string.sub(str, pos, pos + 3) == "null" then
                pos = pos + 4
                return nil
            end
            error("Invalid literal")
        elseif b == 45 or (b >= 48 and b <= 57) then
            return parseNumber()
        end
        error("Unexpected character in JSON")
    end

    skipWhitespace()
    if pos > len then
        return nil
    end
    local value = parseValue(0)
    skipWhitespace()
    if pos <= len then
        error("Trailing characters after JSON value")
    end
    return value
end

function Compat.IsRepentogonLoaded()
    return REPENTOGON ~= nil and REPENTOGON ~= false
end

function Compat.HasCallback(callbackName)
    return type(callbackName) == "string"
        and ModCallbacks ~= nil
        and ModCallbacks[callbackName] ~= nil
end

function Compat.GetProfile()
    if Compat.HasCallback("MC_TRY_ADD_TO_BAG_OF_CRAFTING") then
        return "repentance_plus"
    end
    return "1.0.12e"
end

function Compat.GetInnateCollectibleCount(player, itemId, groupKey)
    if player == nil or type(itemId) ~= "number" or itemId <= 0 then
        return 0
    end
    if type(player.GetInnateCollectibleCount) == "function" then
        local ok, count
        if type(groupKey) == "string" and groupKey ~= "" then
            ok, count = pcall(player.GetInnateCollectibleCount, player, itemId, groupKey)
        else
            ok, count = pcall(player.GetInnateCollectibleCount, player, itemId)
        end
        if ok and type(count) == "number" then
            return math.max(0, math.floor(count))
        end
    end
    if type(player.GetCollectibleNum) == "function" then
        local okTotal, total = pcall(player.GetCollectibleNum, player, itemId, false, false)
        local okReal, real = pcall(player.GetCollectibleNum, player, itemId, false, true)
        if okTotal and okReal and type(total) == "number" and type(real) == "number" then
            return math.max(0, math.floor(total - real))
        end
    end
    return 0
end

function Compat.AddInnateCollectible(player, itemId, amount, groupKey)
    if player == nil or type(itemId) ~= "number" or itemId <= 0 then
        return false
    end
    local count = (type(amount) == "number") and math.floor(amount) or 1
    if count <= 0 then
        return false
    end
    if type(player.RemoveInnateCollectible) == "function" and type(player.AddInnateCollectible) == "function" then
        local ok = pcall(player.AddInnateCollectible, player, itemId, count, groupKey, -1, false)
        if ok then
            return true
        end
        local okFallback = pcall(player.AddInnateCollectible, player, itemId, count)
        return okFallback == true
    elseif type(player.AddInnateCollectible) == "function" then
        local ok = pcall(player.AddInnateCollectible, player, itemId, count)
        return ok == true
    elseif type(player.AddCollectible) == "function" then
        local ok = pcall(player.AddCollectible, player, itemId, 0, false)
        return ok == true
    end
    return false
end

function Compat.RemoveInnateCollectible(player, itemId, amount, groupKey)
    if player == nil or type(itemId) ~= "number" or itemId <= 0 then
        return false
    end
    local req = (type(amount) == "number") and math.floor(amount) or 1
    if req <= 0 then
        return false
    end
    -- Query real engine innate count first so 1.0.12e NEVER inserts a negative spoof entry.
    local cur = Compat.GetInnateCollectibleCount(player, itemId, groupKey)
    if cur <= 0 then
        return false
    end
    local toRemove = math.min(req, cur)
    if type(player.RemoveInnateCollectible) == "function" then
        local ok
        if type(groupKey) == "string" and groupKey ~= "" then
            ok = pcall(player.RemoveInnateCollectible, player, itemId, toRemove, groupKey)
        else
            ok = pcall(player.RemoveInnateCollectible, player, itemId, toRemove)
        end
        if ok then
            return true
        end
    elseif type(player.AddInnateCollectible) == "function" then
        local ok = pcall(player.AddInnateCollectible, player, itemId, -toRemove)
        return ok == true
    elseif type(player.RemoveCollectible) == "function" then
        local ok = pcall(player.RemoveCollectible, player, itemId)
        return ok == true
    end
    return false
end

function Compat.GetItemQuality(itemId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return 0
    end
    if Isaac == nil or type(Isaac.GetItemConfig) ~= "function" then
        return 0
    end
    local itemConfig = Isaac.GetItemConfig()
    if not itemConfig or type(itemConfig.GetCollectible) ~= "function" then
        return 0
    end
    local cfg = itemConfig:GetCollectible(itemId)
    if not cfg or cfg.Quality == nil then
        return 0
    end
    return tonumber(cfg.Quality) or 0
end

function Compat.ShowGiantbook(bookName, delay, player)
    if type(bookName) ~= "string" or bookName == "" then
        return false
    end
    if ItemOverlay == nil or type(ItemOverlay.Show) ~= "function" then
        return false
    end
    if Isaac == nil or type(Isaac.GetGiantBookIdByName) ~= "function" then
        return false
    end
    local bookId = Isaac.GetGiantBookIdByName(bookName)
    if type(bookId) ~= "number" or bookId <= 0 then
        return false
    end
    local ok = pcall(ItemOverlay.Show, bookId, delay or 0, player)
    return ok == true
end

function Compat.EncodeJSON(tbl)
    local nativeJson = getNativeJson()
    if nativeJson then
        return nativeJson.encode(tbl)
    end
    return encodeValue(tbl, {}, 0)
end

function Compat.DecodeJSON(str)
    if type(str) ~= "string" or str == "" then
        return nil
    end
    local nativeJson = getNativeJson()
    if nativeJson then
        local ok, result = pcall(nativeJson.decode, str)
        if not ok then
            return nil
        end
        return result
    end
    local ok, result = pcall(decodePureLua, str)
    if not ok then
        return nil
    end
    return result
end

return Compat
