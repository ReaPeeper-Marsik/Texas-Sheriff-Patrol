-- =========================================================================
-- TEXAS SHERIFF PATROL  v0.3   (Love2D 11.x)
--
--  W A S D  руль/газ/тормоз     Shift  ручник        Q  сирена     E  приказать остановиться
--  F  говорить / арест          Пробел или ЛКМ  шипы в точку прицела
--  Tab  MDT-планшет             Enter  принять вызов  B  подкрепление
--  L  прожектор                 C  дрон               M  музыка     H  подсказки    Esc  пауза
--
--  Модули (папка src): util, world, audio, save, weather, radio, cases, shop, mdt
-- =========================================================================
local lg, lk, lm = love.graphics, love.keyboard, love.mouse
local U = require("src.util")
local Wd = require("src.world")
local A = require("src.audio")
local Sv = require("src.save")
local rnd, PI, MPH = U.rnd, U.PI, U.MPH
local clamp, approach, angleDiff, dist, pick, mphOf, COL = U.clamp, U.approach, U.angleDiff, U.dist, U.pick, U.mph, U.COL
local WORLD_W, WORLD_H = U.WORLD_W, U.WORLD_H
local roadAt, districtAt, pointOnRoad = Wd.roadAt, Wd.districtAt, Wd.pointOnRoad
local roads, hroads, vroads = Wd.roads, Wd.hroads, Wd.vroads
local MAX_MOVING, MAX_PARKED, SPIKE_RANGE = 22, 12, 800

local S = {
    U = U, W = Wd, A = A, Sv = Sv, scene = "menu", cam = {x = 0, y = 0, s = 1}, F = {}, G = {},
    settings = {volume = 0.8, shake = true, ui = 1.0, music = true},
    shakeX = 0, shakeY = 0, view = {x0 = 0, y0 = 0, x1 = 0, y1 = 0}, pauseSel = 1,
    LOGCOL = {call = COL.gold, disp = COL.gold, unit = {0.6, 0.8, 1}, me = COL.green, news = COL.violet,
        good = COL.green, bad = COL.red, info = COL.dim},
}
local F, cam = S.F, S.cam
local G = S.G

-- модули подсистем (каждый добавляет функции в S)
require("src.weather")(S)
require("src.radio")(S)
require("src.cases")(S)
require("src.shop")(S)
require("src.mdt")(S)

-- ------------------------------ ресурсы ----------------------------------
local function loadAssets()
    local function mk(p, size)
        local ok, f = pcall(lg.newFont, p, size)
        return ok and f or lg.newFont(size)
    end
    local reg, bold = "font/DejaVuSans.ttf", "font/DejaVuSans-Bold.ttf"
    F.small, F.norm, F.bold = mk(reg, 13), mk(reg, 16), mk(bold, 17)
    F.big, F.huge, F.speed = mk(bold, 30), mk(bold, 54), mk(bold, 46)
    A.init()
    A.volume(S.settings.volume)
end

-- ------------------------------ звания и награды -------------------------
local RANKS = {{0, "Стажёр"}, {100, "Помощник шерифа"}, {300, "Сержант"}, {650, "Лейтенант"}, {1100, "Шериф округа"}}
local function rankInfo(pts)
    local idx = 1
    for i, r in ipairs(RANKS) do if pts >= r[1] then idx = i end end
    local nxt = RANKS[idx + 1]
    return idx, RANKS[idx][2], RANKS[idx][1], nxt and nxt[1]
end
S.rankInfo, S.RANKS = rankInfo, RANKS

function S.award(money, pts, rep, text, kind)
    G.money = G.money + (money or 0)
    if (money or 0) > 0 then G.shift.earned = G.shift.earned + money end
    G.pts = G.pts + (pts or 0)
    G.rep = clamp(G.rep + (rep or 0), 0, 100)
    if text then
        local parts = {}
        if money and money ~= 0 then table.insert(parts, (money > 0 and "+$" or "-$") .. math.abs(money)) end
        if pts and pts ~= 0 then table.insert(parts, (pts > 0 and "+" or "") .. pts .. " оч.") end
        if rep and rep ~= 0 then table.insert(parts, (rep > 0 and "+" or "") .. rep .. " реп.") end
        S.logMsg(text .. (#parts > 0 and ("  [" .. table.concat(parts, ", ") .. "]") or ""), kind or ((rep or 0) < 0 and "bad" or "good"))
    end
    local idx = rankInfo(G.pts)
    if idx > G.rank then G.rank = idx; S.logMsg("Новое звание: " .. RANKS[idx][2] .. "!", "good") end
end
local award = S.award
local function wrong(text, rep) G.shift.errors = G.shift.errors + 1; award(0, 0, rep, text, "bad") end

local function particle(x, y, col, n, spd, life, size)
    for _ = 1, n do
        local a, s = rnd() * PI * 2, rnd() * (spd or 120)
        table.insert(G.particles, {x = x, y = y, vx = math.cos(a) * s, vy = math.sin(a) * s,
            life = life or 0.6, max = life or 0.6, size = size or 3, col = col})
    end
end

-- ------------------------------ машины (трафик) --------------------------
local COLORS = {{0.75, 0.1, 0.1}, {0.1, 0.3, 0.7}, {0.15, 0.15, 0.17}, {0.85, 0.85, 0.85},
    {0.2, 0.5, 0.3}, {0.8, 0.65, 0.15}, {0.45, 0.45, 0.5}, {0.55, 0.25, 0.1}}
local CNAMES = {"красный", "синий", "чёрный", "белый", "зелёный", "жёлтый", "серый", "коричневый"}
S.CNAMES = CNAMES
local MODELS = {[46] = "седан", [50] = "внедорожник", [58] = "пикап", [62] = "фургон", [52] = "патрульный"}
function S.modelOf(c) return MODELS[c.len] or "седан" end

local FIRST = {"John", "Emily", "Jake", "Maria", "Tyler", "Sarah", "Luis", "Brandon", "Ashley", "Cody"}
local LAST = {"Miller", "Davis", "Garcia", "Wilson", "Reed", "Cooper", "Martinez", "Walker", "Hayes", "Brooks"}
local LETTERS = "ABCDEFGHJKLMNPRSTUVWXYZ"
function S.newPlate()
    local s = ""
    for _ = 1, 3 do local i = rnd(#LETTERS); s = s .. LETTERS:sub(i, i) end
    return string.format("%s-%03d", s, rnd(0, 999))
end

local VIOL = {
    speeding     = {label = "Превышение скорости", fine = 150},
    registration = {label = "Просрочена регистрация", fine = 100},
    insurance    = {label = "Нет страховки", fine = 120},
    license      = {label = "Просрочены права", fine = 140},
    taillight    = {label = "Неисправные стоп-сигналы", fine = 80},
    seatbelt     = {label = "Не пристёгнут ремень", fine = 60},
    parking      = {label = "Парковка в запрещённом месте", fine = 60},
    dui          = {label = "Вождение в нетрезвом виде", serious = true},
    warrant      = {label = "Находится в розыске", serious = true},
    contraband   = {label = "Хранение запрещённых предметов", serious = true},
}
S.VIOL = VIOL
local FLEE = {speeding = 0.12, registration = 0.15, insurance = 0.2, license = 0.2, taillight = 0.05,
    seatbelt = 0.05, dui = 0.35, warrant = 0.8, none = 0.04}

local function railPos(c)
    local lat = c.lat + c.weave
    if c.axis == "h" then return c.along, c.road.c + lat * c.dir end
    return c.road.c - lat * c.dir, c.along
end
local function railAngle(c)
    if c.axis == "h" then return c.dir == 1 and 0 or PI end
    return c.dir == 1 and PI / 2 or -PI / 2
end
function S.railChange(c, fn)
    local ax, ay = railPos(c)
    fn()
    local bx, by = railPos(c)
    c.ox, c.oy = c.ox + ax - bx, c.oy + ay - by
end
function S.teleportRail(c, fn)
    fn()
    c.ox, c.oy = 0, 0
    c.x, c.y = railPos(c)
    c.angle = railAngle(c)
end

function S.makeNPC(road, along, dir)
    local r = rnd()
    local viol = (r < 0.12 and "speeding") or (r < 0.18 and "dui") or (r < 0.24 and "registration") or (r < 0.28 and "insurance")
        or (r < 0.32 and "warrant") or (r < 0.38 and "taillight") or (r < 0.43 and "seatbelt") or (r < 0.47 and "license") or nil
    local lane = road.w * 0.25
    local ci = rnd(#COLORS)
    local c = {
        axis = road.axis, road = road, dir = dir, along = along, speed = 0,
        lat = lane, latTarget = lane, weave = 0, ox = 0, oy = 0,
        factor = 0.92 + rnd() * 0.12, state = "driving", viol = viol,
        color = COLORS[ci], colorName = CNAMES[ci], len = pick({46, 50, 58}),
        name = pick(FIRST) .. " " .. pick(LAST), plate = S.newPlate(), health = 100, wob = rnd() * 6.28,
        hitTimer = 0, punctured = false, punctureT = 0, fleeSpeed = 420 + rnd() * 100, escapeT = 0, stopT = 0, disT = 0,
        contra = rnd() < 0.07 and pick({"drugs", "weapon"}) or nil,
        pass = (rnd() < 0.1 and "kid") or (rnd() < 0.06 and "dog") or nil, smell = rnd() < 0.75,
    }
    if viol == "speeding" then c.factor = 1.3 + rnd() * 0.4 end
    if viol == "dui" then c.factor = 0.8 end
    c.speed = road.limit * MPH * c.factor
    c.x, c.y = railPos(c)
    c.angle = railAngle(c)
    return c
end

local function spawnMoving()
    for _ = 1, 12 do
        local road = pick(roads)
        local len = road.axis == "h" and WORLD_W or WORLD_H
        local c = S.makeNPC(road, rnd(200, len - 200), rnd(2) == 1 and 1 or -1)
        if dist(c.x, c.y, G.player.x, G.player.y) > 800 then table.insert(G.npcs, c); return c end
    end
end

local function spawnParked()
    for _ = 1, 14 do
        local road = pick(roads)
        local len = road.axis == "h" and WORLD_W or WORLD_H
        local along = rnd(250, len - 250)
        local x, y = pointOnRoad(road, along, road.w / 2 + 26)
        local ok = districtAt(x, y).id == "town" and dist(x, y, G.player.x, G.player.y) > 700
        for _, k in ipairs(road.axis == "h" and vroads or hroads) do
            if math.abs(along - k.c) < k.w / 2 + 70 then ok = false end
        end
        if ok then
            local c = S.makeNPC(road, along, rnd(2) == 1 and 1 or -1)
            c.state = "parked"; c.speed = 0; c.lat = road.w / 2 + 26; c.latTarget = c.lat
            c.zone = rnd() < 0.45
            c.viol = c.zone and "parking" or nil
            c.contra = nil; c.pass = nil
            c.x, c.y = railPos(c); c.angle = railAngle(c)
            table.insert(G.npcs, c)
            return c
        end
    end
end

local function startFlee(c)
    c.state = "fleeing"; c.wasFleeing = true
    G.shift.chases = G.shift.chases + 1
    S.logMsg("Водитель " .. c.plate .. " не остановился! ПОГОНЯ!", "bad")
end

local function npcAhead(c)
    local best = 1e9
    for _, o in ipairs(G.npcs) do
        if o ~= c and o.axis == c.axis and o.road == c.road and o.dir == c.dir and math.abs(o.lat - c.lat) < 45 then
            local d = (o.along - c.along) * c.dir
            if d > 0 and d < best then best = d end
        end
    end
    return best
end

local function updateNPC(c, dt)
    local road = c.road
    if c.state == "parked" then
        c.x, c.y = railPos(c); c.angle = railAngle(c); c.speed = 0
        return
    end
    local wet = G.wet or 0
    local target = road.limit * MPH * c.factor * (1 - 0.15 * wet)
    local accel, brake = 240, 420
    if c.state == "fleeing" then target = c.fleeSpeed
    elseif c.state == "pullover" then target = 0; brake = 320
    elseif c.state == "stopped" or c.state == "disabled" then target = 0; brake = 600
    elseif c.state == "unit" then target = c.uTarget or 290; brake = 500 end
    if c.state == "driving" or c.state == "unit" then
        local gap = npcAhead(c)
        if gap < 110 then target = 0 elseif gap < 230 then target = math.min(target, 70) end
        if c.state == "driving" and c.hitTimer > 0 then target = 0 end
    end
    c.hitTimer = math.max(0, c.hitTimer - dt)
    if c.punctured then
        c.punctureT = c.punctureT + dt
        target = math.min(target, math.max(0, 170 - 30 * c.punctureT))
    end
    c.speed = approach(c.speed, target, (target > c.speed and accel or brake) * dt)

    if c.state == "pullover" or c.state == "stopped" or (c.state == "unit" and c.pull) then c.latTarget = road.w / 2 + 26
    elseif c.state ~= "disabled" then c.latTarget = c.laneOverride or road.w * 0.25 end
    c.lat = approach(c.lat, c.latTarget, 60 * dt)
    local weaving = c.viol == "dui" and c.state == "driving"
    c.weave = approach(c.weave, weaving and math.sin(G.t * 2.4 + c.wob) * 34 or 0, 120 * dt)

    local prev = c.along
    c.along = c.along + c.dir * c.speed * dt
    local len = c.axis == "h" and WORLD_W or WORLD_H
    if c.along < 100 or c.along > len - 100 then
        S.railChange(c, function() c.dir = -c.dir; c.along = clamp(c.along, 100, len - 100) end)
    end

    if c.state == "driving" or c.state == "fleeing" or c.state == "unit" then
        for _, r in ipairs(c.axis == "h" and vroads or hroads) do
            if (prev - r.c) * (c.along - r.c) < 0 then
                local turn, nd
                if c.state == "unit" then turn, nd = S.unitTurn(c)
                else turn = rnd() < (c.state == "fleeing" and 0.5 or 0.3) end
                if turn then
                    S.railChange(c, function()
                        c.along = road.c
                        c.axis = (c.axis == "h") and "v" or "h"
                        c.road = r
                        c.dir = nd or (rnd(2) == 1 and 1 or -1)
                    end)
                    c.speed = c.speed * 0.7
                end
                break
            end
        end
    end

    local rx, ry = railPos(c)
    local k = math.min(1, dt * 6)
    c.ox, c.oy = c.ox * (1 - k), c.oy * (1 - k)
    c.x, c.y = rx + c.ox, ry + c.oy
    c.angle = c.angle + clamp(angleDiff(c.angle, railAngle(c)), -dt * 8, dt * 8)

    if c.state == "pullover" and c.speed < 3 and math.abs(c.lat - c.latTarget) < 2 then
        c.state = "stopped"; c.speed = 0
        S.logMsg("Машина " .. c.plate .. " остановлена. Подойди и нажми F", "info")
    elseif c.state == "stopped" then
        c.stopT = c.stopT + dt
        if c.stopT > 90 then c.state = "driving"; c.stopT = 0 end
    elseif c.state == "fleeing" then
        if c.health <= 0 or (c.punctured and c.speed < 25) then
            c.state = "disabled"; c.speed = 0
            S.logMsg("Подозреваемый остановлен! Подойди и нажми F для ареста", "good")
        end
        local d = dist(c.x, c.y, G.player.x, G.player.y)
        c.escapeT = d > 1500 and c.escapeT + dt or math.max(0, c.escapeT - dt)
        if c.escapeT > 7 then
            c.dead = true
            award(0, 0, -4, "Подозреваемый " .. c.plate .. " скрылся", "bad")
        end
    elseif c.state == "disabled" then
        c.disT = c.disT + dt
        if c.disT > 45 then
            c.dead = true
            if c.wasFleeing then award(0, 0, -3, "Подозреваемый ушёл пешком", "bad") end
        end
    elseif c.state == "driving" and c.punctured and c.speed < 8 then
        c.state = "disabled"
    end
end

-- ------------------------------ шипы -------------------------------------
local function puncture(c)
    if c.punctured then return end
    c.punctured = true; c.punctureT = 0
    particle(c.x, c.y, {1, 0.8, 0.3}, 14, 220, 0.5, 2)
    A.play("thud")
    if c.state == "fleeing" then S.logMsg("Шины подозреваемого пробиты! Он теряет скорость", "good")
    else award(0, 0, -2, "Гражданский наехал на шипы", "bad") end
end

function S.placeStripAt(x, y, angle, len)
    table.insert(G.strips, {x = x, y = y, angle = angle, len = len, age = 0})
end

local function placeStrip()
    local p = G.player
    if G.spikeCharges <= 0 then S.logMsg("Шипы закончились, подожди перезарядки", "bad"); return end
    local mx, my = lm.getPosition()
    local W, H = lg.getDimensions()
    mx, my = (mx - W / 2) / cam.s + cam.x, (my - H / 2) / cam.s + cam.y
    local d = dist(p.x, p.y, mx, my)
    if d > SPIKE_RANGE then local k = SPIKE_RANGE / d; mx, my = p.x + (mx - p.x) * k, p.y + (my - p.y) * k end
    local r = roadAt(mx, my)
    if not r then S.logMsg("Шипы можно ставить только на дорогу", "bad"); return end
    local x, y, angle = mx, my, 0
    if r.axis == "h" then y = r.c; angle = PI / 2 else x = r.c end
    S.placeStripAt(x, y, angle, r.w)
    G.spikeCharges = G.spikeCharges - 1
    A.play("blip")
end

local function updateStrips(dt)
    for i = #G.strips, 1, -1 do
        local s = G.strips[i]
        s.age = s.age + dt
        local ca, sa = math.cos(s.angle), math.sin(s.angle)
        for _, c in ipairs(G.npcs) do
            if not c.punctured and not c.unit and c.state ~= "parked" then
                local dx, dy = c.x - s.x, c.y - s.y
                local lx, ly = dx * ca + dy * sa, -dx * sa + dy * ca
                if math.abs(lx) < s.len / 2 and math.abs(ly) < 26 then puncture(c) end
            end
        end
        if s.age > 60 then table.remove(G.strips, i) end
    end
end

-- ------------------------------ вызовы диспетчера ------------------------
local CALL_TYPES = {
    {id = "accident",    text = "ДТП без пострадавших",        time = 4, money = 250, pts = 25, rep = 3, code = "Код 3", pool = "any"},
    {id = "disturbance", text = "Нарушение порядка",           time = 5, money = 200, pts = 20, rep = 2, code = "Код 2", pool = "town"},
    {id = "medical",     text = "Сопроводить скорую",          time = 4, money = 180, pts = 18, rep = 3, code = "Код 3", pool = "any"},
    {id = "suspicious",  text = "Подозрительный автомобиль",   time = 3, money = 150, pts = 15, rep = 1, code = "Код 2", pool = "any"},
    {id = "ped",         text = "Пьяный пешеход на дороге",    time = 4, money = 120, pts = 14, rep = 2, code = "Код 2", pool = "town"},
    {id = "livestock",   text = "Скот на дороге",              time = 4, money = 100, pts = 12, rep = 2, code = "Код 2", pool = "farm"},
    {id = "tourist",     text = "Турист застрял в песке",      time = 5, money = 160, pts = 16, rep = 2, code = "Код 2", pool = "desert"},
}

local function spawnCall()
    local road, along, x, y
    for _ = 1, 12 do
        road = pick(roads)
        local len = road.axis == "h" and WORLD_W or WORLD_H
        along = rnd(300, len - 300)
        x, y = pointOnRoad(road, along, road.w / 2 + 40)
        if dist(x, y, G.player.x, G.player.y) > 1200 then break end
    end
    local d = districtAt(x, y)
    local pool = {}
    for _, t in ipairs(CALL_TYPES) do if t.pool == "any" or t.pool == d.id then table.insert(pool, t) end end
    local ct = pick(pool)
    G.callId = G.callId + 1
    table.insert(G.calls, {id = G.callId, type = ct, road = road, along = along, x = x, y = y, t = 0, age = 0, progress = 0,
        status = "pending", stolen = ct.id == "suspicious" and rnd() < 0.5, color = pick(COLORS)})
    S.dispatch(("%s: %s, %s. Кто примет? (Enter)"):format(ct.code, ct.text, S.locOf(x, y)), "call")
end

local function updateCalls(dt)
    G.callTimer = G.callTimer - dt
    local active = 0
    for _, c in ipairs(G.calls) do if c.status ~= "taken" then active = active + 1 end end
    if G.callTimer <= 0 and active < 3 then spawnCall(); G.callTimer = rnd(30, 50) end
    local p = G.player
    local speed = math.sqrt(p.vx ^ 2 + p.vy ^ 2)
    for i = #G.calls, 1, -1 do
        local c = G.calls[i]
        c.t = c.t + dt; c.age = c.age + dt
        if c.status == "taken" then
            if c.t > 200 then table.remove(G.calls, i) end
        else
            local near = dist(p.x, p.y, c.x, c.y) < 130 and speed < 40 * MPH
            if near and c.status == "pending" then S.acceptCall(c) end
            if near then c.progress = c.progress + dt else c.progress = math.max(0, c.progress - dt * 0.5) end
            if c.progress >= c.type.time then
                G.shift.calls = G.shift.calls + 1
                award(c.type.money, c.type.pts, c.type.rep, "Вызов закрыт: " .. c.type.text)
                if c.stolen then
                    local npc = S.makeNPC(c.road, c.along, rnd(2) == 1 and 1 or -1)
                    npc.viol = "warrant"; npc.state = "fleeing"; npc.wasFleeing = true; npc.speed = 200
                    table.insert(G.npcs, npc)
                    S.logMsg("Авто угнано! Водитель уезжает: ПОГОНЯ!", "bad")
                end
                table.remove(G.calls, i)
                G.callTimer = math.min(G.callTimer, rnd(15, 25))
            elseif c.t > 140 then
                table.remove(G.calls, i)
                award(0, 0, -2, "Вызов пропущен", "bad")
            end
        end
    end
end

-- ------------------------------ остановка и диалог -----------------------
local function findTarget(range, minDot)
    local p = G.player
    local fx, fy = math.cos(p.angle), math.sin(p.angle)
    local best, bd
    for _, c in ipairs(G.npcs) do
        if c.state == "driving" then
            local dx, dy = c.x - p.x, c.y - p.y
            local d = math.sqrt(dx * dx + dy * dy)
            if d > 1 and d < range and (dx * fx + dy * fy) / d > minDot and (not bd or d < bd) then best, bd = c, d end
        end
    end
    return best
end

local function stopReason(c)
    if c.viol == "speeding" then return string.format("Превышение: %d mph при лимите %d", mphOf(c.speed), c.road.limit)
    elseif c.viol == "dui" then return "Нестабильное вождение (виляет по полосе)"
    elseif c.viol == "taillight" then return "Не горит стоп-сигнал" end
    return "Плановая проверка документов"
end

local function orderStop()
    if not G.siren then S.logMsg("Сначала включи сирену (Q)", "bad"); return end
    local c = findTarget(420, 0.8)
    if not c then S.logMsg("Впереди нет машины. Подъедь ближе и держи её перед собой", "bad"); return end
    c.reason = stopReason(c)
    S.radio("Юнит 1", ("Остановка транспорта, номер %s, %s."):format(c.plate, c.road.name), "me")
    if rnd() < FLEE[c.viol or "none"] then startFlee(c)
    else
        c.state = "pullover"
        S.logMsg("Водитель " .. c.plate .. " включил поворотник и съезжает на обочину", "info")
    end
end

local function nearestCar(state, range)
    local p, best, bd = G.player, nil, range
    for _, c in ipairs(G.npcs) do
        if c.state == state then
            local d = dist(p.x, p.y, c.x, c.y)
            if d < bd then best, bd = c, d end
        end
    end
    return best
end

local STATEMENTS = {
    speeding = {"Я просто торопился на работу.", "Я не заметил ограничения."},
    dui = {"Я выпил только одно пиво.", "Я вообще ничего не пил!"},
    registration = {"Регистрацию я продлил, честно."},
    insurance = {"Страховка где-то в бардачке..."},
    warrant = {"Я ничего не нарушал, отпустите!"},
    license = {"Права дома, но они действительны."},
    taillight = {"Не знал, что фонарь перегорел."},
    seatbelt = {"Ремень заедает, вот и не пристегнул."},
    none = {"Здравствуйте, офицер. Что-то случилось?", "Добрый день. Я что-то нарушил?"},
}
local LIARS = {dui = true, registration = true, insurance = true, license = true, warrant = true}
local OPT_LABELS = {docs = "Проверить документы", breath = "Алкотестер", search = "Обыск машины", ticket = "Выписать штраф",
    warn = "Предупреждение", arrest = "Арестовать", tow = "Вызвать эвакуатор", release = "Отпустить"}

local function dlgAdd(text, col) table.insert(G.dialog.lines, {text = text, col = col or COL.white}) end

local function openDialog(c)
    local d = {car = c, lines = {}, known = {}, cause = false, fleeRolled = false}
    G.dialog = d
    S.scene = "dialog"
    if c.state == "parked" then
        dlgAdd("Припаркованная машина. Водителя рядом нет.")
        dlgAdd(c.zone and "Стоит у красного бордюра (парковка запрещена)." or "Стоит на обычной стоянке.", c.zone and COL.gold or COL.dim)
        d.opts = {"ticket", "tow", "release"}
    else
        if not c.counted then c.counted = true; G.shift.stops = G.shift.stops + 1 end
        dlgAdd("Водитель: «" .. pick(STATEMENTS[c.viol or "none"]) .. "»", COL.dim)
        if c.contra then dlgAdd("Водитель заметно нервничает.", COL.gold); d.cause = true end
        if c.viol == "dui" and c.smell then dlgAdd("От водителя пахнет алкоголем.", COL.gold); d.cause = true end
        if c.viol == "taillight" then dlgAdd("У машины не горит стоп-сигнал.", COL.gold) end
        if c.viol == "seatbelt" then dlgAdd("Водитель не пристёгнут.", COL.gold) end
        if c.pass == "kid" then dlgAdd("На заднем сиденье ребёнок.", COL.dim)
        elseif c.pass == "dog" then dlgAdd("На заднем сиденье собака.", COL.dim) end
        d.opts = {"docs", "breath", "search", "ticket", "warn", "arrest", "tow", "release"}
    end
end

local function vioOf(c)
    if c.contraFound then return VIOL.contraband end
    return c.viol and VIOL[c.viol]
end

local function endStop(c, mode)
    G.dialog = nil
    S.scene = "play"
    if mode == "remove" then c.dead = true
    elseif mode == "release" then
        if c.state ~= "parked" then c.state = "driving"; c.stopT = 0 end
        if not (c.caseVan or c.caseBoss or c.bolo) then c.viol = nil; c.contraFound = nil end
    end
end

local function dialogAction(id)
    local d, c = G.dialog, G.dialog.car
    local v = vioOf(c)
    local function revealed(kind)
        d.known[kind] = true
        if LIARS[kind] then dlgAdd("Водитель солгал в своих показаниях.", COL.red) end
    end
    if id == "docs" then
        if d.docs then return end
        d.docs = true; c.looked = true
        dlgAdd(c.viol == "license" and "Права: ПРОСРОЧЕНЫ!" or "Права: действительны.", c.viol == "license" and COL.red)
        if c.viol == "license" then revealed("license") end
        dlgAdd(c.viol == "registration" and "Регистрация: ПРОСРОЧЕНА!" or "Регистрация: в порядке.", c.viol == "registration" and COL.red)
        if c.viol == "registration" then revealed("registration") end
        dlgAdd(c.viol == "insurance" and "Страховка: ОТСУТСТВУЕТ!" or "Страховка: в порядке.", c.viol == "insurance" and COL.red)
        if c.viol == "insurance" then revealed("insurance") end
        dlgAdd(c.viol == "warrant" and "База данных: ЕСТЬ ОРДЕР НА АРЕСТ!" or "База данных: чисто.", c.viol == "warrant" and COL.red)
        if c.viol == "warrant" then
            revealed("warrant")
            if not d.fleeRolled then
                d.fleeRolled = true
                if rnd() < 0.45 then
                    G.dialog = nil; S.scene = "play"; startFlee(c)
                end
            end
        end
    elseif id == "breath" then
        if d.breath then return end
        d.breath = true
        if c.viol == "dui" then dlgAdd("Алкотестер: 0.14%, ВЫШЕ НОРМЫ!", COL.red); revealed("dui")
        else dlgAdd("Алкотестер: 0.00%, трезв.") end
    elseif id == "search" then
        if d.searched then return end
        d.searched = true
        if not (d.cause or d.known.warrant or d.known.dui) then
            wrong("Обыск без оснований: водитель подаст жалобу", -3)
            dlgAdd("Обыск без оснований!", COL.red)
        end
        if c.contra then
            c.contraFound = true
            dlgAdd(c.contra == "drugs" and "Найдены наркотики!" or "Найдено незаконное оружие!", COL.red)
        else dlgAdd("В машине ничего запрещённого.") end
    elseif id == "ticket" then
        if not v then wrong("Штраф без нарушения: водитель жалуется", -4)
        elseif v.serious then award(100, 5, -1, "Штрафа мало: нарушение серьёзное", "info"); G.shift.fines = G.shift.fines + 1
        else award(v.fine, 12, 2, "Штраф выписан: " .. v.label); G.shift.fines = G.shift.fines + 1 end
        if v and c.race then S.raceResolved(c); c.race = nil end
        if c.state == "parked" and v then c.zone = false end
        endStop(c, "release")
    elseif id == "warn" then
        if not v then award(0, 2, 1, "Водитель благодарит за вежливость")
        elseif v.serious then wrong("Опасного водителя отпустили с предупреждением", -3)
        else award(0, 5, 1, "Устное предупреждение"); G.shift.warnings = G.shift.warnings + 1 end
        if v and v.serious and c.pass == "kid" then wrong("Нетрезвый водитель уехал с ребёнком!", -3) end
        endStop(c, "release")
    elseif id == "arrest" then
        if v and v.serious then
            G.shift.arrests = G.shift.arrests + 1
            award(300, 40 + ((c.pass == "kid" and c.viol == "dui") and 10 or 0), 5, "Арест: " .. v.label)
            if c.pass == "kid" then S.logMsg("Ребёнка передали службе опеки.", "info") end
            if c.race then S.raceResolved(c); c.race = nil end
            c.arrested = true
            S.caseArrest(c)
            endStop(c, "remove")
        else
            wrong("Необоснованный арест!", -6)
            endStop(c, "release")
        end
    elseif id == "tow" then
        local k = c.viol
        if k == "registration" or k == "insurance" or k == "license" or k == "parking" or k == "dui" or k == "warrant" then
            G.shift.tows = G.shift.tows + 1
            award(80, 8, 1, "Эвакуатор вызван")
            endStop(c, "remove")
        else
            wrong("Необоснованная эвакуация", -3)
            endStop(c, "release")
        end
    elseif id == "release" then
        if d.known.warrant or d.known.dui or c.contraFound then wrong("Ты отпустил нарушителя", -3)
        else S.logMsg("Водитель уехал", "info") end
        if c.pass == "kid" and d.known.dui then wrong("Нетрезвый водитель уехал с ребёнком!", -3) end
        endStop(c, "release")
    end
end

local function interact()
    local c = nearestCar("stopped", 120) or nearestCar("parked", 110)
    if c then openDialog(c); return end
    c = nearestCar("disabled", 120)
    if c and c.wasFleeing then
        G.shift.arrests = G.shift.arrests + 1
        award(300 + (c.viol == "warrant" and 200 or 0), 35, 6, "Подозреваемый арестован после погони")
        c.arrested = true
        S.caseArrest(c)
        c.dead = true
    end
end

-- ------------------------------ игрок ------------------------------------
local function impact(v)
    local p = G.player
    if v > 140 and p.thudCD <= 0 then
        G.shake = math.max(G.shake, math.min(v / 40, 10)); p.thudCD = 0.3; A.play("thud")
    end
end

local function updatePlayer(dt, nocontrol)
    local p, st = G.player, G.stats
    local throttle, steer, hand = 0, 0, false
    if not nocontrol then
        throttle = (lk.isDown("w", "up") and 1 or 0) - (lk.isDown("s", "down") and 1 or 0)
        steer = (lk.isDown("d", "right") and 1 or 0) - (lk.isDown("a", "left") and 1 or 0)
        hand = lk.isDown("lshift", "rshift")
    end
    local fx, fy = math.cos(p.angle), math.sin(p.angle)
    local rx, ry = -fy, fx
    local vf, vl = p.vx * fx + p.vy * fy, p.vx * rx + p.vy * ry
    if throttle > 0 then vf = vf + (vf < 0 and 900 or st.accel) * dt
    elseif throttle < 0 then vf = vf - (vf > 0 and 900 or 280) * dt
    else vf = vf * (1 - (nocontrol and 0.3 or 0.8) * dt) end
    vf = vf - vf * (roadAt(p.x, p.y) and st.drag or 2.2) * dt
    local grip = (hand and 1.6 or st.grip) * (1 - 0.3 * (G.wet or 0))
    vl = vl * math.exp(-grip * dt)

    local sf = clamp(math.abs(vf) / 120, 0, 1) * (1 - 0.35 * clamp(math.abs(vf) / 620, 0, 1))
    p.angle = p.angle + steer * 2.7 * sf * (vf >= 0 and 1 or -1) * dt * (hand and 1.35 or 1)
    fx, fy = math.cos(p.angle), math.sin(p.angle); rx, ry = -fy, fx
    p.vx, p.vy = fx * vf + rx * vl, fy * vf + ry * vl
    p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
    p.thudCD = math.max(0, p.thudCD - dt)
    if math.abs(vl) > 140 and rnd() < 0.6 then particle(p.x - fx * 18, p.y - fy * 18, {0.9, 0.9, 0.9}, 1, 25, 0.7, 5) end

    if p.x < 30 then p.x = 30; p.vx = math.abs(p.vx) * 0.3; impact(60) end
    if p.x > WORLD_W - 30 then p.x = WORLD_W - 30; p.vx = -math.abs(p.vx) * 0.3 end
    if p.y < 30 then p.y = 30; p.vy = math.abs(p.vy) * 0.3 end
    if p.y > WORLD_H - 30 then p.y = WORLD_H - 30; p.vy = -math.abs(p.vy) * 0.3 end

    for _, b in ipairs(Wd.buildings) do
        if p.x > b.x - 30 and p.x < b.x + b.w + 30 and p.y > b.y - 30 and p.y < b.y + b.h + 30 then
            local cx, cy = clamp(p.x, b.x, b.x + b.w), clamp(p.y, b.y, b.y + b.h)
            local dx, dy = p.x - cx, p.y - cy
            local d = math.sqrt(dx * dx + dy * dy)
            if d < 22 then
                if d < 0.01 then dx, dy, d = 0, -1, 1 end
                local nx, ny = dx / d, dy / d
                p.x, p.y = cx + nx * 22, cy + ny * 22
                local vn = p.vx * nx + p.vy * ny
                if vn < 0 then p.vx = p.vx - 1.5 * vn * nx; p.vy = p.vy - 1.5 * vn * ny; impact(-vn) end
            end
        end
    end

    for _, c in ipairs(G.npcs) do
        local dx, dy = p.x - c.x, p.y - c.y
        local d2 = dx * dx + dy * dy
        if d2 < 40 * 40 and d2 > 0.01 then
            local d = math.sqrt(d2)
            local nx, ny = dx / d, dy / d
            local rvx, rvy = p.vx - math.cos(c.angle) * c.speed, p.vy - math.sin(c.angle) * c.speed
            local vn = rvx * nx + rvy * ny
            p.x, p.y = p.x + nx * (40 - d), p.y + ny * (40 - d)
            if vn < 0 then
                p.vx = p.vx - 1.3 * vn * nx; p.vy = p.vy - 1.3 * vn * ny
                local imp = -vn
                c.speed = math.max(0, c.speed - imp * 0.25)
                if imp > 90 then
                    impact(imp)
                    particle((p.x + c.x) / 2, (p.y + c.y) / 2, {1, 0.8, 0.3}, 6, 160, 0.4, 2)
                    if c.state == "fleeing" then c.health = c.health - imp * 0.12 * st.ramMul
                    elseif c.state ~= "disabled" then
                        c.hitTimer = 3
                        if G.hitCD <= 0 then award(0, 0, -2, "Столкновение с гражданским", "bad"); G.hitCD = 2 end
                    end
                end
            end
        end
    end
end

-- ------------------------------ сохранение -------------------------------
function S.saveData(moneyOverride)
    local life = {}
    for _, k in ipairs({"stops", "fines", "warnings", "arrests", "calls", "cases"}) do
        life[k] = (G.lifeBase[k] or 0) + (G.shift[k] or 0)
    end
    return {money = moneyOverride or G.money, pts = G.pts, up = G.up, life = life, caseNo = G.caseNo, settings = S.settings}
end
function S.saveNow() Sv.write(S.saveData()) end
function S.endShift() S.saveNow(); S.scene = "report"; A.siren(false) end

-- ------------------------------ новая игра -------------------------------
local function newGame(data)
    data = data or {}
    S.G = {
        t = 0, money = data.money or 0, pts = data.pts or 0, rep = 60, rank = rankInfo(data.pts or 0),
        up = data.up or {}, lifeBase = data.life or {}, caseNo = data.caseNo or 0, caseCd = 100, case = nil,
        shift = {stops = 0, fines = 0, warnings = 0, arrests = 0, calls = 0, cases = 0, errors = 0, earned = 0, lookups = 0, tows = 0, chases = 0},
        npcs = {}, strips = {}, calls = {}, log = {}, hist = {}, particles = {}, units = {}, bolos = {}, seen = {}, sched = {},
        shake = 0, hitCD = 0, callTimer = 14, callId = 0, spikeCharges = 3, spikeTimer = 0, siren = false, spot = false,
        help = false, radar = nil, dialog = nil, drone = {on = false, t = 0, cd = 0}, backupCd = 0,
        evT = rnd(150, 240), boloT = rnd(120, 200), newsT = rnd(40, 80), chatT = rnd(20, 40), saveT = 30, wet = 0,
        player = {x = 1500, y = 842, angle = 0, vx = 0, vy = 0, thudCD = 0},
    }
    G = S.G
    S.computeStats()
    G.spikeCharges = G.stats.maxSpikes
    S.wxInit()
    for _ = 1, MAX_MOVING do spawnMoving() end
    for _ = 1, MAX_PARKED do spawnParked() end
    S.unitsInit()
    A.siren(false)
    S.updateCamera(0, true)
    S.dispatch("Смена началась. Юнит 1, удачи. Все юниты на связи.", "disp")
end

-- ------------------------------ обновление -------------------------------
function S.updateCamera(dt, snap)
    local p = G.player
    local sp = math.sqrt(p.vx ^ 2 + p.vy ^ 2)
    local H = lg.getHeight()
    local tx, ty = p.x + p.vx * 0.35, p.y + p.vy * 0.35
    local ts = (1.05 - 0.35 * clamp(sp / 600, 0, 1)) * (H / 720) * (G.drone.on and 0.5 or 1)
    if snap then cam.x, cam.y, cam.s = tx, ty, ts; return end
    local k = 1 - math.exp(-dt * 4)
    cam.x, cam.y, cam.s = cam.x + (tx - cam.x) * k, cam.y + (ty - cam.y) * k, cam.s + (ts - cam.s) * k
end

local function updateSimple(dt)
    G.t = G.t + dt
    for _, c in ipairs(G.npcs) do updateNPC(c, dt) end
end

local function updatePlay(dt, nocontrol)
    G.t = G.t + dt
    S.wxUpdate(dt)
    G.wet = S.wxWet()
    G.hitCD = math.max(0, G.hitCD - dt)
    updatePlayer(dt, nocontrol)
    for _, c in ipairs(G.npcs) do updateNPC(c, dt) end
    updateStrips(dt)
    updateCalls(dt)
    S.radioUpdate(dt)
    S.caseUpdate(dt)
    S.eventsUpdate(dt)

    G.radar = findTarget(G.stats.radarRange, 0.93)
    local r = G.radar
    if r and r ~= G.lastRadar then
        G.lastRadar = r
        local found = false
        for _, s in ipairs(G.seen) do if s.plate == r.plate then found = true; break end end
        if not found then
            table.insert(G.seen, 1, {plate = r.plate, desc = r.colorName .. " " .. S.modelOf(r), mph = mphOf(r.speed)})
            if #G.seen > 8 then table.remove(G.seen) end
        end
    elseif not r then G.lastRadar = nil end

    for i = #G.particles, 1, -1 do
        local q = G.particles[i]
        q.life = q.life - dt
        q.x, q.y = q.x + q.vx * dt, q.y + q.vy * dt
        if q.life <= 0 then table.remove(G.particles, i) end
    end
    local moving, parked = 0, 0
    for i = #G.npcs, 1, -1 do
        local c = G.npcs[i]
        if c.dead then table.remove(G.npcs, i)
        elseif c.state == "parked" then parked = parked + 1
        elseif not c.unit then moving = moving + 1 end
    end
    for _ = 1, MAX_MOVING - moving do spawnMoving() end
    for _ = 1, MAX_PARKED - parked do spawnParked() end

    if G.spikeCharges < G.stats.maxSpikes then
        G.spikeTimer = G.spikeTimer + dt
        if G.spikeTimer >= G.stats.spikeRecharge then G.spikeCharges = G.spikeCharges + 1; G.spikeTimer = 0 end
    end
    if Wd.nearStation(G.player.x, G.player.y) then G.spikeCharges = G.stats.maxSpikes end
    local dr = G.drone
    if dr.on then dr.t = dr.t - dt; if dr.t <= 0 then dr.on = false; dr.cd = 45; S.logMsg("Дрон вернулся на базу", "info") end
    else dr.cd = math.max(0, dr.cd - dt) end

    G.shake = math.max(0, G.shake - dt * 25)
    G.saveT = G.saveT - dt
    if G.saveT <= 0 then G.saveT = 30; S.saveNow() end
    if G.rep <= 0 then
        S.scene = "over"; A.siren(false)
        Sv.write(S.saveData(math.floor(G.money * 0.75)))
    end
    S.updateCamera(dt)
end

-- ------------------------------ отрисовка: мир ---------------------------
function S.applyCam(W, H)
    lg.translate(W / 2 + S.shakeX, H / 2 + S.shakeY)
    lg.scale(cam.s)
    lg.translate(-cam.x, -cam.y)
end

function S.worldText(str, x, y, font, col, w)
    w = w or 160
    lg.push(); lg.translate(x, y); lg.scale(1 / cam.s)
    lg.setFont(font); lg.setColor(col)
    lg.printf(str, -w / 2, 0, w, "center")
    lg.pop()
end

local function drawCarBody(x, y, angle, len, color, c)
    lg.push(); lg.translate(x, y); lg.rotate(angle)
    local w = 26
    lg.setColor(0, 0, 0, 0.28); lg.rectangle("fill", -len / 2 + 3, -w / 2 + 4, len, w, 6, 6)
    lg.setColor(color); lg.rectangle("fill", -len / 2, -w / 2, len, w, 6, 6)
    lg.setColor(0.1, 0.14, 0.18, 0.95)
    lg.rectangle("fill", -len * 0.1, -w / 2 + 3, len * 0.3, w - 6, 3, 3)
    lg.rectangle("fill", -len * 0.4, -w / 2 + 4, len * 0.12, w - 8, 2, 2)
    lg.setColor(1, 0.95, 0.7); lg.rectangle("fill", len / 2 - 4, -w / 2 + 2, 4, 5); lg.rectangle("fill", len / 2 - 4, w / 2 - 7, 4, 5)
    lg.setColor(0.8, 0.1, 0.1); lg.rectangle("fill", -len / 2, -w / 2 + 2, 3, 5); lg.rectangle("fill", -len / 2, w / 2 - 7, 3, 5)
    if c and c.viol == "taillight" then
        lg.setColor(0.2, 0.05, 0.05); lg.rectangle("fill", -len / 2, w / 2 - 7, 3, 5)
        if math.floor(G.t * 3) % 2 == 0 then lg.rectangle("fill", -len / 2, -w / 2 + 2, 3, 5) end
    end
    lg.pop()
end

local function drawPolice(x, y, angle, lights)
    local len, w = 52, 26
    lg.push(); lg.translate(x, y); lg.rotate(angle)
    lg.setColor(0, 0, 0, 0.3); lg.rectangle("fill", -len / 2 + 3, -w / 2 + 4, len, w, 6, 6)
    lg.setColor(0.08, 0.08, 0.1); lg.rectangle("fill", -len / 2, -w / 2, len, w, 6, 6)
    lg.setColor(0.95, 0.95, 0.97); lg.rectangle("fill", -len * 0.2, -w / 2, len * 0.45, w)
    lg.setColor(0.1, 0.14, 0.18); lg.rectangle("fill", -len * 0.1, -w / 2 + 3, len * 0.28, w - 6, 3, 3)
    lg.setColor(0.85, 0.65, 0.15); lg.rectangle("fill", -len * 0.2 + 2, -2, 10, 4)
    lg.setColor(1, 0.95, 0.7); lg.rectangle("fill", len / 2 - 4, -w / 2 + 2, 4, 5); lg.rectangle("fill", len / 2 - 4, w / 2 - 7, 4, 5)
    local phase = math.floor(G.t * 7) % 2 == 0
    lg.setColor(lights and phase and {1, 0.1, 0.1} or {0.45, 0.1, 0.1}); lg.rectangle("fill", -4, -w / 2 + 3, 8, 9)
    lg.setColor(lights and not phase and {0.2, 0.45, 1} or {0.1, 0.18, 0.45}); lg.rectangle("fill", -4, w / 2 - 12, 8, 9)
    if lights then
        lg.setColor(phase and {1, 0.1, 0.1, 0.22} or {0.15, 0.4, 1, 0.22})
        lg.circle("fill", 0, phase and -12 or 12, 46)
    end
    lg.pop()
end

local function drawCallSite(c)
    local id = c.type.id
    local acc = c.status == "accepted"
    local pulse = 0.5 + 0.5 * math.sin(G.t * 4)
    if c.status ~= "taken" then
        lg.setColor(1, 0.85, 0.2, (acc and 0.18 or 0.08) + 0.1 * pulse * (acc and 1 or 0.5)); lg.circle("fill", c.x, c.y, 120)
        lg.setColor(1, 0.85, 0.2, acc and 0.9 or 0.5); lg.setLineWidth(3); lg.circle("line", c.x, c.y, 120); lg.setLineWidth(1)
    end
    if id == "accident" then
        drawCarBody(c.x - 20, c.y - 12, 0.5, 50, c.color); drawCarBody(c.x + 24, c.y + 14, -2.3, 50, {0.4, 0.4, 0.45})
    elseif id == "medical" then
        drawCarBody(c.x, c.y, 0.2, 60, {0.95, 0.95, 0.95})
        lg.setColor(0.85, 0.1, 0.1); lg.rectangle("fill", c.x - 3, c.y - 10, 6, 20); lg.rectangle("fill", c.x - 10, c.y - 3, 20, 6)
    elseif id == "disturbance" then
        for i = 1, 7 do
            lg.setColor(0.2 + (i % 3) * 0.3, 0.3 + (i % 2) * 0.4, 0.8 - (i % 3) * 0.2)
            lg.circle("fill", c.x + math.cos(i * 1.7 + G.t * 0.6) * 28, c.y + math.sin(i * 2.3 + G.t * 0.5) * 24, 6)
        end
    elseif id == "ped" then
        local px, py = c.x + math.sin(G.t * 2) * 34, c.y + math.cos(G.t * 1.3) * 22
        lg.setColor(0.2, 0.3, 0.7); lg.circle("fill", px, py, 8); lg.setColor(0.95, 0.75, 0.6); lg.circle("fill", px, py - 2, 4)
    elseif id == "livestock" then
        for i = 1, 4 do
            lg.setColor(0.45, 0.28, 0.16); lg.ellipse("fill", c.x + math.cos(i * 1.9 + G.t * 0.2) * 45, c.y + math.sin(i * 2.7) * 35, 16, 10)
            lg.setColor(0.9, 0.9, 0.9); lg.circle("fill", c.x + math.cos(i * 1.9 + G.t * 0.2) * 45 + 12, c.y + math.sin(i * 2.7) * 35, 4)
        end
    elseif id == "tourist" then
        lg.setColor(0.9, 0.75, 0.5, 0.5); lg.ellipse("fill", c.x, c.y + 10, 50, 26)
        drawCarBody(c.x, c.y, 0.3, 50, c.color)
    else
        drawCarBody(c.x, c.y, 0.1, 50, c.color)
    end
    if c.progress > 0 then
        lg.setColor(0, 0, 0, 0.6); lg.rectangle("fill", c.x - 50, c.y - 150, 100, 12, 6, 6)
        lg.setColor(COL.green); lg.rectangle("fill", c.x - 50, c.y - 150, 100 * c.progress / c.type.time, 12, 6, 6)
    end
    if c.status ~= "taken" then S.worldText("!", c.x, c.y - 200 - pulse * 6, F.big, {1, 0.9, 0.3}, 40) end
end

local function observation(c)
    if c.viol == "speeding" and mphOf(c.speed) > c.road.limit + 5 then return "превышает скорость" end
    if c.viol == "dui" then return "виляет по полосе" end
    if c.viol == "taillight" then return "не горит стоп-сигнал" end
end

local function drawWorld(v)
    Wd.drawGround(v)
    for _, c in ipairs(G.npcs) do
        if c.zone and c.state == "parked" and Wd.inView(c.x - 60, c.y - 60, 120, 120, v) then
            lg.setColor(0.85, 0.15, 0.15, 0.9)
            if c.axis == "h" then
                local sgn = (c.y > c.road.c) and 1 or -1
                lg.rectangle("fill", c.x - 55, c.road.c + sgn * c.road.w / 2 - 4, 110, 8)
            else
                local sgn = (c.x > c.road.c) and 1 or -1
                lg.rectangle("fill", c.road.c + sgn * c.road.w / 2 - 4, c.y - 55, 8, 110)
            end
        end
    end
    for _, c in ipairs(G.calls) do drawCallSite(c) end
    S.caseDraw()
    for _, s in ipairs(G.strips) do
        lg.push(); lg.translate(s.x, s.y); lg.rotate(s.angle)
        lg.setColor(0.1, 0.1, 0.1); lg.rectangle("fill", -s.len / 2, -7, s.len, 14, 3, 3)
        lg.setColor(0.9, 0.9, 0.95)
        for x = -s.len / 2 + 6, s.len / 2 - 6, 10 do lg.polygon("fill", x - 3, -6, x + 3, -6, x, 6) end
        lg.pop()
    end

    local p = G.player
    for _, c in ipairs(G.npcs) do
        if Wd.inView(c.x - 60, c.y - 60, 120, 120, v) then
            if c.unit then drawPolice(c.x, c.y, c.angle, c.uLights)
            else drawCarBody(c.x, c.y, c.angle, c.len, c.color, c) end
            if c.state == "fleeing" then
                lg.setColor(1, 0.2, 0.2, 0.5 + 0.4 * math.sin(G.t * 12)); lg.setLineWidth(3); lg.circle("line", c.x, c.y, 44); lg.setLineWidth(1)
            elseif c.state == "stopped" and dist(c.x, c.y, p.x, p.y) < 300 then
                lg.setColor(COL.green[1], COL.green[2], COL.green[3], 0.6 + 0.3 * math.sin(G.t * 6)); lg.setLineWidth(3); lg.circle("line", c.x, c.y, 44); lg.setLineWidth(1)
                S.worldText("F", c.x, c.y - 78, F.bold, COL.green, 40)
            elseif c.state == "parked" and dist(c.x, c.y, p.x, p.y) < 140 then
                S.worldText("F: осмотреть", c.x, c.y - 70, F.small, COL.dim, 140)
            elseif c.state == "disabled" and c.wasFleeing then
                S.worldText("F: арест", c.x, c.y - 78, F.bold, COL.gold, 120)
            end
            if G.drone.on and c.state ~= "parked" and not c.unit then
                S.worldText(c.plate .. "  " .. mphOf(c.speed) .. " mph", c.x, c.y - 56, F.small, c.state == "fleeing" and COL.red or (observation(c) and COL.gold or COL.white), 160)
            end
            if c.punctured and rnd() < 0.3 then particle(c.x, c.y, {0.6, 0.6, 0.6}, 1, 30, 0.8, 4) end
        end
    end
    drawPolice(p.x, p.y, p.angle, G.siren)

    local t = G.radar
    if t then
        local over = mphOf(t.speed) > t.road.limit + 5
        lg.setColor(over and COL.red or COL.blue); lg.setLineWidth(3)
        local r, l = 40, 12
        for _, sx in ipairs({-1, 1}) do for _, sy in ipairs({-1, 1}) do
            lg.line(t.x + sx * r, t.y + sy * r, t.x + sx * (r - l), t.y + sy * r)
            lg.line(t.x + sx * r, t.y + sy * r, t.x + sx * r, t.y + sy * (r - l))
        end end
        lg.setLineWidth(1)
        S.worldText(mphOf(t.speed) .. " mph", t.x, t.y - 74, F.bold, over and COL.red or COL.blue, 120)
    end

    if S.scene == "play" then
        local W, H = lg.getDimensions()
        local mx, my = lm.getPosition()
        mx, my = (mx - W / 2) / cam.s + cam.x, (my - H / 2) / cam.s + cam.y
        local ok = dist(p.x, p.y, mx, my) <= SPIKE_RANGE and roadAt(mx, my) and G.spikeCharges > 0
        lg.setColor(ok and 0.5 or 1, ok and 1 or 0.4, ok and 0.6 or 0.4, 0.55)
        lg.setLineWidth(2); lg.circle("line", mx, my, 16); lg.line(mx - 24, my, mx + 24, my); lg.line(mx, my - 24, mx, my + 24); lg.setLineWidth(1)
    end

    Wd.drawTop(v, F)
    for _, q in ipairs(G.particles) do
        local a = q.life / q.max
        lg.setColor(q.col[1], q.col[2], q.col[3], a * 0.8); lg.circle("fill", q.x, q.y, q.size * (q.col[1] > 0.8 and a or 2 - a))
    end
end

-- ------------------------------ отрисовка: интерфейс ---------------------
local function panel(x, y, w, h, a)
    lg.setColor(0.04, 0.05, 0.07, a or 0.78); lg.rectangle("fill", x, y, w, h, 8, 8)
    lg.setColor(1, 1, 1, 0.1); lg.rectangle("line", x, y, w, h, 8, 8)
end
local function label(str, x, y, font, col, w, align)
    lg.setFont(font); lg.setColor(col or COL.white)
    if w then lg.printf(str, x, y, w, align or "left") else lg.print(str, x, y) end
end
local function bar(x, y, w, h, v, col)
    lg.setColor(1, 1, 1, 0.14); lg.rectangle("fill", x, y, w, h, h / 2, h / 2)
    lg.setColor(col); lg.rectangle("fill", x, y, math.max(h, w * clamp(v, 0, 1)), h, h / 2, h / 2)
end
local function star(cx, cy, r, col)
    local v = {}
    for i = 0, 9 do
        local rr = (i % 2 == 0) and r or r * 0.45
        local a = -PI / 2 + i * PI / 5
        v[#v + 1] = cx + math.cos(a) * rr; v[#v + 1] = cy + math.sin(a) * rr
    end
    lg.setColor(col)
    for _, tri in ipairs(love.math.triangulate(v)) do lg.polygon("fill", tri) end
end
local function keycap(txt, x, y)
    lg.setFont(F.bold)
    local w = math.max(30, F.bold:getWidth(txt) + 18)
    lg.setColor(1, 1, 1, 0.92); lg.rectangle("fill", x, y, w, 28, 6, 6)
    lg.setColor(0.1, 0.1, 0.12); lg.printf(txt, x, y + 3, w, "center")
    return w
end
S.ui = {panel = panel, label = label, bar = bar, keycap = keycap, star = star}

local function drawHints(items, W, H)
    if #items == 0 then return end
    local total = 0
    for _, it in ipairs(items) do total = total + math.max(30, F.bold:getWidth(it[1]) + 18) + F.norm:getWidth(it[2]) + 34 end
    local x, y = math.max(W / 2 - total / 2, 560), H - 56
    panel(x - 14, y - 10, total + 8, 48, 0.7)
    for _, it in ipairs(items) do
        local w = keycap(it[1], x, y)
        label(it[2], x + w + 8, y + 4, F.norm, COL.white)
        x = x + w + F.norm:getWidth(it[2]) + 34
    end
end

local function arrowTo(tx, ty, col, text, W, H)
    local dx, dy = tx - G.player.x, ty - G.player.y
    local d = math.sqrt(dx * dx + dy * dy)
    if d * cam.s < math.min(W, H) * 0.42 then return end
    local a = math.atan2(dy, dx)
    local R = math.min(W, H) * 0.36
    local cx, cy = W / 2 + math.cos(a) * R, H / 2 + math.sin(a) * R
    lg.push(); lg.translate(cx, cy); lg.rotate(a)
    lg.setColor(col); lg.polygon("fill", 22, 0, -12, -15, -6, 0, -12, 15)
    lg.pop()
    label(text .. "  " .. math.floor(d / 11.2) .. " м", cx - 90, cy + 20, F.small, col, 180, "center")
end

local function drawMinimap(W, H)
    local mw = 240
    local sc = mw / WORLD_W
    local mh = WORLD_H * sc
    local x, y = W - mw - 14, H - mh - 14
    panel(x - 4, y - 4, mw + 8, mh + 8, 0.85)
    lg.setColor(0.35, 0.3, 0.22); lg.rectangle("fill", x, y, mw, mh)
    lg.setColor(0.55, 0.55, 0.58)
    for _, r in ipairs(roads) do
        local th = math.max(2, r.w * sc)
        if r.axis == "h" then lg.rectangle("fill", x, y + r.c * sc - th / 2, mw, th)
        else lg.rectangle("fill", x + r.c * sc - th / 2, y, th, mh) end
    end
    lg.setColor(0.3, 0.55, 1); lg.rectangle("fill", x + Wd.station.x * sc - 2, y + Wd.station.y * sc - 2, 6, 6)
    for _, c in ipairs(G.calls) do
        if c.status ~= "taken" then
            lg.setColor(1, 0.85, 0.2, 0.6 + 0.4 * math.sin(G.t * 5)); lg.circle("fill", x + c.x * sc, y + c.y * sc, 6)
        end
    end
    local site = S.caseSite()
    if site then lg.setColor(1, 0.3, 0.25); lg.circle("fill", x + site.x * sc, y + site.y * sc, 6) end
    for _, c in ipairs(G.npcs) do
        if c.unit then lg.setColor(0.4, 0.65, 1); lg.circle("fill", x + c.x * sc, y + c.y * sc, 3)
        elseif c.state == "fleeing" then lg.setColor(1, 0.2, 0.2, 0.6 + 0.4 * math.sin(G.t * 10)); lg.circle("fill", x + c.x * sc, y + c.y * sc, 5)
        elseif c.state == "stopped" or c.state == "disabled" then lg.setColor(COL.green); lg.circle("fill", x + c.x * sc, y + c.y * sc, 3) end
    end
    lg.setColor(1, 1, 1)
    lg.push(); lg.translate(x + G.player.x * sc, y + G.player.y * sc); lg.rotate(G.player.angle)
    lg.polygon("fill", 7, 0, -5, -4, -5, 4); lg.pop()
    return x, y
end

local function objective()
    local chase
    for _, c in ipairs(G.npcs) do if c.state == "fleeing" then chase = c; break end end
    if chase then return "ПОГОНЯ! Поставь шипы перед ним (Пробел), таранишь или запроси подкрепление (B)." end
    if nearestCar("stopped", 120) then return "Ты рядом с водителем. Нажми F, чтобы поговорить." end
    local dis = nearestCar("disabled", 600)
    if dis and dis.wasFleeing then return "Подозреваемый остановлен. Подъедь и нажми F для ареста." end
    if nearestCar("pullover", 2000) then return "Водитель съезжает на обочину. Остановись рядом с ним." end
    if G.radar then
        if mphOf(G.radar.speed) > G.radar.road.limit + 5 then return "Нарушитель! Включи сирену (Q) и нажми E." end
        return "Впереди машина. Проверь скорость на радаре." end
    if S.caseSite() then return "Дело: осмотри склад. Езжай к красной метке и остановись в круге." end
    for _, c in ipairs(G.calls) do if c.status == "accepted" then return "Вызов: езжай к жёлтой метке и остановись внутри круга." end end
    for _, c in ipairs(G.calls) do if c.status == "pending" then return "Новый вызов диспетчера. Нажми Enter, чтобы принять." end end
    return "Патрулируй дороги. Ищи нарушителей. Tab открывает MDT-планшет."
end

local function drawHUD(W, H)
    local p = G.player
    local idx, rname, cur, nxt = rankInfo(G.pts)

    panel(14, 14, 310, 124)
    star(38, 40, 14, COL.gold)
    label(rname, 62, 26, F.bold, COL.gold)
    label(string.format("$%d     Аресты: %d     Штрафы: %d", G.money, G.shift.arrests, G.shift.fines), 24, 52, F.small, COL.white)
    label("Репутация", 24, 74, F.small, COL.dim)
    bar(100, 78, 210, 9, G.rep / 100, G.rep > 60 and COL.green or (G.rep > 30 and COL.gold or COL.red))
    label(nxt and ("До звания «" .. RANKS[idx + 1][2] .. "»") or "Высшее звание", 24, 96, F.small, COL.dim)
    bar(24, 116, 286, 7, nxt and (G.pts - cur) / (nxt - cur) or 1, COL.blue)

    local ow = math.min(560, W - 700)
    panel(W / 2 - ow / 2, 14, ow, 62)
    label("ЗАДАЧА", W / 2 - ow / 2 + 14, 20, F.small, COL.gold)
    label(objective(), W / 2 - ow / 2 + 14, 38, F.norm, COL.white, ow - 28)

    local chase
    for _, c in ipairs(G.npcs) do if c.state == "fleeing" then chase = c; break end end
    if chase then
        local flash = 0.6 + 0.4 * math.sin(G.t * 10)
        panel(W / 2 - 200, 84, 400, 52, 0.85)
        label("ПОГОНЯ", W / 2 - 190, 90, F.bold, {1, 0.3, 0.3, flash})
        label(string.format("%d м   |   %d mph   |   Шины: %s", dist(p.x, p.y, chase.x, chase.y) / 11.2, mphOf(chase.speed), chase.punctured and "ПРОБИТЫ" or "целы"),
            W / 2 - 190, 90, F.small, COL.white, 380, "right")
        label("Корпус", W / 2 - 190, 114, F.small, COL.dim)
        bar(W / 2 - 130, 119, 320, 8, chase.health / 100, COL.red)
        arrowTo(chase.x, chase.y, COL.red, "Подозреваемый", W, H)
    end

    local sp = math.sqrt(p.vx ^ 2 + p.vy ^ 2)
    local road = roadAt(p.x, p.y)
    local limit = road and road.limit or 25
    panel(W - 254, 14, 240, 96)
    label(tostring(mphOf(sp)), W - 244, 18, F.speed, mphOf(sp) > limit + 5 and COL.gold or COL.white, 120, "left")
    label("mph", W - 244, 70, F.small, COL.dim)
    lg.setColor(1, 1, 1); lg.rectangle("fill", W - 100, 24, 74, 82, 8, 8)
    lg.setColor(0, 0, 0); lg.setLineWidth(3); lg.rectangle("line", W - 98, 26, 70, 78, 6, 6); lg.setLineWidth(1)
    label("ЛИМИТ", W - 100, 30, F.small, {0, 0, 0}, 74, "center")
    label(tostring(limit), W - 100, 46, F.big, {0, 0, 0}, 74, "center")
    label(road and road.name or "Бездорожье", W - 244, 92, F.small, COL.dim, 140)

    panel(W - 254, 118, 240, 66)
    label("РАДАР", W - 244, 122, F.small, COL.dim)
    if G.radar then
        local m, lim = mphOf(G.radar.speed), G.radar.road.limit
        label(string.format("%d mph  (лимит %d)", m, lim), W - 244, 138, F.bold, m > lim + 5 and COL.red or COL.green)
        label(G.radar.plate .. " · " .. G.radar.colorName .. " " .. S.modelOf(G.radar), W - 244, 160, F.small, COL.dim, 226)
        local o = observation(G.radar)
        if o then label(o, W - 244, 174, F.small, COL.gold, 226) end
    else
        label("цели нет", W - 244, 138, F.norm, COL.dim)
    end

    panel(W - 254, 192, 240, 30)
    label(S.wxClockText() .. "  ·  " .. S.wxName() .. "  ·  " .. districtAt(p.x, p.y).name, W - 244, 198, F.small, COL.white, 224)

    local mx, my = drawMinimap(W, H)
    panel(mx - 4, my - 100, 248, 92, 0.78)
    label("СИРЕНА (Q)", mx + 6, my - 94, F.small, COL.dim)
    label(G.siren and "ВКЛ" or "выкл", mx + 6, my - 78, F.bold, G.siren and COL.green or COL.dim)
    label("ШИПЫ (Пробел)", mx + 100, my - 94, F.small, COL.dim)
    for i = 1, G.stats.maxSpikes do
        lg.setColor(i <= G.spikeCharges and COL.white or {1, 1, 1, 0.2})
        lg.polygon("fill", mx + 96 + i * 18, my - 62, mx + 106 + i * 18, my - 62, mx + 101 + i * 18, my - 78)
    end
    label("Tab MDT   B подкрепление", mx + 6, my - 54, F.small, COL.dim)
    label("L свет   C дрон" .. (G.stats.drone and (G.drone.on and " (вкл)" or (G.drone.cd > 0 and (" " .. math.ceil(G.drone.cd) .. "с") or "")) or " (нет)"), mx + 6, my - 36, F.small, COL.dim)

    local lines = G.log
    local n = #lines
    local first = math.max(1, n - 5)
    local heights, total = {}, 30
    for i = first, n do
        local m = lines[i]
        local txt = (m.who and ("[" .. m.who .. "] ") or "") .. m.text
        local _, wr = F.small:getWrap(txt, 500)
        heights[i] = #wr * 16 + 3; total = total + heights[i]
    end
    if n > 0 then
        panel(14, H - total - 14, 520, total, 0.7)
        label("РАЦИЯ", 24, H - total - 8, F.small, COL.dim)
        local yy = H - total - 8 + 22
        for i = first, n do
            local m = lines[i]
            local a = clamp(1.4 - (G.t - m.t) / 14, 0.35, 1)
            local col = S.LOGCOL[m.kind] or COL.dim
            label((m.who and ("[" .. m.who .. "] ") or "") .. m.text, 24, yy, F.small, {col[1], col[2], col[3], a}, 500)
            yy = yy + heights[i]
        end
    end

    for _, c in ipairs(G.calls) do
        if c.status == "accepted" then arrowTo(c.x, c.y, COL.gold, "Вызов", W, H) end
    end
    local site = S.caseSite()
    if site then arrowTo(site.x, site.y, {1, 0.45, 0.4}, "Склад", W, H) end

    local hints = {}
    local nearStopped, nearParked = nearestCar("stopped", 120), nearestCar("parked", 110)
    if nearStopped or nearParked then table.insert(hints, {"F", nearStopped and "Поговорить с водителем" or "Осмотреть машину"})
    else
        local dis = nearestCar("disabled", 120)
        if dis and dis.wasFleeing then table.insert(hints, {"F", "Арестовать"}) end
    end
    if G.radar then
        if G.siren then table.insert(hints, {"E", "Приказать остановиться"}) else table.insert(hints, {"Q", "Включить сирену"}) end
    end
    if chase then table.insert(hints, {"Пробел", "Шипы"}) end
    for _, c in ipairs(G.calls) do if c.status == "pending" then table.insert(hints, {"Enter", "Принять вызов"}); break end end
    if Wd.nearStation(p.x, p.y) then table.insert(hints, {"Tab", "MDT: гараж"}) end
    drawHints(hints, W, H)

    for _, c in ipairs(G.calls) do
        if c.progress > 0 then
            panel(W / 2 - 150, H - 120, 300, 40, 0.8)
            label("Работа на месте...", W / 2 - 140, H - 114, F.small, COL.gold)
            bar(W / 2 - 140, H - 94, 280, 8, c.progress / c.type.time, COL.green)
        end
    end
    if G.drone.on then
        label("ДРОН  " .. math.ceil(G.drone.t) .. " с", W / 2 - 100, 150, F.bold, COL.blue, 200, "center")
    end
    if G.help then
        panel(W / 2 - 260, H / 2 - 190, 520, 380, 0.92)
        label("УПРАВЛЕНИЕ", W / 2 - 240, H / 2 - 178, F.bold, COL.gold)
        local rows = {
            {"W A S D", "руль и газ / тормоз"}, {"Shift", "ручник (дрифт)"}, {"Q / E", "сирена / приказать остановиться"},
            {"F", "говорить с водителем / арест"}, {"Пробел / ЛКМ", "шипы в точку прицела"}, {"Tab", "MDT-планшет"},
            {"Enter", "принять вызов"}, {"B", "запросить подкрепление"}, {"L / C", "прожектор / дрон"},
            {"M", "музыка"}, {"H", "скрыть подсказки"}, {"Esc / P", "пауза и настройки"},
        }
        for i, r in ipairs(rows) do
            label(r[1], W / 2 - 240, H / 2 - 150 + i * 26, F.bold, COL.white)
            label(r[2], W / 2 - 90, H / 2 - 150 + i * 26, F.norm, COL.dim)
        end
    end
end

local function drawDialog(W, H)
    local d = G.dialog
    local c = d.car
    local bw, bh = 800, 540
    local x, y = W / 2 - bw / 2, H / 2 - bh / 2
    lg.setColor(0, 0, 0, 0.55); lg.rectangle("fill", 0, 0, W, H)
    panel(x, y, bw, bh, 0.96)
    label(c.state == "parked" and "ПРИПАРКОВАННАЯ МАШИНА" or "ОСТАНОВКА ТРАНСПОРТА", x + 24, y + 16, F.big, COL.gold)
    label("Номер: " .. c.plate .. "   " .. c.colorName .. " " .. S.modelOf(c), x + 24, y + 62, F.norm, COL.white, 360)
    if c.state ~= "parked" then
        label("Водитель: " .. c.name, x + 24, y + 86, F.norm, COL.white, 360)
        label("Причина остановки:", x + 24, y + 116, F.small, COL.dim)
        label(c.reason or "Плановая проверка", x + 24, y + 134, F.norm, COL.white, 360)
    end
    label("Протокол", x + 24, y + 186, F.small, COL.dim)
    local yy = y + 208
    for _, l in ipairs(d.lines) do
        local _, wr = F.norm:getWrap(l.text, 360)
        label(l.text, x + 24, yy, F.norm, l.col, 360)
        yy = yy + #wr * 20 + 6
    end
    for i, id in ipairs(d.opts) do
        local oy = y + 62 + (i - 1) * 54
        lg.setColor(1, 1, 1, 0.08); lg.rectangle("fill", x + 420, oy, 360, 46, 8, 8)
        keycap(tostring(i), x + 430, oy + 9)
        local used = (id == "docs" and d.docs) or (id == "breath" and d.breath) or (id == "search" and d.searched)
        label(OPT_LABELS[id], x + 476, oy + 11, F.bold, used and COL.dim or COL.white)
    end
    label("Esc: закрыть, водитель уедет", x + 24, y + bh - 30, F.small, COL.dim)
end

local function drawOverlayScreen(W, H, title, lines, footer)
    lg.setColor(0, 0, 0, 0.72); lg.rectangle("fill", 0, 0, W, H)
    star(W / 2, 90, 34, COL.gold)
    label(title, 0, 140, F.huge, COL.white, W, "center")
    local y = 230
    for _, l in ipairs(lines) do
        label(l, W / 2 - 340, y, F.norm, COL.white, 680, "center")
        y = y + 28
    end
    label(footer, 0, H - 80, F.bold, {1, 0.82, 0.25, 0.6 + 0.4 * math.sin(love.timer.getTime() * 4)}, W, "center")
end

local PAUSE_ITEMS = {"Продолжить", "Громкость", "Тряска экрана", "Масштаб интерфейса", "Музыка", "Закончить смену", "В главное меню"}
local function drawPause(W, H)
    lg.setColor(0, 0, 0, 0.72); lg.rectangle("fill", 0, 0, W, H)
    label("ПАУЗА", 0, 120, F.huge, COL.white, W, "center")
    for i, name in ipairs(PAUSE_ITEMS) do
        local y = 230 + (i - 1) * 50
        local sel = i == S.pauseSel
        lg.setColor(sel and {0.2, 0.5, 0.9, 0.4} or {1, 1, 1, 0.06}); lg.rectangle("fill", W / 2 - 220, y, 440, 42, 8, 8)
        label(name, W / 2 - 200, y + 10, F.bold, sel and COL.white or COL.dim)
        local val
        if i == 2 then val = math.floor(S.settings.volume * 100 + 0.5) .. "%"
        elseif i == 3 then val = S.settings.shake and "вкл" or "выкл"
        elseif i == 4 then val = math.floor(S.settings.ui * 100 + 0.5) .. "%"
        elseif i == 5 then val = S.settings.music and "вкл" or "выкл" end
        if val then label(val, W / 2 - 200, y + 10, F.bold, COL.gold, 400, "right") end
    end
    label("↑/↓ выбор    ←/→ изменить    Enter подтвердить    Esc вернуться", 0, H - 60, F.small, COL.dim, W, "center")
end

local function drawReport(W, H)
    local s = G.shift
    lg.setColor(0, 0, 0, 0.82); lg.rectangle("fill", 0, 0, W, H)
    label("ОТЧЁТ О СМЕНЕ", 0, 90, F.huge, COL.white, W, "center")
    local _, rname = rankInfo(G.pts)
    label("Звание: " .. rname .. "   ·   Деньги: $" .. G.money, 0, 170, F.bold, COL.gold, W, "center")
    local rows = {{"Остановок", s.stops}, {"Штрафов", s.fines}, {"Предупреждений", s.warnings}, {"Арестов", s.arrests},
        {"Погонь", s.chases}, {"Вызовов закрыто", s.calls}, {"Дел закрыто", s.cases}, {"Проверок номеров", s.lookups},
        {"Ошибок (штрафы репутации)", s.errors}, {"Заработано за смену", "$" .. s.earned}}
    for i, r in ipairs(rows) do
        local y = 230 + (i - 1) * 32
        label(r[1], W / 2 - 220, y, F.norm, COL.dim)
        label(tostring(r[2]), W / 2 - 220, y, F.bold, COL.white, 440, "right")
    end
    label("Прогресс сохранён. Нажми Enter, чтобы вернуться в меню", 0, H - 70, F.bold, {1, 0.82, 0.25, 0.6 + 0.4 * math.sin(love.timer.getTime() * 4)}, W, "center")
end

local function drawMenu(W, H)
    lg.setColor(0, 0, 0, 0.78); lg.rectangle("fill", 0, 0, W, H)
    star(W / 2, 64, 30, COL.gold)
    label("TEXAS SHERIFF PATROL", 0, 104, F.huge, COL.white, W, "center")
    label("Ты шериф округа: останавливай нарушителей, лови беглецов, закрывай вызовы и дела.", 0, 172, F.norm, COL.dim, W, "center")
    local cx = W / 2 - 410
    panel(cx, 214, 390, 410, 0.7)
    label("УПРАВЛЕНИЕ", cx + 20, 224, F.bold, COL.gold)
    local rows = {
        {"W A S D", "руль, газ, тормоз"}, {"Shift", "ручник"}, {"Q", "сирена"}, {"E", "приказать остановиться"},
        {"F", "говорить / арестовать"}, {"Пробел", "шипы (целься мышью)"}, {"Tab", "MDT-планшет"}, {"Enter", "принять вызов"},
        {"B", "подкрепление"}, {"L / C", "прожектор / дрон"}, {"M", "музыка"}, {"H", "подсказки"}, {"Esc", "пауза, настройки"},
    }
    for i, r in ipairs(rows) do
        label(r[1], cx + 20, 224 + i * 27, F.bold, COL.white)
        label(r[2], cx + 150, 224 + i * 27, F.norm, COL.dim)
    end
    panel(W / 2 + 20, 214, 390, 410, 0.7)
    label("КАК ИГРАТЬ", W / 2 + 40, 224, F.bold, COL.gold)
    local steps = {
        "1. Езжай по дорогам. Радар показывает скорость и номер машины впереди.",
        "2. Нарушитель? Сирена (Q), затем E. Он съедет на обочину, но может и сбежать.",
        "3. Подойди (F): документы, алкотестер, обыск (только с основанием!), потом штраф, арест или эвакуатор.",
        "4. В MDT (Tab): вызовы, база номеров, юниты, дело, гараж. Диспетчер и юниты говорят по рации.",
        "5. Беглеца останавливай шипами (Пробел) или тараном. Репутация ноль, и тебя уволят.",
    }
    local sy = 258
    for _, s in ipairs(steps) do
        local _, wr = F.small:getWrap(s, 340)
        label(s, W / 2 + 40, sy, F.small, COL.white, 340)
        sy = sy + #wr * 16 + 12
    end
    label(S.hasSave and "ENTER: продолжить смену     N: новая игра" or "Нажми ENTER, чтобы начать смену", 0, H - 60, F.bold,
        {1, 0.82, 0.25, 0.6 + 0.4 * math.sin(love.timer.getTime() * 4)}, W, "center")
end

-- ------------------------------ Love2D колбэки ---------------------------
function love.load()
    love.math.setRandomSeed(os.time())
    loadAssets()
    Wd.build()
    local data = Sv.read()
    S.hasSave = data ~= nil
    if data and data.settings then for k, v in pairs(data.settings) do S.settings[k] = v end end
    A.volume(S.settings.volume)
    newGame(data)
end

function love.update(dt)
    dt = math.min(dt, 1 / 30)
    if S.scene == "menu" then updateSimple(dt)
    elseif S.scene == "play" then updatePlay(dt)
    elseif S.scene == "mdt" then updatePlay(dt * 0.2, true) end
end

local function startPlay()
    S.scene = "play"
    A.music(S.settings.music)
end

function love.keypressed(key)
    local sc = S.scene
    if sc == "menu" then
        if key == "return" or key == "kpenter" or key == "space" then startPlay()
        elseif key == "n" then newGame(nil); S.hasSave = false; startPlay() end
        return
    elseif sc == "dialog" then
        local n = tonumber(key)
        if n and G.dialog.opts[n] then dialogAction(G.dialog.opts[n])
        elseif key == "escape" then endStop(G.dialog.car, "release") end
        return
    elseif sc == "mdt" then S.mdtKey(key); return
    elseif sc == "report" then
        if key == "return" or key == "kpenter" then
            A.music(false); newGame(Sv.read()); S.hasSave = true; S.scene = "menu"
        end
        return
    elseif sc == "over" then
        if key == "r" then A.music(false); newGame(Sv.read()); S.hasSave = true; startPlay() end
        return
    elseif sc == "pause" then
        local s = S.settings
        local function adjust(dir)
            if S.pauseSel == 2 then s.volume = clamp(s.volume + 0.1 * dir, 0, 1); A.volume(s.volume)
            elseif S.pauseSel == 3 then s.shake = not s.shake
            elseif S.pauseSel == 4 then s.ui = clamp(math.floor((s.ui + 0.1 * dir) * 10 + 0.5) / 10, 0.8, 1.3)
            elseif S.pauseSel == 5 then s.music = not s.music; A.music(s.music) end
        end
        if key == "escape" or key == "p" then S.scene = "play"
        elseif key == "up" or key == "w" then S.pauseSel = (S.pauseSel - 2) % #PAUSE_ITEMS + 1
        elseif key == "down" or key == "s" then S.pauseSel = S.pauseSel % #PAUSE_ITEMS + 1
        elseif key == "left" or key == "a" then adjust(-1)
        elseif key == "right" or key == "d" then adjust(1)
        elseif key == "return" or key == "kpenter" then
            if S.pauseSel == 1 then S.scene = "play"
            elseif S.pauseSel == 6 then S.endShift()
            elseif S.pauseSel == 7 then S.saveNow(); A.music(false); A.siren(false); newGame(Sv.read()); S.hasSave = true; S.scene = "menu"
            else adjust(1) end
        end
        return
    end
    -- sc == "play"
    if key == "escape" or key == "p" then S.scene = "pause"; S.pauseSel = 1
    elseif key == "h" then G.help = not G.help
    elseif key == "tab" then S.mdtOpen()
    elseif key == "q" then G.siren = not G.siren; A.siren(G.siren)
    elseif key == "e" then orderStop()
    elseif key == "f" then interact()
    elseif key == "space" then placeStrip()
    elseif key == "b" then S.requestBackup()
    elseif key == "l" then G.spot = not G.spot
    elseif key == "m" then S.settings.music = not S.settings.music; A.music(S.settings.music)
    elseif key == "c" then
        local dr = G.drone
        if not G.stats.drone then S.logMsg("Дрона нет. Его можно купить в гараже (MDT)", "bad")
        elseif dr.on then dr.on = false; dr.cd = 45
        elseif dr.cd > 0 then S.logMsg("Дрон перезаряжается: " .. math.ceil(dr.cd) .. " с", "bad")
        else dr.on = true; dr.t = 20; S.logMsg("Дрон запущен на 20 секунд", "info") end
    elseif key == "return" or key == "kpenter" then
        local oldest
        for _, c in ipairs(G.calls) do if c.status == "pending" and (not oldest or c.t > oldest.t) then oldest = c end end
        if oldest then S.acceptCall(oldest) end
    end
end

function love.textinput(t)
    if S.scene == "mdt" then S.mdtText(t) end
end

function love.mousepressed(_, _, button)
    if S.scene == "play" and button == 1 then placeStrip() end
end

function love.quit()
    if S.scene ~= "menu" and G.shift then S.saveNow() end
end

function love.draw()
    local W, H = lg.getDimensions()
    local sh = S.settings.shake and G.shake or 0
    S.shakeX, S.shakeY = (rnd() - 0.5) * sh, (rnd() - 0.5) * sh
    local hw, hh = W / 2 / cam.s + 80, H / 2 / cam.s + 80
    local V = S.view
    V.x0, V.y0, V.x1, V.y1 = cam.x - hw, cam.y - hh, cam.x + hw, cam.y + hh
    lg.push(); S.applyCam(W, H)
    drawWorld({V.x0, V.y0, V.x1, V.y1})
    lg.pop()
    S.wxDrawLighting(W, H)
    S.wxDrawOverlay(W, H, love.timer.getDelta())

    local ui = S.settings.ui
    lg.push(); lg.scale(ui)
    local w, h = W / ui, H / ui
    if S.scene == "menu" then drawMenu(w, h)
    else
        drawHUD(w, h)
        if S.scene == "dialog" then drawDialog(w, h)
        elseif S.scene == "mdt" then S.mdtDraw(w, h)
        elseif S.scene == "pause" then drawPause(w, h)
        elseif S.scene == "report" then drawReport(w, h)
        elseif S.scene == "over" then
            drawOverlayScreen(w, h, "ТЕБЯ УВОЛИЛИ",
                {string.format("Репутация упала до нуля. Ты потерял 25%% денег. За смену заработано $%d, арестов: %d.", G.shift.earned, G.shift.arrests)},
                "Нажми R, чтобы начать новую смену")
        end
    end
    lg.pop()
end
