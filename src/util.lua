-- Общие утилиты и константы
local U = {}
U.rnd, U.PI, U.MPH = love.math.random, math.pi, 5      -- 1 mph = 5 px/s
U.WORLD_W, U.WORLD_H = 8800, 7000

function U.clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function U.lerp(a, b, t) return a + (b - a) * t end
function U.approach(v, target, step)
    if v < target then return math.min(v + step, target) end
    return math.max(v - step, target)
end
function U.angleDiff(a, b) return (b - a + math.pi) % (2 * math.pi) - math.pi end
function U.dist(ax, ay, bx, by) local dx, dy = ax - bx, ay - by; return math.sqrt(dx * dx + dy * dy) end
function U.pick(t) return t[love.math.random(#t)] end
function U.mph(px) return math.floor(px / 5 + 0.5) end
function U.hhmm(minutes)
    local m = math.floor(minutes) % 1440
    return string.format("%02d:%02d", math.floor(m / 60), m % 60)
end

U.COL = {
    gold = {1, 0.82, 0.25}, red = {1, 0.35, 0.32}, green = {0.45, 0.95, 0.55},
    white = {1, 1, 1}, dim = {0.7, 0.75, 0.82}, blue = {0.4, 0.65, 1}, violet = {0.8, 0.7, 1},
}
return U
