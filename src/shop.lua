-- Улучшения патрульной машины (покупаются у участка шерифа через MDT)
return function(S)
    S.UPGRADES = {
        {id = "engine", name = "Двигатель",        max = 2, price = {600, 1500}, desc = "Быстрее разгон и выше максимальная скорость."},
        {id = "tires",  name = "Шины",             max = 2, price = {500, 1200}, desc = "Лучше сцепление, особенно на мокрой дороге."},
        {id = "bumper", name = "Усиленный бампер", max = 1, price = {700},       desc = "Таран сильнее повреждает беглецов."},
        {id = "spikes", name = "Шипомёт",          max = 2, price = {900, 1800}, desc = "На 2 шипа больше и быстрее перезарядка."},
        {id = "radar",  name = "Радар Pro",        max = 2, price = {800, 1600}, desc = "Дальность радара +120 за уровень."},
        {id = "drone",  name = "Дрон (клавиша C)", max = 1, price = {1200},      desc = "Вид сверху на 20 секунд, подписи номеров и скоростей."},
    }

    function S.upLevel(id) return S.G.up[id] or 0 end

    function S.computeStats()
        local L = S.upLevel
        S.G.stats = {
            accel = 640 + 50 * L("engine"), drag = 1.0 - 0.03 * L("engine"), grip = 7 + 1.2 * L("tires"),
            ramMul = 1 + 0.6 * L("bumper"), maxSpikes = 3 + 2 * L("spikes"), spikeRecharge = 18 - 4 * L("spikes"),
            radarRange = 520 + 120 * L("radar"), drone = L("drone") > 0,
        }
    end

    function S.buyUpgrade(id)
        local G = S.G
        for _, u in ipairs(S.UPGRADES) do
            if u.id == id then
                local lv = S.upLevel(id)
                if lv >= u.max then S.logMsg("Это улучшение уже максимальное", "info"); return end
                if not S.W.nearStation(G.player.x, G.player.y) then S.logMsg("Улучшения ставят только возле участка шерифа", "bad"); return end
                local price = u.price[lv + 1]
                if G.money < price then S.logMsg("Не хватает денег: нужно $" .. price, "bad"); return end
                G.money = G.money - price
                G.up[id] = lv + 1
                S.computeStats()
                S.logMsg("Установлено: " .. u.name, "good")
                S.saveNow()
                return
            end
        end
    end
end
