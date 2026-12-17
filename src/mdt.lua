-- MDT (Mobile Data Terminal): планшет в патрульной машине. Открывается клавишей Tab.
-- Пока он открыт, мир идёт в замедленном темпе, управление машиной отключено.
return function(S)
    local U, W = S.U, S.W
    local lg = love.graphics
    local COL, dist = U.COL, U.dist
    local TABS = {"ВЫЗОВЫ", "НОМЕРА", "ЮНИТЫ", "BOLO / ДЕЛО", "ГАРАЖ", "РАЦИЯ", "СМЕНА"}
    local RADIO_ACTIONS = {"Доложить статус", "Запросить подкрепление", "Запросить время и погоду"}
    local SHIFT_ACTIONS = {"Завершить смену и сохранить", "Сохранить прогресс"}
    S.mdt = {tab = 1, sel = 1, input = "", result = nil}

    local function visibleCalls()
        local t = {}
        for _, c in ipairs(S.G.calls) do if c.status ~= "taken" then table.insert(t, c) end end
        return t
    end

    local function listSize()
        local m, G = S.mdt, S.G
        if m.tab == 1 then return math.max(1, #visibleCalls())
        elseif m.tab == 2 then return math.max(1, #G.seen)
        elseif m.tab == 3 then return #G.units
        elseif m.tab == 4 then return math.max(1, #G.bolos)
        elseif m.tab == 5 then return #S.UPGRADES
        elseif m.tab == 6 then return #RADIO_ACTIONS end
        return #SHIFT_ACTIONS
    end

    function S.mdtOpen() S.scene = "mdt"; S.mdt.sel = 1 end

    function S.mdtText(t)
        local m = S.mdt
        if m.skipText then m.skipText = false; return end
        if m.tab ~= 2 then return end
        t = t:upper():gsub("[^A-Z0-9%-]", "")
        if #m.input + #t <= 7 then m.input = m.input .. t end
    end

    function S.mdtKey(key)
        local m, G = S.mdt, S.G
        if key == "tab" or key == "escape" then S.scene = "play"; return end
        if key == "left" then m.tab = (m.tab - 2) % #TABS + 1; m.sel = 1; return end
        if key == "right" then m.tab = m.tab % #TABS + 1; m.sel = 1; return end
        if key == "up" then m.sel = math.max(1, m.sel - 1); return end
        if key == "down" then m.sel = math.min(listSize(), m.sel + 1); return end
        local n = tonumber(key)
        if n and n >= 1 and n <= #TABS and m.tab ~= 2 then m.tab = n; m.sel = 1; m.skipText = true; return end
        if key == "backspace" and m.tab == 2 then m.input = m.input:sub(1, -2); return end
        if key == "return" or key == "kpenter" then
            if m.tab == 1 then
                local c = visibleCalls()[m.sel]
                if c then S.acceptCall(c) end
            elseif m.tab == 2 then
                local plate = m.input
                if plate == "" and G.seen[m.sel] then plate = G.seen[m.sel].plate end
                if plate ~= "" then m.result = {plate = plate, lines = S.plateInfo(plate)} end
            elseif m.tab == 5 then S.buyUpgrade(S.UPGRADES[m.sel].id)
            elseif m.tab == 6 then
                if m.sel == 1 then S.reportStatus() elseif m.sel == 2 then S.requestBackup() else S.forecast() end
            elseif m.tab == 7 then
                if m.sel == 1 then S.endShift() else S.saveNow(); S.logMsg("Прогресс сохранён", "good") end
            end
        end
    end

    local function row(x, y, w, h, selected)
        lg.setColor(selected and {0.2, 0.5, 0.9, 0.35} or {1, 1, 1, 0.06}); lg.rectangle("fill", x, y, w, h, 6, 6)
        if selected then lg.setColor(0.3, 0.7, 1, 0.8); lg.rectangle("line", x, y, w, h, 6, 6) end
    end

    function S.mdtDraw(Wd, Ht)
        local ui, F, G, m, p = S.ui, S.F, S.G, S.mdt, S.G.player
        local bw, bh = math.min(960, Wd - 40), math.min(600, Ht - 40)
        local x, y = Wd / 2 - bw / 2, Ht / 2 - bh / 2
        lg.setColor(0, 0, 0, 0.6); lg.rectangle("fill", 0, 0, Wd, Ht)
        lg.setColor(0.03, 0.05, 0.08, 0.98); lg.rectangle("fill", x, y, bw, bh, 14, 14)
        lg.setColor(0.2, 0.6, 1, 0.7); lg.setLineWidth(2); lg.rectangle("line", x, y, bw, bh, 14, 14); lg.setLineWidth(1)
        local _, rname = S.rankInfo(G.pts)
        ui.label("SHERIFF MDT", x + 20, y + 12, F.bold, COL.blue)
        ui.label(S.wxClockText() .. "   " .. S.wxName() .. "   " .. W.districtAt(p.x, p.y).name, x, y + 14, F.norm, COL.dim, bw, "center")
        ui.label("Юнит 1 · " .. rname, x, y + 14, F.norm, COL.gold, bw - 20, "right")
        local tx = x + 14
        lg.setFont(F.small)
        for i, name in ipairs(TABS) do
            local tw = F.small:getWidth(name) + 22
            lg.setColor(i == m.tab and {0.2, 0.5, 0.9, 0.9} or {1, 1, 1, 0.08}); lg.rectangle("fill", tx, y + 48, tw, 26, 6, 6)
            lg.setColor(i == m.tab and COL.white or COL.dim); lg.print(name, tx + 11, y + 53)
            tx = tx + tw + 6
        end
        local cx, cy, cw = x + 16, y + 90, bw - 32
        local half = 450

        if m.tab == 1 then
            local list = visibleCalls()
            if #list == 0 then ui.label("Нет активных вызовов. Диспетчер сообщит о новых.", cx, cy + 10, F.norm, COL.dim) end
            for i, c in ipairs(list) do
                local ry = cy + (i - 1) * 52
                row(cx, ry, half, 46, i == m.sel)
                ui.label(c.type.code .. "  " .. c.type.text, cx + 10, ry + 4, F.small, COL.white, half - 20)
                ui.label(("%s · %d м · %s"):format(c.road.name, math.floor(dist(p.x, p.y, c.x, c.y) / 11.2), c.status == "accepted" and "ПРИНЯТ" or "ожидает"),
                    cx + 10, ry + 24, F.small, c.status == "accepted" and COL.green or COL.gold, half - 20)
            end
            local c = list[m.sel]
            ui.panel(cx + half + 20, cy, cw - half - 20, 250, 0.6)
            if c then
                local dx = cx + half + 34
                ui.label(c.type.text, dx, cy + 12, F.bold, COL.white, cw - half - 48)
                ui.label("Место: " .. S.locOf(c.x, c.y), dx, cy + 60, F.norm, COL.dim, cw - half - 48)
                ui.label(("Награда: $%d, +%d очков"):format(c.type.money, c.type.pts), dx, cy + 100, F.norm, COL.green)
                ui.label(("Осталось времени: %d с"):format(math.max(0, 140 - c.t)), dx, cy + 126, F.norm, COL.gold)
                ui.label(c.status == "pending" and "Enter: принять вызов" or "Вызов принят. Езжай к метке.", dx, cy + 190, F.norm, COL.blue)
            end

        elseif m.tab == 2 then
            ui.panel(cx, cy, 300, 40, 0.6)
            local cursor = (math.floor(love.timer.getTime() * 2) % 2 == 0) and "_" or " "
            ui.label("НОМЕР: " .. m.input .. cursor, cx + 12, cy + 9, F.bold, COL.white)
            ui.label("Последние номера с радара:", cx, cy + 52, F.small, COL.dim)
            if #G.seen == 0 then ui.label("Пока пусто: подъезжай к машинам, радар запишет номера.", cx, cy + 74, F.small, COL.dim, 380) end
            for i, s in ipairs(G.seen) do
                if i > 8 then break end
                local ry = cy + 74 + (i - 1) * 42
                row(cx, ry, 380, 36, i == m.sel)
                ui.label(("%s   %s   %d mph"):format(s.plate, s.desc, s.mph), cx + 10, ry + 8, F.small, COL.white, 360)
            end
            ui.panel(cx + 400, cy, cw - 400, 330, 0.6)
            if m.result then
                ui.label("Запрос: " .. m.result.plate, cx + 416, cy + 10, F.bold, COL.blue)
                for i, l in ipairs(m.result.lines) do ui.label(l[1], cx + 416, cy + 44 + (i - 1) * 28, F.norm, l[2], cw - 430) end
            else
                ui.label("Введи номер и нажми Enter\nили выбери номер из списка слева.", cx + 416, cy + 14, F.norm, COL.dim, cw - 430)
            end

        elseif m.tab == 3 then
            for i, u in ipairs(G.units) do
                local ry = cy + (i - 1) * 62
                row(cx, ry, half, 56, i == m.sel)
                ui.label(u.call .. " · " .. u.name, cx + 10, ry + 4, F.norm, COL.white, half - 20)
                ui.label(S.unitStateText(u) .. " · " .. S.locOf(u.car.x, u.car.y), cx + 10, ry + 30, F.small, COL.dim, half - 20)
            end
            local mx, my, mw = cx + half + 20, cy, cw - half - 20
            local sc = mw / U.WORLD_W
            ui.panel(mx - 4, my - 4, mw + 8, U.WORLD_H * sc + 8, 0.7)
            lg.setColor(0.45, 0.45, 0.5)
            for _, r in ipairs(W.roads) do
                local th = math.max(2, r.w * sc)
                if r.axis == "h" then lg.rectangle("fill", mx, my + r.c * sc - th / 2, mw, th) else lg.rectangle("fill", mx + r.c * sc - th / 2, my, th, U.WORLD_H * sc) end
            end
            lg.setFont(F.small)
            for _, u in ipairs(G.units) do
                lg.setColor(COL.blue); lg.circle("fill", mx + u.car.x * sc, my + u.car.y * sc, 5)
                lg.setColor(COL.white); lg.print(tostring(u.id), mx + u.car.x * sc + 6, my + u.car.y * sc - 8)
            end
            lg.setColor(COL.gold)
            for _, c in ipairs(G.calls) do if c.status ~= "taken" then lg.circle("fill", mx + c.x * sc, my + c.y * sc, 4) end end
            lg.setColor(COL.green); lg.circle("fill", mx + p.x * sc, my + p.y * sc, 6)
            ui.label("Вы — зелёная точка, юниты — синие, вызовы — жёлтые", mx, my + U.WORLD_H * sc + 10, F.small, COL.dim, mw)

        elseif m.tab == 4 then
            ui.label("BOLO (розыск автомобилей)", cx, cy - 4, F.small, COL.dim)
            if #G.bolos == 0 then ui.label("Активных BOLO нет.", cx, cy + 22, F.norm, COL.dim) end
            for i, b in ipairs(G.bolos) do
                local ry = cy + 22 + (i - 1) * 50
                row(cx, ry, half, 44, i == m.sel)
                ui.label(b.plate .. " · " .. b.desc, cx + 10, ry + 4, F.norm, COL.white, half - 20)
                ui.label(b.reason, cx + 10, ry + 24, F.small, COL.gold, half - 20)
            end
            ui.panel(cx + half + 20, cy, cw - half - 20, 300, 0.6)
            local dx = cx + half + 34
            local k = G.case
            if k then
                ui.label(("Дело №%d «%s»"):format(k.no, k.def.name), dx, cy + 12, F.bold, COL.gold, cw - half - 48)
                local txt = ({
                    ("Этап 1/3: найти и задержать водителя белого фургона, номер %s."):format(k.plate),
                    "Этап 2/3: осмотреть склад. Езжай к красной метке и останься в круге.",
                    "Этап 3/3: задержать главаря, он уходит от погони.",
                })[k.stage]
                ui.label(txt, dx, cy + 54, F.norm, COL.white, cw - half - 48)
            else
                ui.label("Активных дел нет. Новое дело поступит от диспетчера.", dx, cy + 14, F.norm, COL.dim, cw - half - 48)
            end
            ui.label("Закрыто дел за смену: " .. G.shift.cases, dx, cy + 250, F.small, COL.dim)

        elseif m.tab == 5 then
            for i, u in ipairs(S.UPGRADES) do
                local ry = cy + (i - 1) * 52
                local lv = S.upLevel(u.id)
                row(cx, ry, half, 46, i == m.sel)
                ui.label(("%s   %d/%d"):format(u.name, lv, u.max), cx + 10, ry + 4, F.norm, COL.white, half - 20)
                ui.label(lv >= u.max and "МАКСИМУМ" or ("$" .. u.price[lv + 1]), cx + 10, ry + 24, F.small, lv >= u.max and COL.green or COL.gold, half - 20)
            end
            ui.panel(cx + half + 20, cy, cw - half - 20, 250, 0.6)
            local dx = cx + half + 34
            local u = S.UPGRADES[m.sel]
            ui.label(u.name, dx, cy + 12, F.bold, COL.white, cw - half - 48)
            ui.label(u.desc, dx, cy + 54, F.norm, COL.dim, cw - half - 48)
            ui.label("Деньги: $" .. G.money, dx, cy + 130, F.norm, COL.green)
            local near = W.nearStation(p.x, p.y)
            ui.label(near and "Ты у участка шерифа. Enter: купить." or "Улучшения ставят только у участка шерифа (синее здание у Main St).", dx, cy + 170, F.norm, near and COL.green or COL.red, cw - half - 48)

        elseif m.tab == 6 then
            for i, a in ipairs(RADIO_ACTIONS) do
                local ry = cy + (i - 1) * 52
                row(cx, ry, half - 80, 46, i == m.sel)
                ui.label(a, cx + 12, ry + 12, F.norm, COL.white, half - 100)
            end
            ui.label(G.backupCd > 0 and ("Подкрепление через %d с"):format(math.ceil(G.backupCd)) or "Подкрепление доступно", cx, cy + 170, F.small, G.backupCd > 0 and COL.red or COL.green)
            ui.panel(cx + half - 40, cy, cw - half + 40, 380, 0.6)
            local n = #G.hist
            for i = math.max(1, n - 12), n do
                local e = G.hist[i]
                local col = S.LOGCOL[e.kind] or COL.dim
                local line = e.ts .. " " .. (e.who and ("[" .. e.who .. "] ") or "") .. e.text
                ui.label(line, cx + half - 28, cy + 8 + (i - math.max(1, n - 12)) * 28, F.small, col, cw - half + 20)
            end

        elseif m.tab == 7 then
            for i, a in ipairs(SHIFT_ACTIONS) do
                local ry = cy + (i - 1) * 52
                row(cx, ry, half - 80, 46, i == m.sel)
                ui.label(a, cx + 12, ry + 12, F.norm, COL.white, half - 100)
            end
            ui.panel(cx + half - 40, cy, cw - half + 40, 380, 0.6)
            local s = G.shift
            local rows = {
                {"Остановок", s.stops}, {"Штрафов", s.fines}, {"Предупреждений", s.warnings}, {"Арестов", s.arrests},
                {"Вызовов закрыто", s.calls}, {"Дел закрыто", s.cases}, {"Ошибок (репутация)", s.errors}, {"Заработано", "$" .. s.earned},
            }
            ui.label("ЭТА СМЕНА", cx + half - 24, cy + 8, F.small, COL.gold)
            for i, r in ipairs(rows) do
                ui.label(r[1], cx + half - 24, cy + 28 + i * 30, F.norm, COL.dim)
                ui.label(tostring(r[2]), cx + half - 24, cy + 28 + i * 30, F.bold, COL.white, cw - half + 10, "right")
            end
        end
        ui.label("←/→ вкладки    ↑/↓ выбор    Enter действие    Tab закрыть", x, y + bh - 30, F.small, COL.dim, bw, "center")
    end
end
