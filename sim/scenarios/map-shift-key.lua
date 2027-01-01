--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=6
-- The quest log on the map's own key with a modifier (M the map, Shift-M the quest log), or the other way round: each
-- opens its own version. M alone was taken for the quest log's key, so the full-screen map always opened small.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
accept(788)
wait(2)
local addon = require("addons").byName["onemorequest"].private
local map = G.WorldMapFrame
local held = {}
G.IsKeyDown = function(name)
    return held[name] == true
end
G.IsShiftKeyDown = function()
    return held.SHIFT == true
end
local function press(isShifted)
    held.M, held.SHIFT = true, isShifted
    map:HandleUserActionToggleSelf() -- (what both keys run: Log.applyBinding)
    held.M, held.SHIFT = nil, nil
    wait(0.6)
end

local function checkKeys(isLogShifted, label)
    press(not isLogShifted)
    expect(map:IsShown() and map:IsMaximized(), label .. ": the map's key opens it full screen, as it was left")
    press(isLogShifted)
    expect(
        map:IsShown() and not map:IsMaximized() and addon.Log.isOpen(),
        label .. ": the quest log's key brings out the windowed map with the log"
    )
    press(not isLogShifted)
    expect(map:IsShown() and map:IsMaximized(), label .. ": the map's key, full screen again")
    press(not isLogShifted)
    expect(not map:IsShown(), label .. ": and closed")
end

local savedGetBindingKey = G.GetBindingKey
local keys = { TOGGLEWORLDMAP = "M", TOGGLEQUESTLOG = "SHIFT-M" }
G.GetBindingKey = function(command)
    if keys[command] then
        return keys[command]
    end
    return savedGetBindingKey(command)
end
press(false)
map:HandleUserActionMaximizeSelf() -- (the map's own maximize button)
wait(0.5)
press(false)
expect(not map:IsShown(), "closed, its size left at full screen")
checkKeys(true, "M and Shift-M")
keys.TOGGLEWORLDMAP, keys.TOGGLEQUESTLOG = "SHIFT-M", "M"
checkKeys(false, "Shift-M and M")
G.GetBindingKey = savedGetBindingKey
map:HandleUserActionMinimizeSelf() -- (the player's size back to windowed)
map:Hide()
