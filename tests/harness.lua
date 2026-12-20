--[[--
Shared test harness and KOReader BlitBuffer / module mocks for Between the Lines.
--]]

local bit = require("bit")
local ffi = require("ffi")

local Harness = {}

Harness.TYPE_BB4 = 0
Harness.TYPE_BB8 = 2
Harness.TYPE_BB8A = 3
Harness.TYPE_BBRGB16 = 4
Harness.TYPE_BBRGB24 = 5
Harness.TYPE_BBRGB32 = 6

Harness.passed = 0
Harness.failed = 0

function Harness.resetCounts()
    Harness.passed = 0
    Harness.failed = 0
end

function Harness.check(cond, msg)
    if cond then
        Harness.passed = Harness.passed + 1
    else
        Harness.failed = Harness.failed + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

function Harness.checkEq(a, b, msg)
    if a == b then
        Harness.passed = Harness.passed + 1
    else
        Harness.failed = Harness.failed + 1
        io.stderr:write(string.format("FAIL: %s (got %s, expected %s)\n", tostring(msg), tostring(a), tostring(b)))
    end
end

function Harness.checkNear(a, b, tol, msg)
    if type(a) == "number" and type(b) == "number" and math.abs(a - b) <= tol then
        Harness.passed = Harness.passed + 1
    else
        Harness.failed = Harness.failed + 1
        io.stderr:write(string.format("FAIL: %s (got %s, expected %s +/- %s)\n", tostring(msg), tostring(a), tostring(b), tostring(tol)))
    end
end

function Harness.makeColor8(a)
    return {
        a = a,
        getColor8 = function(self) return self end,
        getR = function(self) return self.a end,
        getG = function(self) return self.a end,
        getB = function(self) return self.a end,
        getAlpha = function() return 255 end,
    }
end

function Harness.makeColor8A(a, alpha)
    return {
        a = a,
        alpha = alpha or 255,
        getColor8 = function(self) return Harness.makeColor8(self.a) end,
        getAlpha = function(self) return self.alpha end,
    }
end

function Harness.makeColorRGB(r, g, b, alpha)
    return {
        r = r, g = g, b = b, alpha = alpha or 255,
        getR = function(self) return self.r end,
        getG = function(self) return self.g end,
        getB = function(self) return self.b end,
        getAlpha = function(self) return self.alpha end,
        getColor8 = function(self)
            return Harness.makeColor8(math.floor((77 * self.r + 150 * self.g + 29 * self.b + 128) / 256))
        end,
    }
end

local MockBB = {}
MockBB.__index = MockBB

function Harness.newMockBB(lw, lh, bbtype, rot, inv)
    rot = rot or 0
    inv = inv or 0
    local pw, ph = lw, lh
    if rot == 1 or rot == 3 then
        pw, ph = lh, lw
    end
    -- Store BB4 and RGB16 in simple logical-friendly byte arrays via getPixel/setPixel
    -- (since lines_renderer routes BB4/RGB16 through the generic fallback).
    local bpp = 1
    if bbtype == Harness.TYPE_BB8A then bpp = 2
    elseif bbtype == Harness.TYPE_BBRGB16 then bpp = 3
    elseif bbtype == Harness.TYPE_BBRGB24 then bpp = 3
    elseif bbtype == Harness.TYPE_BBRGB32 then bpp = 4
    end
    local stride = pw * bpp
    local data = ffi.new("uint8_t[?]", stride * ph)
    local fill_val = (inv == 1) and 0 or 255
    ffi.fill(data, stride * ph, fill_val)
    if bbtype == Harness.TYPE_BBRGB32 or bbtype == Harness.TYPE_BB8A then
        for i = 0, pw * ph - 1 do
            data[i * bpp + (bpp - 1)] = 255
        end
    end
    return setmetatable({
        w = pw, h = ph, stride = stride, bpp = bpp, data = data,
        _type = bbtype, _rot = rot, _inv = inv,
    }, MockBB)
end

function MockBB:getType() return self._type end
function MockBB:getRotation() return self._rot end
function MockBB:getInverse() return self._inv end
function MockBB:isRGB()
    return self._type == Harness.TYPE_BBRGB16
        or self._type == Harness.TYPE_BBRGB24
        or self._type == Harness.TYPE_BBRGB32
end
function MockBB:getWidth() return (self._rot == 1 or self._rot == 3) and self.h or self.w end
function MockBB:getHeight() return (self._rot == 1 or self._rot == 3) and self.w or self.h end

function MockBB:_phys(x, y)
    if self._rot == 0 then return x, y
    elseif self._rot == 1 then return self.w - y - 1, x
    elseif self._rot == 2 then return self.w - x - 1, self.h - y - 1
    else return y, self.h - x - 1
    end
end

function MockBB:getPixel(x, y)
    local px, py = self:_phys(x, y)
    local idx = py * self.stride + px * self.bpp
    local function maybeInv(v) return self._inv == 1 and (255 - v) or v end
    if self._type == Harness.TYPE_BB4 or self._type == Harness.TYPE_BB8 then
        return Harness.makeColor8(maybeInv(self.data[idx]))
    elseif self._type == Harness.TYPE_BB8A then
        return Harness.makeColor8A(maybeInv(self.data[idx]), self.data[idx + 1])
    else
        return Harness.makeColorRGB(
            maybeInv(self.data[idx]),
            maybeInv(self.data[idx + 1]),
            maybeInv(self.data[idx + 2]),
            self._type == Harness.TYPE_BBRGB32 and self.data[idx + 3] or 255
        )
    end
end

function MockBB:setPixel(x, y, c)
    local px, py = self:_phys(x, y)
    local idx = py * self.stride + px * self.bpp
    local function maybeInv(v) return self._inv == 1 and (255 - v) or v end
    if self._type == Harness.TYPE_BB4 then
        -- Quantize to 4-bit grayscale (0, 17, 34, ..., 255) like real BB4
        local q = math.floor(c:getColor8().a / 17 + 0.5) * 17
        self.data[idx] = maybeInv(q)
    elseif self._type == Harness.TYPE_BB8 then
        self.data[idx] = maybeInv(c:getColor8().a)
    elseif self._type == Harness.TYPE_BB8A then
        self.data[idx] = maybeInv(c:getColor8().a)
        self.data[idx + 1] = c:getAlpha()
    else
        self.data[idx] = maybeInv(c:getR())
        self.data[idx + 1] = maybeInv(c:getG())
        self.data[idx + 2] = maybeInv(c:getB())
    end
end

function MockBB:getDisplayedGray(x, y, is_hw_night)
    local px, py = self:_phys(x, y)
    local idx = py * self.stride + px * self.bpp
    local raw = self.data[idx]
    if is_hw_night and self._inv == 0 then
        return 255 - raw
    end
    return raw
end

function Harness.fnv1a(data, len)
    local h = 0x811c9dc5
    for i = 0, len - 1 do
        h = bit.bxor(h, data[i])
        local lo = bit.band(h, 0xffff)
        local hi = bit.band(bit.rshift(h, 16), 0xffff)
        h = bit.tobit(lo * 0x0193 + bit.lshift(bit.band(hi * 0x0193 + lo * 0x0100, 0xffff), 16))
    end
    return string.format("%08x", h < 0 and (h + 4294967296) or h)
end

function Harness.installBlitbufferMock()
    package.preload["ffi/blitbuffer"] = function()
        return {
            TYPE_BB4 = Harness.TYPE_BB4,
            TYPE_BB8 = Harness.TYPE_BB8,
            TYPE_BB8A = Harness.TYPE_BB8A,
            TYPE_BBRGB16 = Harness.TYPE_BBRGB16,
            TYPE_BBRGB24 = Harness.TYPE_BBRGB24,
            TYPE_BBRGB32 = Harness.TYPE_BBRGB32,
            Color8 = Harness.makeColor8,
            Color8A = Harness.makeColor8A,
            ColorRGB24 = Harness.makeColorRGB,
            ColorRGB32 = Harness.makeColorRGB,
        }
    end
end

return Harness
