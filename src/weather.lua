-- Время суток, погода и освещение (ночью свет фар, мигалок, фонарей)
return function(S)
    local U = S.U
    local lg = love.graphics
    local PI, clamp, lerp, rnd = U.PI, U.clamp, U.lerp, U.rnd
    local radial, cone, vign, lightCanvas
    local drops = {}
    local NAMES = {clear = "Ясно", rain = "Дождь", dust = "Пыльная буря", fog = "Туман"}

    local function img(w, h, fn)
        local id = love.image.newImageData(w, h)
        id:mapPixel(function(x, y) return 1, 1, 1, fn(x, y) end)
        local im = lg.newImage(id)
        im:setFilter("linear", "linear")
        return im
    end
    local function makeImages()
        radial = img(128, 128, function(x, y)
            local dx, dy = (x - 63.5) / 64, (y - 63.5) / 64
            local a = clamp(1 - math.sqrt(dx * dx + dy * dy), 0, 1)
            return a * a * (3 - 2 * a)
        end)
        cone = img(256, 128, function(x, y)
            local u, v = x / 255, (y - 63.5) / 64
            local half = 0.15 + 0.85 * u
            return clamp(1 - math.abs(v) / half, 0, 1) * (1 - u) ^ 0.8
        end)
        vign = img(128, 128, function(x, y)
            local dx, dy = (x - 63.5) / 64, (y - 63.5) / 64
            return clamp((math.sqrt(dx * dx + dy * dy) - 0.45) / 0.55, 0, 1)
        end)
    end

    function S.wxInit(clockMin)
        S.G.wx = {clock = clockMin or 9 * 60, kind = "clear", level = 0, target = 0, change = rnd(150, 240)}
        if not radial then makeImages() end
    end

    function S.wxUpdate(dt)
        local w = S.G.wx
        w.clock = w.clock + dt * 1.5
        w.change = w.change - dt
        if w.change <= 0 then
            w.change = rnd(170, 320)
            local r = rnd()
            local nk = (r < 0.5 and "clear") or (r < 0.72 and "rain") or (r < 0.87 and "dust") or "fog"
            if nk ~= w.kind then w.next = nk; w.target = 0 end
        end
        w.level = U.approach(w.level, w.target, dt * 0.12)
        if w.next and w.level <= 0.02 then
            w.kind, w.next = w.next, nil
            w.target = (w.kind == "clear") and 0 or 1
            local msg = {
                rain = "Метео: начинается дождь, дороги скользкие.",
                dust = "Метео: штормовое предупреждение, пыльная буря. Видимость низкая.",
                fog = "Метео: туман, будьте внимательны.", clear = "Метео: небо проясняется.",
            }
            S.dispatch(msg[w.kind], "info")
        end
        S.A.rain(w.kind == "rain" and w.level * 0.5 or 0)
    end

    function S.wxWet() local w = S.G.wx; return w.kind == "rain" and w.level or 0 end
    function S.wxClockText() return S.G.wx and U.hhmm(S.G.wx.clock) or "--:--" end
    function S.wxName()
        local w = S.G.wx
        return NAMES[w.kind]
    end
    function S.wxIsNight()
        local _, _, _, s = S.wxAmbient()
        return s < 0.35
    end

    function S.wxAmbient()
        local w = S.G.wx
        local h = (w.clock / 60) % 24
        local s = clamp(0.5 + 0.7 * math.cos((h - 13) / 12 * PI), 0, 1)
        local r, g, b = lerp(0.12, 1, s), lerp(0.14, 1, s), lerp(0.28, 1, s)
        local dusk = math.max(0, 1 - math.abs(s - 0.4) / 0.25)
        r, g, b = math.min(1, r + 0.12 * dusk), g + 0.02 * dusk, b - 0.1 * dusk
        if w.kind == "rain" or w.kind == "fog" then
            local k = 0.18 * w.level
            r, g, b = r * (1 - k), g * (1 - k), b * (1 - k)
        end
        return r, g, b, s
    end

    function S.wxDrawLighting(W, H)
        local G, p, V = S.G, S.G.player, S.view
        local r, g, b = S.wxAmbient()
        if (r + g + b) / 3 > 0.96 then return end
        if not lightCanvas or lightCanvas:getWidth() ~= W or lightCanvas:getHeight() ~= H then lightCanvas = lg.newCanvas(W, H) end
        lg.setCanvas(lightCanvas)
        lg.clear(r, g, b, 1)
        lg.push(); S.applyCam(W, H)
        lg.setBlendMode("add")
        local function glow(x, y, rad, cr, cg, cb, a)
            if x + rad < V.x0 or x - rad > V.x1 or y + rad < V.y0 or y - rad > V.y1 then return end
            lg.setColor(cr, cg, cb, a); lg.draw(radial, x, y, 0, rad * 2 / 128, rad * 2 / 128, 64, 64)
        end
        local function beam(x, y, ang, len, wid, cr, cg, cb, a)
            if x + len < V.x0 or x - len > V.x1 or y + len < V.y0 or y - len > V.y1 then return end
            lg.setColor(cr, cg, cb, a); lg.draw(cone, x, y, ang, len / 256, wid / 128, 0, 64)
        end
        for _, hr in ipairs(S.W.hroads) do
            for _, vr in ipairs(S.W.vroads) do glow(vr.c + vr.w / 2 + 25, hr.c - hr.w / 2 - 25, 260, 1, 0.82, 0.5, 0.75) end
        end
        local sx, sy = S.W.stationSpot()
        glow(sx, sy - 40, 340, 1, 0.9, 0.65, 0.9)
        for _, c in ipairs(G.calls) do if c.status ~= "taken" then glow(c.x, c.y, 170, 1, 0.85, 0.3, 0.5) end end
        if G.case and G.case.site then glow(G.case.site.x, G.case.site.y, 200, 1, 0.4, 0.3, 0.5) end
        for _, c in ipairs(G.npcs) do
            if c.x > V.x0 - 300 and c.x < V.x1 + 300 and c.y > V.y0 - 300 and c.y < V.y1 + 300 then
                beam(c.x + math.cos(c.angle) * 24, c.y + math.sin(c.angle) * 24, c.angle, 260, 150, 1, 0.95, 0.8, 0.85)
                if c.unit and c.uLights then
                    local ph = math.floor(G.t * 7) % 2 == 0
                    glow(c.x, c.y, 120, ph and 1 or 0.15, ph and 0.1 or 0.4, ph and 0.1 or 1, 0.7)
                end
            end
        end
        beam(p.x + math.cos(p.angle) * 24, p.y + math.sin(p.angle) * 24, p.angle, 520, 360, 1, 0.95, 0.78, 0.95)
        glow(p.x, p.y, 80, 1, 0.95, 0.85, 0.4)
        if G.siren then
            local ph = math.floor(G.t * 7) % 2 == 0
            glow(p.x, p.y, 160, ph and 1 or 0.15, ph and 0.1 or 0.4, ph and 0.1 or 1, 0.7)
        end
        if G.spot then
            local mx, my = love.mouse.getPosition()
            local wx, wy = (mx - W / 2) / S.cam.s + S.cam.x, (my - H / 2) / S.cam.s + S.cam.y
            local ang = math.atan2(wy - p.y, wx - p.x)
            G.spotAngle = ang
            beam(p.x, p.y, ang, 760, 170, 1, 1, 1, 1)
        end
        lg.setBlendMode("alpha")
        lg.pop()
        lg.setCanvas()
        lg.setBlendMode("multiply", "premultiplied")
        lg.setColor(1, 1, 1, 1); lg.draw(lightCanvas, 0, 0)
        lg.setBlendMode("alpha")
    end

    function S.wxDrawOverlay(W, H, dt)
        local w = S.G.wx
        if w.kind == "rain" and w.level > 0.05 then
            local want = math.floor(150 * w.level)
            while #drops < want do table.insert(drops, {x = rnd() * W, y = rnd() * H, s = 0.8 + rnd() * 0.5}) end
            while #drops > want do table.remove(drops) end
            lg.setColor(0.75, 0.85, 1, 0.4); lg.setLineWidth(1)
            for _, d in ipairs(drops) do
                d.y = d.y + 900 * d.s * dt; d.x = d.x - 120 * d.s * dt
                if d.y > H then d.y = -20; d.x = rnd() * W + 100 end
                lg.line(d.x, d.y, d.x - 4, d.y + 16)
            end
        elseif (w.kind == "dust" or w.kind == "fog") and w.level > 0.02 then
            local dust = w.kind == "dust"
            local R = dust and 380 or 520
            local col = dust and {0.86, 0.56, 0.26} or {0.8, 0.83, 0.87}
            lg.setColor(col[1], col[2], col[3], (dust and 0.16 or 0.1) * w.level); lg.rectangle("fill", 0, 0, W, H)
            local hs = math.max(R / 0.45, math.max(W, H) * 0.75)
            lg.setColor(col[1], col[2], col[3], 0.92 * w.level)
            lg.draw(vign, W / 2, H / 2, 0, hs * 2 / 128, hs * 2 / 128, 64, 64)
        end
    end
end
