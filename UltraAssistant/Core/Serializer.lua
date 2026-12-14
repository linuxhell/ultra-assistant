local UA = UltraAssistant

-- Turns the settings into a text that can be copied (export) and back (import).
-- The text never gets executed: it is read by the small parser below, which only knows
-- tables, strings, numbers and booleans.
--   format:  "UA2:" .. base64(body) .. ":" .. checksum
--   body:    t<key><value>...e  = table     s<length>:<bytes> = string
--            n<number>;         = number    T / F             = true / false
local Serializer = {}
UA.Serializer = Serializer

local PREFIX = "UA2"
local MAX_DEPTH = 20
local BASE64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local floor = math.floor
local byte, char, sub = string.byte, string.char, string.sub
local concat = table.concat

-- ---------------------------------------------------------------------------------------------------------------------
-- Base64 (only plain arithmetic, so no bit library is needed)

local base64Index = {}
for i = 1, #BASE64_CHARS do base64Index[byte(BASE64_CHARS, i)] = i - 1 end

local function EncodeBase64(data)
    local out = {}
    for i = 1, #data, 3 do
        local a, b, c = byte(data, i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1, c2 = floor(n / 262144) % 64, floor(n / 4096) % 64
        local c3, c4 = floor(n / 64) % 64, n % 64
        out[#out + 1] = sub(BASE64_CHARS, c1 + 1, c1 + 1) .. sub(BASE64_CHARS, c2 + 1, c2 + 1)
                .. (b and sub(BASE64_CHARS, c3 + 1, c3 + 1) or "=") .. (c and sub(BASE64_CHARS, c4 + 1, c4 + 1) or "=")
    end
    return concat(out)
end

local function DecodeBase64(text)
    text = text:gsub("[^%w%+/=]", "")
    if #text % 4 ~= 0 then return nil end
    local out = {}
    for i = 1, #text, 4 do
        local n, padding = 0, 0
        for j = 0, 3 do
            local code = byte(text, i + j)
            local value = base64Index[code]
            if code == 61 then -- "="
                padding = padding + 1
                value = 0
            elseif value == nil then
                return nil
            end
            n = n * 64 + value
        end
        local bytes = char(floor(n / 65536) % 256, floor(n / 256) % 256, n % 256)
        out[#out + 1] = sub(bytes, 1, 3 - padding)
    end
    return concat(out)
end

local function Checksum(text)
    local sum = 0
    for i = 1, #text do sum = (sum * 31 + byte(text, i)) % 16777213 end
    return tostring(sum)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Writing

local function WriteValue(out, value, depth)
    local valueType = type(value)
    if valueType == "string" then
        out[#out + 1] = "s" .. #value .. ":" .. value
    elseif valueType == "number" then
        out[#out + 1] = "n" .. string.format("%.17g", value) .. ";"
    elseif valueType == "boolean" then
        out[#out + 1] = value and "T" or "F"
    elseif valueType == "table" then
        assert(depth < MAX_DEPTH, "settings are nested too deep")
        out[#out + 1] = "t"
        for key, entry in pairs(value) do
            local keyType, entryType = type(key), type(entry)
            if (keyType == "string" or keyType == "number")
                    and (entryType == "string" or entryType == "number" or entryType == "boolean" or entryType == "table") then
                WriteValue(out, key, depth + 1)
                WriteValue(out, entry, depth + 1)
            end
        end
        out[#out + 1] = "e"
    end
end

function Serializer.Encode(data)
    local out = {}
    WriteValue(out, data, 0)
    local body = concat(out)
    return PREFIX .. ":" .. EncodeBase64(body) .. ":" .. Checksum(body)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Reading

local ReadValue

local function ReadTable(body, position, depth)
    if depth > MAX_DEPTH then return nil end
    local result = {}
    while true do
        local marker = sub(body, position, position)
        if marker == "e" then return result, position + 1 end
        if marker == "" then return nil end
        local key, value
        key, position = ReadValue(body, position, depth + 1)
        if key == nil or (type(key) ~= "string" and type(key) ~= "number") then return nil end
        value, position = ReadValue(body, position, depth + 1)
        if value == nil then return nil end
        result[key] = value
    end
end

ReadValue = function(body, position, depth)
    local marker = sub(body, position, position)
    if marker == "t" then
        return ReadTable(body, position + 1, depth)
    elseif marker == "s" then
        local colon = body:find(":", position + 1, true)
        local length = colon and tonumber(sub(body, position + 1, colon - 1))
        if not length or length < 0 or colon + length > #body then return nil end
        return sub(body, colon + 1, colon + length), colon + length + 1
    elseif marker == "n" then
        local semicolon = body:find(";", position + 1, true)
        local number = semicolon and tonumber(sub(body, position + 1, semicolon - 1))
        if not number then return nil end
        return number, semicolon + 1
    elseif marker == "T" then
        return true, position + 1
    elseif marker == "F" then
        return false, position + 1
    end
    return nil
end

-- Returns the table, or nil and a reason ("format" or "checksum").
function Serializer.Decode(text)
    if type(text) ~= "string" then return nil, "format" end
    text = text:gsub("%s", "")
    local prefix, encoded, checksum = text:match("^(%w+):([%w%+/=]+):(%d+)$")
    if prefix ~= PREFIX then return nil, "format" end
    local body = DecodeBase64(encoded)
    if not body then return nil, "format" end
    if Checksum(body) ~= checksum then return nil, "checksum" end
    local data, nextPosition = ReadValue(body, 1, 0)
    if type(data) ~= "table" or nextPosition ~= #body + 1 then return nil, "format" end
    return data
end
