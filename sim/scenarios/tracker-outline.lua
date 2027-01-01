--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=6
-- The tracker's Sharp outline asks the game for its Slug lettering; a client that refuses it gets the thin outline.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
accept(788)
wait(1)
local addon = require("addons").byName["onemorequest"].private
local Look = addon.TrackerLook
local font = Look.getFont("title")
local function getFlags(outline)
    addon.settings.trackerOutline = outline
    Look.apply()
    return (select(3, font:GetFont()))
end
expect(getFlags("slug") == "OUTLINE, SLUG", "Sharp: the game's Slug lettering (" .. tostring(getFlags("slug")) .. ")")
local methods = getmetatable(font).__index
local savedSetFont = methods.SetFont
methods.SetFont = function(self, file, size, flags)
    if flags:find("SLUG") then
        error("Invalid font flags")
    end
    return savedSetFont(self, file, size, flags)
end
getFlags("none")
expect(getFlags("slug") == "OUTLINE", "refused: the thin outline (" .. tostring(select(3, font:GetFont())) .. ")")
methods.SetFont = savedSetFont
getFlags("thin")
