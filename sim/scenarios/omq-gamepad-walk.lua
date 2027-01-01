--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=12
-- The character walks by the left stick while OneMoreQuest's window has the controller, a quest opened from the map
-- included: there the game's own map cursor, out of sight, kept the stick, so the player stood still till the map was
-- closed. The stick is the map cursor's again with the pad.
moveTo(1413, 0.52, 0.30)
accept(844)
accept(870)
wait(1)
if not G.GamepadMainActionBarFrame then
    print("skipped: the game's own gamepad interface is not loaded (light mode)")
    return
end
local addon = require("addons").byName["onemorequest"].private
gamepadInterface(true)

---@return boolean hasWalked The left stick, pushed for a second, moved the character
local function canWalk()
    local function getPlace()
        local place = G.C_Map.GetPlayerMapPosition(1413, "player")
        return place.x, place.y
    end
    local x, y = getPlace()
    padStick("Movement", 0, 1, 1)
    wait(0.2)
    local newX, newY = getPlace()
    return math.abs(newX - x) + math.abs(newY - y) > 0.00001
end

key("M")
wait(1)
expect(canWalk(), "the quest list has the pad: the character walks")
for round = 1, 2 do
    pad("PADDLEFT")
    wait(0.3)
    expect(not canWalk(), "round " .. round .. ": the map has the pad: the stick moves its cursor, as the game has it")
    addon.Gamepad.takePadFromMap() -- (a quest's mark pressed: GamepadMap's showOpened)
    wait(0.3)
    expect(canWalk(), "round " .. round .. ": a quest opened from the map: the character walks")
    pad("PADDLEFT") -- (nothing to the left: the pad back to the map)
    wait(0.3)
    expect(not canWalk(), "round " .. round .. ": back on the map, the stick is its cursor's again")
    pad("PADDRIGHT")
    wait(0.3)
    expect(canWalk(), "round " .. round .. ": the quest list again: the character walks")
end
