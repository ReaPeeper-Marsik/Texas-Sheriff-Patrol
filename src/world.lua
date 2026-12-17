-- Статичный мир: дороги, районы, здания, растения, участок шерифа
local U = require("src.util")
local lg = love.graphics
local WORLD_W, WORLD_H = U.WORLD_W, U.WORLD_H
local Wd = {}

Wd.roads = {
    {axis = "h", c = 800,  w = 170, limit = 35, name = "Main St"},
    {axis = "h", c = 2600, w = 220, limit = 70, name = "Highway 87"},
    {axis = "h", c = 4400, w = 170, limit = 55, name = "FM 1960"},
    {axis = "h", c = 6200, w = 170, limit = 45, name = "Longhorn Ave"},
    {axis = "v", c = 800,  w = 170, limit = 35, name = "Cedar St"},
    {axis = "v", c = 2600, w = 170, limit = 45, name = "Mesquite St"},
    {axis = "v", c = 4400, w = 170, limit = 45, name = "Bluebonnet Ln"},
    {axis = "v", c = 6200, w = 170, limit = 55, name = "Old Mill Rd"},
    {axis = "v", c = 8000, w = 170, limit = 45, name = "Pecan St"},
}
Wd.hroads, Wd.vroads = {}, {}
for _, r in ipairs(Wd.roads) do table.insert(r.axis == "h" and Wd.hroads or Wd.vroads, r) end

Wd.D = {
    town   = {id = "town",   name = "Центр города", ground = {0.79, 0.69, 0.48}},
    farm   = {id = "farm",   name = "Фермы",        ground = {0.69, 0.72, 0.43}},
    desert = {id = "desert", name = "Пустыня",      ground = {0.87, 0.75, 0.54}},
}

function Wd.districtAt(x, y)
    if y >= 3500 then return Wd.D.desert end
    if x >= 4400 then return Wd.D.farm end
    return Wd.D.town
end

function Wd.roadAt(x, y)
    for _, r in ipairs(Wd.hroads) do if math.abs(y - r.c) <= r.w / 2 then return r end end
    for _, r in ipairs(Wd.vroads) do if math.abs(x - r.c) <= r.w / 2 then return r end end
end

function Wd.pointOnRoad(road, along, lat)
    if road.axis == "h" then return along, road.c + lat end
    return road.c + lat, along
end

Wd.buildings, Wd.plants, Wd.patches, Wd.fields = {}, {}, {}, {}
Wd.station = {x = 1000, y = 960, w = 300, h = 190}

function Wd.stationSpot() return Wd.station.x + Wd.station.w / 2, Wd.station.y + Wd.station.h + 60 end
function Wd.nearStation(x, y)
    local sx, sy = Wd.stationSpot()
    return U.dist(x, y, sx, sy) < 260
end

function Wd.build()
    local g = love.math.newRandomGenerator(7)
    local xs, ys = {0}, {0}
    for _, r in ipairs(Wd.vroads) do table.insert(xs, r.c) end
    for _, r in ipairs(Wd.hroads) do table.insert(ys, r.c) end
    table.insert(xs, WORLD_W); table.insert(ys, WORLD_H)
    local pal = {
        town = {walls = {{0.86, 0.79, 0.66}, {0.72, 0.46, 0.38}, {0.78, 0.78, 0.8}, {0.64, 0.52, 0.4}, {0.9, 0.88, 0.82}},
                roofs = {{0.45, 0.3, 0.25}, {0.35, 0.36, 0.4}, {0.55, 0.22, 0.2}, {0.5, 0.45, 0.4}}},
        farm = {walls = {{0.7, 0.22, 0.2}, {0.85, 0.85, 0.8}, {0.6, 0.5, 0.35}}, roofs = {{0.4, 0.15, 0.12}, {0.4, 0.4, 0.42}}},
        desert = {walls = {{0.75, 0.62, 0.45}, {0.6, 0.5, 0.4}}, roofs = {{0.45, 0.35, 0.28}}},
    }
    local count = {town = 10, farm = 3, desert = 1}
    local st = Wd.station
    local function nearStationZone(bx, by, w, h)
        return bx < st.x + st.w + 90 and bx + w > st.x - 90 and by < st.y + st.h + 200 and by + h > st.y - 90
    end
    for i = 1, #xs - 1 do
        for j = 1, #ys - 1 do
            local d = Wd.districtAt((xs[i] + xs[i + 1]) / 2, (ys[j] + ys[j + 1]) / 2)
            local p = pal[d.id]
            local x0, x1 = xs[i] + 150, xs[i + 1] - 150
            local y0, y1 = ys[j] + 150, ys[j + 1] - 150
            local mine = {}
            for _ = 1, count[d.id] do
                local w, h = g:random(110, 280), g:random(90, 220)
                if x1 - w > x0 and y1 - h > y0 then
                    local bx, by = g:random(x0, x1 - w), g:random(y0, y1 - h)
                    local ok = not nearStationZone(bx, by, w, h)
                    for _, o in ipairs(mine) do
                        if bx < o.x + o.w + 40 and bx + w + 40 > o.x and by < o.y + o.h + 40 and by + h + 40 > o.y then ok = false; break end
                    end
                    if ok then
                        local b = {x = bx, y = by, w = w, h = h, color = p.walls[g:random(#p.walls)], roof = p.roofs[g:random(#p.roofs)]}
                        table.insert(mine, b); table.insert(Wd.buildings, b)
                    end
                end
            end
            local n = d.id == "desert" and 22 or (d.id == "farm" and 14 or 28)
            for _ = 1, n do
                local tx, ty = g:random(x0 - 30, x1 + 30), g:random(y0 - 30, y1 + 30)
                local clear = not nearStationZone(tx - 10, ty - 10, 20, 20)
                for _, o in ipairs(mine) do
                    if tx > o.x - 20 and tx < o.x + o.w + 20 and ty > o.y - 20 and ty < o.y + o.h + 20 then clear = false; break end
                end
                if clear then
                    local kind = d.id == "desert" and (g:random() < 0.6 and "cactus" or "rock") or "tree"
                    local r = kind == "cactus" and g:random(10, 16) or (kind == "rock" and g:random(12, 22) or g:random(16, 30))
                    table.insert(Wd.plants, {x = tx, y = ty, r = r, kind = kind})
                end
            end
            if d.id == "farm" then
                for _ = 1, 2 do
                    local fw, fh = g:random(280, 560), g:random(200, 380)
                    if x1 - fw > x0 and y1 - fh > y0 then
                        table.insert(Wd.fields, {x = g:random(x0, x1 - fw), y = g:random(y0, y1 - fh), w = fw, h = fh})
                    end
                end
            end
        end
    end
    for _ = 1, 260 do
        local px, py = g:random(0, WORLD_W), g:random(0, WORLD_H)
        local d = Wd.districtAt(px, py)
        local c = (d.id == "desert" and (g:random() < 0.5 and {0.8, 0.62, 0.4} or {0.92, 0.82, 0.6}))
            or (d.id == "farm" and {0.6, 0.66, 0.35}) or (g:random() < 0.5 and {0.7, 0.6, 0.4} or {0.62, 0.66, 0.4})
        table.insert(Wd.patches, {x = px, y = py, r = g:random(80, 260), c = c})
    end
    table.insert(Wd.buildings, {x = st.x, y = st.y, w = st.w, h = st.h, color = {0.58, 0.64, 0.74}, roof = {0.22, 0.27, 0.38}, station = true})
end

local function inView(x, y, w, h, v) return x + w > v[1] and x < v[3] and y + h > v[2] and y < v[4] end
Wd.inView = inView

local function drawMarkings(v)
    for _, r in ipairs(Wd.roads) do
        local half, horiz = r.w / 2, r.axis == "h"
        local a0, a1 = horiz and math.max(0, v[1]) or math.max(0, v[2]), horiz and math.min(WORLD_W, v[3]) or math.min(WORLD_H, v[4])
        local p0, p1 = horiz and v[2] or v[1], horiz and v[4] or v[3]
        if r.c + half > p0 and r.c - half < p1 then
            lg.setColor(0.92, 0.92, 0.92, 0.8)
            if horiz then
                lg.rectangle("fill", a0, r.c - half + 6, a1 - a0, 3); lg.rectangle("fill", a0, r.c + half - 9, a1 - a0, 3)
            else
                lg.rectangle("fill", r.c - half + 6, a0, 3, a1 - a0); lg.rectangle("fill", r.c + half - 9, a0, 3, a1 - a0)
            end
            lg.setColor(0.96, 0.8, 0.2)
            local cross = horiz and Wd.vroads or Wd.hroads
            for t = math.floor(a0 / 90) * 90, a1, 90 do
                local skip = false
                for _, k in ipairs(cross) do if math.abs(t + 35 - k.c) < k.w / 2 + 40 then skip = true; break end end
                if not skip then
                    local hw = r.limit >= 70
                    if horiz then
                        lg.rectangle("fill", t, r.c - (hw and 5 or 2), 70, 3)
                        if hw then lg.rectangle("fill", t, r.c + 2, 70, 3) end
                    else
                        lg.rectangle("fill", r.c - (hw and 5 or 2), t, 3, 70)
                        if hw then lg.rectangle("fill", r.c + 2, t, 3, 70) end
                    end
                end
            end
        end
    end
end

-- земля, поля, дороги, разметка (под машинами)
function Wd.drawGround(v)
    local D = Wd.D
    lg.setColor(D.town.ground);   lg.rectangle("fill", 0, 0, 4400, 3500)
    lg.setColor(D.farm.ground);   lg.rectangle("fill", 4400, 0, WORLD_W - 4400, 3500)
    lg.setColor(D.desert.ground); lg.rectangle("fill", 0, 3500, WORLD_W, WORLD_H - 3500)
    for _, q in ipairs(Wd.patches) do
        if inView(q.x - q.r, q.y - q.r, q.r * 2, q.r * 2, v) then
            lg.setColor(q.c[1], q.c[2], q.c[3], 0.35); lg.ellipse("fill", q.x, q.y, q.r, q.r * 0.6)
        end
    end
    for _, f in ipairs(Wd.fields) do
        if inView(f.x, f.y, f.w, f.h, v) then
            lg.setColor(0.5, 0.6, 0.3); lg.rectangle("fill", f.x, f.y, f.w, f.h)
            lg.setColor(0.4, 0.5, 0.22, 0.8)
            for y = f.y + 10, f.y + f.h - 10, 22 do lg.rectangle("fill", f.x, y, f.w, 5) end
        end
    end
    local st = Wd.station
    lg.setColor(0.24, 0.24, 0.27); lg.rectangle("fill", st.x - 30, st.y + st.h, st.w + 60, 120)
    lg.setColor(1, 1, 1, 0.5)
    for x = st.x - 10, st.x + st.w + 10, 50 do lg.rectangle("fill", x, st.y + st.h + 20, 3, 60) end
    lg.setColor(0.2, 0.2, 0.22)
    for _, r in ipairs(Wd.roads) do
        if r.axis == "h" then lg.rectangle("fill", 0, r.c - r.w / 2, WORLD_W, r.w)
        else lg.rectangle("fill", r.c - r.w / 2, 0, r.w, WORLD_H) end
    end
    drawMarkings(v)
end

-- здания и растения (над машинами)
function Wd.drawTop(v, F)
    for _, b in ipairs(Wd.buildings) do
        if inView(b.x, b.y, b.w + 10, b.h + 10, v) then
            lg.setColor(0, 0, 0, 0.25); lg.rectangle("fill", b.x + 8, b.y + 8, b.w, b.h)
            lg.setColor(b.color); lg.rectangle("fill", b.x, b.y, b.w, b.h)
            lg.setColor(b.roof); lg.rectangle("fill", b.x + 8, b.y + 8, b.w - 16, b.h - 16)
            lg.setColor(0, 0, 0, 0.2); lg.line(b.x + b.w / 2, b.y + 8, b.x + b.w / 2, b.y + b.h - 8)
            if b.station then
                lg.setFont(F.big); lg.setColor(1, 1, 1)
                lg.printf("ШЕРИФ", b.x, b.y + b.h / 2 - 20, b.w, "center")
                lg.setColor(0.2, 0.5, 1); lg.rectangle("fill", b.x + 20, b.y + b.h - 24, b.w - 40, 8)
            end
        end
    end
    for _, t in ipairs(Wd.plants) do
        if inView(t.x - 40, t.y - 40, 80, 80, v) then
            if t.kind == "tree" then
                lg.setColor(0, 0, 0, 0.2); lg.circle("fill", t.x + 6, t.y + 6, t.r)
                lg.setColor(0.36, 0.46, 0.24); lg.circle("fill", t.x, t.y, t.r)
                lg.setColor(0.44, 0.55, 0.3); lg.circle("fill", t.x - t.r * 0.25, t.y - t.r * 0.25, t.r * 0.6)
            elseif t.kind == "cactus" then
                lg.setColor(0, 0, 0, 0.18); lg.circle("fill", t.x + 4, t.y + 4, t.r * 0.8)
                lg.setColor(0.3, 0.5, 0.28)
                lg.rectangle("fill", t.x - 3, t.y - t.r, 6, t.r * 2, 3, 3)
                lg.rectangle("fill", t.x - t.r * 0.8, t.y - t.r * 0.2, t.r * 1.6, 5, 2, 2)
            else
                lg.setColor(0, 0, 0, 0.2); lg.circle("fill", t.x + 4, t.y + 4, t.r)
                lg.setColor(0.55, 0.5, 0.45); lg.circle("fill", t.x, t.y, t.r)
                lg.setColor(0.65, 0.6, 0.55); lg.circle("fill", t.x - t.r * 0.3, t.y - t.r * 0.3, t.r * 0.5)
            end
        end
    end
end

return Wd
