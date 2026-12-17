-- Сохранение прогресса и настроек (love.filesystem, файл save.lua)
local Sv = {}
local FILE = "save.lua"

local function ser(v)
    local t = type(v)
    if t == "number" or t == "boolean" then return tostring(v) end
    if t == "string" then return string.format("%q", v) end
    if t == "table" then
        local parts = {}
        for k, x in pairs(v) do
            local key = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", k) .. "]")
            table.insert(parts, key .. "=" .. ser(x))
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "nil"
end

function Sv.write(data)
    return pcall(love.filesystem.write, FILE, "return " .. ser(data))
end

function Sv.read()
    if not love.filesystem.getInfo(FILE) then return nil end
    local ok, chunk = pcall(love.filesystem.load, FILE)
    if not ok or not chunk then return nil end
    local ok2, t = pcall(chunk)
    if ok2 and type(t) == "table" then return t end
end

function Sv.erase() pcall(love.filesystem.remove, FILE) end
return Sv
