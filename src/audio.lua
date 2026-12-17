-- Звук: всё генерируется кодом, внешние файлы не нужны
local U = require("src.util")
local A = {s = {}}
local RATE, PI = 22050, math.pi

local function make(dur, fn, loop)
    local n = math.floor(dur * RATE)
    local sd = love.sound.newSoundData(n, RATE, 16, 1)
    for i = 0, n - 1 do sd:setSample(i, U.clamp(fn(i / RATE), -1, 1)) end
    local src = love.audio.newSource(sd, "static")
    src:setLooping(loop or false)
    return src
end

-- короткая кантри-петля: бас, перебор, мелодия на пентатонике
local function makeMusic()
    local beat = 60 / 100
    local n = math.floor(16 * beat * RATE)
    local buf = {}
    for i = 0, n - 1 do buf[i] = 0 end
    local function pluck(t0, f, len, amp)
        local i0, cnt = math.floor(t0 * RATE), math.floor(len * RATE)
        for k = 0, cnt - 1 do
            local i = (i0 + k) % n
            local t = k / RATE
            buf[i] = buf[i] + (math.sin(2 * PI * f * t) + 0.45 * math.sin(4 * PI * f * t) + 0.2 * math.sin(6 * PI * f * t)) * math.exp(-t * 5) * amp
        end
    end
    local roots = {98, 130.81, 146.83, 98}
    local pent = {392, 440, 493.88, 587.33, 659.25}
    local g = love.math.newRandomGenerator(5)
    for bar = 0, 3 do
        local root = roots[bar + 1]
        for b = 0, 3 do
            local t = (bar * 4 + b) * beat
            if b % 2 == 0 then
                pluck(t, b == 0 and root or root * 1.5, beat * 1.6, 0.32)
            else
                for k, m in ipairs({1, 1.26, 1.5}) do pluck(t + (k - 1) * 0.025, root * 2 * m, beat * 1.2, 0.14) end
            end
            for e = 0, 1 do
                if g:random() < 0.75 then pluck(t + e * beat / 2, pent[g:random(5)], beat * 0.9, 0.2) end
            end
        end
    end
    local peak = 0.001
    for i = 0, n - 1 do peak = math.max(peak, math.abs(buf[i])) end
    local sd = love.sound.newSoundData(n, RATE, 16, 1)
    for i = 0, n - 1 do sd:setSample(i, buf[i] / peak * 0.5) end
    local src = love.audio.newSource(sd, "static")
    src:setLooping(true); src:setVolume(0.45)
    return src
end

function A.init()
    local function try(name, fn) local ok, v = pcall(fn); if ok then A.s[name] = v end end
    try("siren", function()
        return make(2.4, function(t) return math.sin(2 * PI * 875 * t - 225 * 1.2 * math.cos(2 * PI * t / 1.2)) * 0.22 end, true)
    end)
    try("thud", function()
        return make(0.35, function(t) return ((love.math.random() * 2 - 1) * 0.6 + math.sin(2 * PI * 70 * t) * 0.6) * math.exp(-t * 14) end)
    end)
    try("blip", function()
        return make(0.18, function(t)
            return (t < 0.07 and math.sin(2 * PI * 1400 * t) * 0.25) or (t > 0.1 and t < 0.16 and math.sin(2 * PI * 1000 * t) * 0.25) or 0
        end)
    end)
    try("rain", function()
        local lp = 0
        local s = make(2, function() lp = lp + 0.25 * ((love.math.random() * 2 - 1) - lp); return lp * 0.7 end, true)
        s:setVolume(0)
        return s
    end)
    try("music", makeMusic)
end

function A.play(name, pitch, vol)
    local s = A.s[name]
    if not s then return end
    s:stop(); s:setPitch(pitch or 1); s:setVolume(vol or 1); s:play()
end

function A.siren(on)
    local s = A.s.siren
    if not s then return end
    if on then s:play() else s:stop() end
end

function A.music(on)
    local s = A.s.music
    if not s then return end
    if on then if not s:isPlaying() then s:play() end else s:stop() end
end

function A.rain(vol)
    local s = A.s.rain
    if not s then return end
    s:setVolume(vol)
    if vol > 0.01 then if not s:isPlaying() then s:play() end else s:stop() end
end

function A.volume(v) love.audio.setVolume(U.clamp(v, 0, 1)) end

return A
