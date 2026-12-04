-- Voyager: Forever - Core/Codec.lua
-- Zero-Dependency SafeByte + Native C_EncodingUtil Compression (~Z / ~R)
-- Escapes C-string forbidden bytes (0x00, \n, \r, |, 0xFF) so WoW C++ addon messaging never truncates payloads.

local _, VF = ...
VF.Codec = {}
local Codec = VF.Codec

local ESC = 255 -- 0xFF escape byte
local ENCODE_MAP = {
    [0]   = string.char(ESC, 1), -- \000 (C-string null terminator)
    [10]  = string.char(ESC, 2), -- \n
    [13]  = string.char(ESC, 3), -- \r
    [124] = string.char(ESC, 4), -- | (wire delimiter)
    [255] = string.char(ESC, 5), -- 0xFF itself
}
local DECODE_MAP = {
    [1] = "\000",
    [2] = "\n",
    [3] = "\r",
    [4] = "|",
    [5] = string.char(ESC),
}

local function EncodeSafeBytes(raw)
    return (string.gsub(raw, "[%z\n\r|\255]", function(c)
        return ENCODE_MAP[string.byte(c)]
    end))
end

local function DecodeSafeBytes(safe)
    return (string.gsub(safe, "\255(.)", function(c)
        return DECODE_MAP[string.byte(c)] or c
    end))
end

local COMP_METHOD = Enum and Enum.CompressionMethod and (Enum.CompressionMethod.Zlib or Enum.CompressionMethod.Deflate)

function Codec.CompressPayload(plain)
    if type(plain) ~= "string" then return "~R", false end
    if #plain >= 48 and COMP_METHOD and C_EncodingUtil and C_EncodingUtil.CompressString then
        local ok, comp = pcall(C_EncodingUtil.CompressString, plain, COMP_METHOD)
        if ok and type(comp) == "string" and #comp > 0 then
            local safe = "~Z" .. EncodeSafeBytes(comp)
            if #safe < (#plain + 2) then
                return safe, true
            end
        end
    end
    return "~R" .. plain, false
end

function Codec.DecompressPayload(wire)
    if type(wire) ~= "string" or #wire < 2 then return nil, false end
    local tag, body = string.sub(wire, 1, 2), string.sub(wire, 3)
    if tag == "~R" then
        return body, true
    end
    if tag == "~Z" and COMP_METHOD and C_EncodingUtil and C_EncodingUtil.DecompressString then
        local ok, plain = pcall(C_EncodingUtil.DecompressString, DecodeSafeBytes(body), COMP_METHOD)
        if ok and type(plain) == "string" then
            return plain, true
        end
        return nil, true -- corrupt compressed frame
    end
    return nil, false
end
