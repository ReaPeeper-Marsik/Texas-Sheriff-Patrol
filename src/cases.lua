-- Дело-кампания (фургон -> склад -> главарь) и случайные события (уличные гонки)
return function(S)
    local U, W = S.U, S.W
    local rnd, pick, dist, MPH = U.rnd, U.pick, U.dist, U.MPH
    local COL = U.COL

    local CASES = {
        {name = "Пропавший груз", loot = "ящики с электроникой"},
        {name = "Угнанные трактора", loot = "краденую сельхозтехнику"},
        {name = "Ограбление магазина", loot = "краденые товары"},
    }

    local function roadByName(n) for _, r in ipairs(W.roads) do if r.name == n then return r end end end

    local function startCase()
        local G = S.G
        G.caseNo = G.caseNo + 1
        local def = CASES[(G.caseNo - 1) % #CASES + 1]
        local road = pick({roadByName("Main St"), roadByName("Cedar St"), roadByName("Mesquite St")})
        local along = road.axis == "h" and rnd(900, 3800) or rnd(900, 2800)
        local van = S.makeNPC(road, along, rnd(2) == 1 and 1 or -1)
        van.color = {0.9, 0.9, 0.92}; van.colorName = "белый"; van.len = 62
        van.viol = "warrant"; van.caseVan = true; van.contra = nil; van.pass = nil; van.factor = 1.05
        table.insert(G.npcs, van)
        G.case = {no = G.caseNo, def = def, stage = 1, t = 0, van = van, plate = van.plate}
        table.insert(G.bolos, {plate = van.plate, desc = "белый фургон", reason = "дело №" .. G.caseNo, t = G.t, car = van})
        S.dispatch(("Дело №%d «%s»: разыскивается белый фургон, номер %s. Район: %s. Остановить и задержать водителя."):format(
            G.caseNo, def.name, van.plate, S.locOf(van.x, van.y)), "call")
    end

    local function fail(reason)
        local G = S.G
        local k = G.case
        S.award(0, 0, -6, "Дело №" .. k.no .. " провалено: " .. reason, "bad")
        for i = #G.bolos, 1, -1 do if G.bolos[i].plate == k.plate then table.remove(G.bolos, i) end end
        S.dispatch("Дело №" .. k.no .. " закрыто без результата.")
        G.case = nil; G.caseCd = 120
    end

    local function stage2()
        local G = S.G
        local k = G.case
        local road = roadByName("Old Mill Rd")
        local along = rnd(800, 2600)
        local x, y = W.pointOnRoad(road, along, road.w / 2 + 90)
        k.stage = 2; k.t = 0
        k.site = {x = x, y = y, road = road, along = along, progress = 0, need = 6}
        S.dispatch(("Водитель дал показания: %s спрятаны на складе, %s. Осмотрите склад."):format(k.def.loot, S.locOf(x, y)), "call")
    end

    local function stage3()
        local G = S.G
        local k = G.case
        local s = k.site
        local boss = S.makeNPC(s.road, s.along, rnd(2) == 1 and 1 or -1)
        boss.color = {0.1, 0.1, 0.12}; boss.colorName = "чёрный"; boss.len = 58
        boss.viol = "warrant"; boss.caseBoss = true; boss.contra = nil; boss.pass = nil
        boss.state = "fleeing"; boss.wasFleeing = true; boss.fleeSpeed = 520; boss.speed = 260
        table.insert(G.npcs, boss)
        k.stage = 3; k.t = 0; k.boss = boss; k.site = nil
        S.dispatch(("Со склада уходит автомобиль, номер %s! Остановите его, это главарь!"):format(boss.plate), "bad")
    end

    local function complete()
        local G = S.G
        local k = G.case
        S.award(1500, 200, 10, "Дело №" .. k.no .. " «" .. k.def.name .. "» закрыто!")
        G.shift.cases = G.shift.cases + 1
        S.dispatch("Дело №" .. k.no .. " закрыто. Отличная работа, Юнит 1.")
        for i = #G.bolos, 1, -1 do if G.bolos[i].plate == k.plate then table.remove(G.bolos, i) end end
        G.case = nil; G.caseCd = rnd(150, 220)
    end

    -- вызывается при аресте
    function S.caseArrest(c)
        local k = S.G.case
        if not k then return end
        if c.caseVan and k.stage == 1 then k.vanDone = true; stage2()
        elseif c.caseBoss and k.stage == 3 then k.bossDone = true; complete() end
    end

    function S.caseSite() local k = S.G.case; return k and k.site end

    function S.caseUpdate(dt)
        local G = S.G
        local k = G.case
        if not k then
            G.caseCd = G.caseCd - dt
            if G.caseCd <= 0 then startCase() end
            return
        end
        k.t = k.t + dt
        if k.stage == 1 then
            if k.van.dead and not k.vanDone then fail("фургон скрылся")
            elseif k.t > 480 then fail("время вышло") end
        elseif k.stage == 2 then
            local p, s = G.player, k.site
            local sp = math.sqrt(p.vx ^ 2 + p.vy ^ 2)
            if dist(p.x, p.y, s.x, s.y) < 140 and sp < 40 * MPH then s.progress = s.progress + dt
            else s.progress = math.max(0, s.progress - dt * 0.5) end
            if s.progress >= s.need then stage3()
            elseif k.t > 420 then fail("склад не осмотрен вовремя") end
        elseif k.stage == 3 then
            if k.boss.dead and not k.bossDone then fail("главарь скрылся") end
        end
    end

    -- рисуется в мире под машинами
    function S.caseDraw()
        local lg = love.graphics
        local s = S.caseSite()
        if not s then return end
        local pulse = 0.5 + 0.5 * math.sin(S.G.t * 4)
        lg.setColor(0.3, 0.3, 0.34); lg.rectangle("fill", s.x + 60, s.y - 60, 220, 130)
        lg.setColor(0.45, 0.2, 0.2); lg.rectangle("fill", s.x + 70, s.y - 50, 200, 110)
        lg.setColor(1, 0.3, 0.25, 0.14 + 0.1 * pulse); lg.circle("fill", s.x, s.y, 140)
        lg.setColor(1, 0.3, 0.25, 0.9); lg.setLineWidth(3); lg.circle("line", s.x, s.y, 140); lg.setLineWidth(1)
        S.worldText("СКЛАД", s.x, s.y - 190 - pulse * 6, S.F.bold, {1, 0.45, 0.4}, 120)
        if s.progress > 0 then
            lg.setColor(0, 0, 0, 0.6); lg.rectangle("fill", s.x - 50, s.y - 150, 100, 12, 6, 6)
            lg.setColor(COL.green); lg.rectangle("fill", s.x - 50, s.y - 150, 100 * s.progress / s.need, 12, 6, 6)
        end
    end

    -- ---------------------------------------------------------------- гонки
    local function raceEvent()
        local G = S.G
        local road = W.roads[2]
        local dir = rnd(2) == 1 and 1 or -1
        local along = rnd(1500, 7000)
        G.raceId = (G.raceId or 0) + 1
        for i = 1, 2 do
            local c = S.makeNPC(road, along - dir * (i - 1) * 40, dir)
            c.viol = "speeding"; c.factor = 1.55; c.race = G.raceId
            c.laneOverride = road.w * (i == 1 and 0.14 or 0.36)
            c.contra = nil; c.pass = nil
            table.insert(G.npcs, c)
        end
        S.dispatch(("Информация об уличных гонках: два автомобиля на %s, %s. Остановите обоих."):format(road.name, ({[1] = "на восток", [-1] = "на запад"})[dir]), "call")
    end

    function S.raceResolved(c)
        local G = S.G
        G.races = G.races or {}
        G.races[c.race] = (G.races[c.race] or 0) + 1
        if G.races[c.race] == 2 then S.award(200, 25, 3, "Оба гонщика остановлены: бонус") end
    end

    function S.eventsUpdate(dt)
        local G = S.G
        G.evT = G.evT - dt
        if G.evT <= 0 then G.evT = rnd(240, 360); raceEvent() end
    end
end
