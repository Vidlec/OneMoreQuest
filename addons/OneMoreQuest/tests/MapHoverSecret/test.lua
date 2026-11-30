local checks = 0
local function check(value, message)
    assert(value, message)
    checks = checks + 1
end
local ns =
    { registerModule = function() end, CreateFrame = function() end, settings = { shouldShowMinimapPins = true } }
assert(loadfile(ADDON_ROOT .. "/Map/MapHover.lua"))("OneMoreQuest", ns)
local function find(fn, name, seen)
    seen = seen or {}
    if seen[fn] then
        return
    end
    seen[fn] = true
    for i = 1, 100 do
        local n, v = debug.getupvalue(fn, i)
        if not n then
            break
        end
        if n == name then
            return v
        end
        if type(v) == "function" then
            local found = find(v, name, seen)
            if found then
                return found
            end
        end
    end
end
local isOverPin = assert(find(ns.MapHover.updateMap, "isOverPin"))
local describeFrame = assert(find(ns.MapHover.updateMap, "describeFrame"))
local getMinimapCursor = assert(find(ns.MapHover.addMinimapLines, "getMinimapCursor"))
local findMinimapQuests = assert(find(ns.MapHover.updateMinimap, "findMinimapQuests"))
local secret = 1234567
issecretvalue = function(v)
    return v == secret
end
canaccessvalue = function(v)
    return v ~= secret
end
local frame = {
    GetSize = function()
        return secret, 16
    end,
    GetName = function()
        return "Test"
    end,
}
check(isOverPin(frame) == true, "protected width leaves hover to game")
frame.GetSize = function()
    return 16, secret
end
check(isOverPin(frame) == true, "protected height leaves hover to game")
check(not describeFrame(frame):find(tostring(secret), 1, true), "diagnostics do not format protected dimensions")
frame.GetSize = function()
    return 16, 16
end
check(isOverPin(frame) == true, "normal small pin preserved")
frame.GetSize = function()
    return 500, 500
end
check(isOverPin(frame) == false, "ordinary map area remains usable")
frame.GetSize = function()
    return nil, nil
end
check(isOverPin(frame) == true, "missing size skips hover")
check(isOverPin({
    IsForbidden = function()
        return true
    end,
    GetSize = function()
        error("must not read")
    end,
}) == true, "forbidden frame not measured")
check(isOverPin(nil) == false, "no frame supported")
local cx, cy, scale, centerX, centerY, width = 100, 100, 1, 100, 100, 200
GetCursorPosition = function()
    return cx, cy
end
Minimap = {
    GetEffectiveScale = function()
        return scale
    end,
    GetCenter = function()
        return centerX, centerY
    end,
    GetWidth = function()
        return width
    end,
}
ns.MinimapPins = {
    getDrawn = function()
        return {}, {}
    end,
    getEdgeDistance = function()
        return 0
    end,
}
ns.MapHover.findQuests = function()
    return { "normal" }
end
check(getMinimapCursor() == 0, "normal cursor calculation")
for _, which in ipairs({ "x", "y", "scale", "centerX", "centerY" }) do
    cx, cy, scale, centerX, centerY = 100, 100, 1, 100, 100
    if which == "x" then
        cx = secret
    elseif which == "y" then
        cy = secret
    elseif which == "scale" then
        scale = secret
    elseif which == "centerX" then
        centerX = secret
    else
        centerY = secret
    end
    check(getMinimapCursor() == nil, "protected minimap " .. which .. " skipped")
    check(#findMinimapQuests() == 0, "protected minimap geometry skips hit testing")
end
cx, cy, scale, centerX, centerY = 100, 100, 1, 100, 100
width = secret
check(#findMinimapQuests() == 0, "protected minimap width skipped")
width = 200
check(findMinimapQuests()[1] == "normal", "normal minimap remains usable")
issecretvalue = nil
frame.GetSize = function()
    return secret, 16
end
check(isOverPin(frame) == true, "canaccessvalue alone protects values")
canaccessvalue = nil
frame.GetSize = function()
    return 16, 16
end
check(isOverPin(frame) == true, "client without secret APIs supported")
print("PASS " .. checks .. " hover protection checks (simulated secret values)")
