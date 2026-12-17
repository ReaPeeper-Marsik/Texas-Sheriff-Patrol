-- Рация: диспетчер, юниты-помощники шерифа, BOLO, подкрепление, база номеров
return function(S)
    local U, W, A = S.U, S.W, S.A
    local rnd, pick, dist, clamp = U.rnd, U.pick, U.dist, U.clamp
    local WORLD_W, WORLD_H = U.WORLD_W, U.WORLD_H

    -- ---------------------------------------------------------------- журнал
    function S.radio(who, text, kind, pitch)
        local G = S.G
        local e = {who = who, text = text, kind = kind or "info", t = G.t, ts = S.wxClockText()}
        table.insert(G.log, e); if #G.log > 8 then table.remove(G.log, 1) end
        table.insert(G.hist, e); if #G.hist > 60 then table.remove(G.hist, 1) end
        A.play("blip", pitch or (who == "Диспетчер" and 0.75 or 1.1 + rnd() * 0.4), 0.7)
    end
    function S.logMsg(text, kind) S.radio(nil, text, kind) end
    function S.dispatch(text, kind) S.radio("Диспетчер", text, kind or "disp", 0.7) end
    function S.later(delay, fn) table.insert(S.G.sched, {t = delay, fn = fn}) end
    function S.say(delay, who, text, kind, pitch) S.later(delay, function() S.radio(who, text, kind, pitch) end) end

    function S.locOf(x, y)
        local r, best = W.roadAt(x, y), 200
        if not r then
            for _, rd in ipairs(W.roads) do
                local d = math.abs((rd.axis == "h" and y or x) - rd.c)
                if d < best then r, best = rd, d end
            end
        end
        return (r and r.name or "вне дороги") .. " (" .. W.districtAt(x, y).name .. ")"
    end

    local DIRW = {h = {[1] = "на восток", [-1] = "на запад"}, v = {[1] = "на юг", [-1] = "на север"}}
    local function dirOf(c) return DIRW[c.axis][c.dir] end
    local function locCar(c) return c.road.name .. ", " .. W.districtAt(c.x, c.y).name end

    -- ---------------------------------------------------------------- юниты
    local NAMES = {"Hayes", "Reed", "Cooper", "Brooks", "Walker"}
    local IDS = {2, 4, 5, 7, 9}
    local PATROL_LINES = {
        function(c) return ("Патрулирую %s, %s."):format(c.road.name, dirOf(c)) end,
        function(c) return ("Проезжаю %s, всё спокойно."):format(c.road.name) end,
        function(c) return ("Нахожусь в районе «%s». Движение свободное."):format(W.districtAt(c.x, c.y).name) end,
        function(c) return ("%s, проверяю территорию."):format(c.road.name) end,
    }

    function S.unitsInit()
        local G = S.G
        G.units = {}
        for i, id in ipairs(IDS) do
            local road = pick(W.roads)
            local len = road.axis == "h" and WORLD_W or WORLD_H
            local car = S.makeNPC(road, rnd(300, len - 300), rnd(2) == 1 and 1 or -1)
            car.state = "unit"; car.viol = nil; car.contra = nil; car.pass = nil; car.len = 52
            car.unit = true; car.uTarget = 290; car.color = {0.95, 0.95, 0.97}
            local u = {id = id, call = "Юнит " .. id, name = "Dep. " .. NAMES[i], state = "patrol", t = rnd(5, 16), car = car}
            car.u = u
            table.insert(G.npcs, car); table.insert(G.units, u)
        end
    end

    function S.unitTurn(c)
        if c.noTurn then return false end
        if rnd() < 0.3 then return true, (rnd(2) == 1 and 1 or -1) end
        return false
    end

    function S.unitStateText(u)
        return ({patrol = "патруль", stop = "остановка ТС", chase = "ПОГОНЯ", ["break"] = "перерыв (код 7)",
            call = "едет на вызов", scene = "на месте", backup = "едет на помощь"})[u.state] or u.state
    end

    local function unitSay(u, text) S.radio(u.call, text, "unit", 0.95 + (u.id % 5) * 0.1) end
    local function backToPatrol(u)
        local c = u.car
        u.state = "patrol"; u.t = rnd(12, 24); c.uLights = false; c.pull = false; c.noTurn = false
        c.uTarget = 290
    end

    local function relocateToCall(u, call)
        local c, road = u.car, call.road
        local len = road.axis == "h" and WORLD_W or WORLD_H
        S.teleportRail(c, function()
            c.road = road; c.axis = road.axis; c.lat = road.w * 0.25; c.latTarget = c.lat
            if call.along > 1500 then c.dir = 1; c.along = call.along - 1300 else c.dir = -1; c.along = call.along + 1300 end
            c.along = clamp(c.along, 150, len - 150)
        end)
        c.noTurn = true
    end

    function S.unitsUpdate(dt)
        local G = S.G
        local p = G.player
        for _, u in ipairs(G.units) do
            local c = u.car
            u.t = u.t - dt
            if u.state == "patrol" then
                c.uTarget = 290; c.uLights = false; c.pull = false
                if u.t <= 0 then
                    local pending
                    for _, call in ipairs(G.calls) do
                        if call.status == "pending" and call.age > 25 then pending = call; break end
                    end
                    local r = rnd()
                    if pending and r < 0.5 and dist(c.x, c.y, p.x, p.y) > 1000 then
                        u.state = "call"; u.call_ = pending; u.t = 80
                        pending.status = "taken"; pending.takenBy = u
                        relocateToCall(u, pending)
                        c.uTarget = 400; c.uLights = true
                        S.dispatch(u.call .. " принял вызов: " .. pending.type.text .. ", " .. pending.road.name .. ".")
                        unitSay(u, "Принял, выдвигаюсь.")
                    elseif r < 0.4 then
                        u.state = "stop"; u.t = rnd(20, 35); c.uTarget = 0; c.pull = true; c.uLights = true
                        unitSay(u, ("Остановка транспорта, номер %s, %s."):format(S.newPlate(), locCar(c)))
                    elseif r < 0.5 then
                        u.state = "chase"; u.t = rnd(14, 22); c.uTarget = 470; c.uLights = true
                        unitSay(u, ("Преследую %s %s, %s, %s! Прошу подкрепление!"):format(pick(S.CNAMES), pick({"седан", "внедорожник", "пикап"}), c.road.name, dirOf(c)))
                        S.dispatch("Всем свободным юнитам: " .. u.call .. " в погоне, " .. c.road.name .. ". Поддержите.")
                    elseif r < 0.58 then
                        u.state = "break"; u.t = 24; c.uTarget = 0; c.pull = true
                        unitSay(u, "Код 7, перерыв. " .. locCar(c))
                    else
                        u.t = rnd(14, 26)
                        unitSay(u, pick(PATROL_LINES)(c))
                    end
                end
            elseif u.state == "stop" then
                c.uTarget = 0; c.pull = true; c.uLights = true
                if u.t <= 0 then unitSay(u, "Код 4, остановка завершена. Продолжаю патруль."); backToPatrol(u) end
            elseif u.state == "break" then
                c.uTarget = 0; c.pull = true
                if u.t <= 0 then unitSay(u, "Перерыв окончен, возвращаюсь на патруль."); backToPatrol(u) end
            elseif u.state == "chase" then
                c.uTarget = 470; c.uLights = true
                if u.t <= 0 then unitSay(u, "Подозреваемый задержан. Код 4."); backToPatrol(u) end
            elseif u.state == "call" then
                c.uTarget = 400; c.uLights = true
                local call = u.call_
                if call and dist(c.x, c.y, call.x, call.y) < 170 then
                    u.state = "scene"; u.t = 18; c.uTarget = 0; c.pull = true
                    unitSay(u, "Прибыл на место вызова.")
                elseif u.t <= 0 then
                    if call then call.status = "pending"; call.age = 0 end
                    backToPatrol(u)
                end
            elseif u.state == "scene" then
                c.uTarget = 0; c.pull = true; c.uLights = true
                if u.t <= 0 then
                    local call = u.call_
                    if call then
                        for i = #G.calls, 1, -1 do if G.calls[i] == call then table.remove(G.calls, i) end end
                        unitSay(u, "Вызов закрыт. Код 4.")
                    else
                        unitSay(u, "Всё в порядке. Код 4.")
                    end
                    u.call_ = nil
                    backToPatrol(u)
                end
            elseif u.state == "backup" then
                c.uTarget = 400; c.uLights = true
                if u.t <= 0 then backToPatrol(u) end
            end
        end
    end

    -- ---------------------------------------------------------------- вызовы
    function S.acceptCall(call)
        if call.status ~= "pending" then return end
        call.status = "accepted"
        S.radio("Юнит 1", "Диспетчер, Юнит 1 принимает вызов: " .. call.type.text .. ".", "me")
        S.say(1.2, "Диспетчер", "Принято, Юнит 1. " .. call.type.code .. ", " .. call.road.name .. ".", "disp")
    end

    -- ---------------------------------------------------------------- BOLO
    function S.boloAnnounce(c)
        local G = S.G
        c.bolo = true
        c.viol = "warrant"
        local desc = c.colorName .. " " .. S.modelOf(c)
        table.insert(G.bolos, {plate = c.plate, desc = desc, reason = "розыск по ордеру", t = G.t, car = c})
        S.dispatch(("BOLO: %s, номер %s, в розыске. Последний раз замечен: %s."):format(desc, c.plate, S.locOf(c.x, c.y)), "call")
    end

    -- ---------------------------------------------------------------- подкрепление
    function S.requestBackup()
        local G = S.G
        if G.backupCd > 0 then
            S.logMsg(("Подкрепление будет доступно через %d с"):format(math.ceil(G.backupCd)), "bad"); return
        end
        local chase
        for _, c in ipairs(G.npcs) do if c.state == "fleeing" then chase = c; break end end
        local best, bd
        for _, u in ipairs(G.units) do
            if u.state == "patrol" or u.state == "break" then
                local d = dist(u.car.x, u.car.y, G.player.x, G.player.y)
                if d > 1000 and (not bd or d < bd) then best, bd = u, d end
            end
        end
        S.radio("Юнит 1", chase and "Диспетчер, веду погоню, прошу подкрепление!" or "Диспетчер, прошу подкрепление на моей позиции.", "me")
        if not best then
            S.say(1.2, "Диспетчер", "Юнит 1, свободных юнитов рядом нет. Держитесь.", "disp")
            G.backupCd = 20
            return
        end
        G.backupCd = 90
        S.say(1.2, "Диспетчер", best.call .. ", поддержите юнит 1.", "disp")
        S.say(2.4, best.call, "Принял, выдвигаюсь.", "unit")
        best.state = "backup"; best.t = 25
        if chase then
            S.later(10, function()
                if chase.dead or chase.state ~= "fleeing" then return end
                local len = chase.axis == "h" and WORLD_W or WORLD_H
                local pa = clamp(chase.along + chase.dir * (chase.speed * 3.5 + 300), 200, len - 200)
                local x, y, angle
                if chase.axis == "h" then x, y, angle = pa, chase.road.c, math.pi / 2 else x, y, angle = chase.road.c, pa, 0 end
                S.placeStripAt(x, y, angle, chase.road.w)
                local c = best.car
                S.teleportRail(c, function()
                    c.road = chase.road; c.axis = chase.axis; c.dir = chase.dir
                    c.along = clamp(pa - chase.dir * 140, 150, len - 150)
                    c.lat = chase.road.w / 2 + 26; c.latTarget = c.lat
                end)
                c.speed = 0; c.uTarget = 0; c.pull = true; c.uLights = true; c.noTurn = true
                S.radio(best.call, "Шипы выставлены на " .. chase.road.name .. " впереди подозреваемого!", "unit")
                best.state = "scene"; best.t = 14; best.call_ = nil
            end)
        else
            S.later(12, function()
                local p = G.player
                local road = W.roadAt(p.x, p.y)
                local c = best.car
                if road then
                    local len = road.axis == "h" and WORLD_W or WORLD_H
                    local pa = road.axis == "h" and p.x or p.y
                    S.teleportRail(c, function()
                        c.road = road; c.axis = road.axis; c.dir = 1
                        c.along = clamp(pa - 240, 150, len - 150)
                        c.lat = road.w / 2 + 26; c.latTarget = c.lat
                    end)
                    c.speed = 0
                end
                c.uTarget = 0; c.pull = true; c.uLights = true; c.noTurn = true
                S.radio(best.call, "Прибыл на место, прикрываю вас.", "unit")
                best.state = "scene"; best.t = 16; best.call_ = nil
            end)
        end
    end

    function S.reportStatus()
        local p = S.G.player
        S.radio("Юнит 1", "Диспетчер, Юнит 1, нахожусь: " .. S.locOf(p.x, p.y) .. ". Статус: патруль.", "me")
        S.say(1.4, "Диспетчер", "Принято, Юнит 1. Код 4.", "disp")
    end

    function S.forecast()
        S.radio("Юнит 1", "Диспетчер, запрашиваю прогноз и время.", "me")
        S.say(1.4, "Диспетчер", ("Время %s. Погода: %s."):format(S.wxClockText(), S.wxName():lower()), "disp")
    end

    -- ---------------------------------------------------------------- база номеров
    function S.plateInfo(plate)
        local G = S.G
        plate = plate:upper()
        if not plate:find("-") and #plate == 6 then plate = plate:sub(1, 3) .. "-" .. plate:sub(4) end
        local found
        for _, c in ipairs(G.npcs) do if not c.unit and c.plate == plate then found = c; break end end
        G.shift.lookups = G.shift.lookups + 1
        if not found then
            S.say(1.2, "Диспетчер", plate .. ": запись в базе не найдена.", "disp")
            return {{"Номер " .. plate .. " не найден в базе данных.", U.COL.dim}}
        end
        local c = found
        c.looked = true
        local lines, flags = {}, {}
        local function add(t, bad) table.insert(lines, {t, bad and U.COL.red or U.COL.white}); if bad then table.insert(flags, bad) end end
        add("Владелец: " .. c.name)
        add("Авто: " .. c.colorName .. " " .. S.modelOf(c))
        add(c.viol == "registration" and "Регистрация: ПРОСРОЧЕНА" or "Регистрация: действительна", c.viol == "registration" and "регистрация просрочена")
        add(c.viol == "insurance" and "Страховка: ОТСУТСТВУЕТ" or "Страховка: действительна", c.viol == "insurance" and "нет страховки")
        add(c.viol == "license" and "Права: ПРОСРОЧЕНЫ" or "Права: действительны", c.viol == "license" and "права просрочены")
        add(c.viol == "warrant" and "Ордера: ЕСТЬ ОРДЕР НА АРЕСТ" or "Ордера: нет", c.viol == "warrant" and "ордер на арест")
        if c.bolo then table.insert(lines, {"BOLO: автомобиль в розыске", U.COL.gold}) end
        if c.caseVan or c.caseBoss then table.insert(lines, {"Связано с делом №" .. (G.case and G.case.no or "?"), U.COL.gold}) end
        local summary = #flags > 0 and (plate .. ": " .. table.concat(flags, ", ") .. ".") or (plate .. ": чисто.")
        S.say(1.2, "Диспетчер", summary, "disp")
        return lines
    end

    -- ---------------------------------------------------------------- фон радио
    local HEADLINES = {
        "Ночные заморозки не угрожают урожаю хлопка в округе.",
        "На ярмарке округа открылся конкурс по барбекю.",
        "Шериф напоминает: за превышение скорости штраф от 150 долларов.",
        "Школьная футбольная команда выиграла матч в овертайме.",
        "На ферме Миллеров потерялись три коровы. Звоните в участок.",
        "Синоптики обещают пыльные бури в конце недели.",
        "На Highway 87 планируют ремонт покрытия.",
        "В Мидленде пройдёт ежегодное родео.",
    }

    function S.radioUpdate(dt)
        local G = S.G
        for i = #G.sched, 1, -1 do
            local s = G.sched[i]
            s.t = s.t - dt
            if s.t <= 0 then table.remove(G.sched, i); s.fn() end
        end
        G.backupCd = math.max(0, G.backupCd - dt)
        S.unitsUpdate(dt)

        G.chatT = G.chatT - dt
        if G.chatT <= 0 then
            G.chatT = rnd(40, 75)
            local u = pick(G.units)
            if u.state == "patrol" then
                S.dispatch(u.call .. ", доложите статус.")
                S.say(2.5, u.call, pick(PATROL_LINES)(u.car), "unit", 0.95 + (u.id % 5) * 0.1)
            end
        end
        G.newsT = G.newsT - dt
        if G.newsT <= 0 then
            G.newsT = rnd(80, 140)
            if S.settings.music then S.radio("KTXS 101.5", pick(HEADLINES), "news", 1.6) end
        end
        G.boloT = G.boloT - dt
        if G.boloT <= 0 then
            G.boloT = rnd(220, 340)
            local cands = {}
            for _, c in ipairs(G.npcs) do
                if c.state == "driving" and not c.unit and not c.caseVan and not c.bolo
                    and dist(c.x, c.y, G.player.x, G.player.y) > 900 then table.insert(cands, c) end
            end
            if #cands > 0 then S.boloAnnounce(pick(cands)) end
        end
        for i = #G.bolos, 1, -1 do
            local b = G.bolos[i]
            if b.car.dead or G.t - b.t > 900 then table.remove(G.bolos, i)
            elseif not b.seen and G.radar == b.car then
                b.seen = true
                S.radio("Юнит 1", "Диспетчер, вижу автомобиль из BOLO, номер " .. b.plate .. ".", "me")
                S.say(1.4, "Диспетчер", "Принято. Остановите и проверьте водителя.", "disp")
            end
        end
    end
end
