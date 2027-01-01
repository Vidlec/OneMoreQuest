--@addons QuestieDB, ShortestPathForever, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=12
-- Shortest Path Forever's Nearby services: a page in the game's own quest panel. OneMoreQuest's window makes way while
-- it is open, and comes back by the Quests tab, the quests asked for, or the map opened again.
setProfile({ level = 12, race = "Orc", class = "WARRIOR" })
accept(844)
wait(1)
local addon = require("addons").byName["onemorequest"].private
local map, tabs = G.WorldMapFrame, G.ForeverCore.QuestLogTabs
local page = G.ShortestPathForeverServicesPanel
local function check(isPage, label)
    expect(map:IsShown(), label .. ": the map is open")
    expect(page:IsVisible() == isPage, label .. ": the services " .. (isPage and "show" or "are put away"))
    local window = addon.Log.getWindow()
    expect(window:IsVisible() == not isPage, label .. ": OneMoreQuest's window " .. (isPage and "makes way" or "shows"))
    expect(G.QuestMapFrame:IsVisible() == isPage, label .. ": the game's panel " .. (isPage and "open" or "closed"))
end
key("M")
wait(0.5)
check(false, "the map opened")
for round = 1, 2 do
    tabs.Select("services")
    wait(0.5)
    check(true, "round " .. round .. ", services opened")
    click(G.ForeverQuestLogQuestsTab)
    wait(0.5)
    check(false, "round " .. round .. ", the Quests tab")
end
tabs.Select("services")
wait(0.5)
addon.MapDock.open()
wait(0.5)
check(false, "the quest log asked for")
tabs.Select("services")
wait(0.5)
key("M")
wait(0.5)
expect(not map:IsShown(), "the map's key closes the map with the services open")
key("M")
wait(0.5)
check(false, "the map opened again")
tabs.Select("services")
wait(0.5)
check(true, "and the services again")
key("M")
wait(0.5)
-- The addon's own way in, with the map closed
G.SlashCmdList.SPFNEAR("")
wait(1)
check(true, "/spfnear with the map closed")
