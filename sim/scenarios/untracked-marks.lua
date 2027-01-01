--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=6
-- "Mark untracked quests too" (Settings, Map and minimap): a quest of the log that is not tracked has its mark on the
-- map and the minimap, and no area or spawn, which stay with the tracked ones; off, it has nothing there.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68)
local addon = require("addons").byName["onemorequest"].private
local QUEST_ID, TRACKED_ID = 788, 790 -- Cutting Teeth, Sarkoth
accept(QUEST_ID)
accept(TRACKED_ID)
wait(2)
-- A quest just taken is in focus, and the one in focus shows in full whatever is tracked
addon.Focus.set(TRACKED_ID)
G.C_QuestLog.RemoveQuestWatch(QUEST_ID)
addon.QuestState.forgetWatches()
key("M")
wait(1.5)
addon.Log.selectQuest(TRACKED_ID)
wait(1)

---@return table[] marks The quest's marks on the world map
---@return number features Its areas and spawns in the kept drawing
---@return number minimapMarks, number minimapExtras Its marks on the minimap; its spawns and areas there
local function read(questId)
    local marks, features, minimapMarks, minimapExtras = {}, 0, 0, 0
    for _, mark in ipairs(addon.MapMarks.compose(1411)) do
        if mark.questId == questId and mark.kind == "objective" then
            marks[#marks + 1] = mark
        end
    end
    for _, feature in ipairs(addon.MapMarks.composeFeatures()) do
        features = features + (feature.questId == questId and 1 or 0)
    end
    local places, spots, areas = addon.MinimapPins.compose(300)
    for _, place in ipairs(places) do
        minimapMarks = minimapMarks + (place.data.questId == questId and 1 or 0)
    end
    for _, list in ipairs({ spots, areas }) do
        for _, shown in ipairs(list) do
            minimapExtras = minimapExtras + ((shown.questId or shown.data and shown.data.questId) == questId and 1 or 0)
        end
    end
    return marks, features, minimapMarks, minimapExtras
end

---@return boolean isDrawn The quest's mark is among those drawn on the open map
local function isDrawn(questId)
    for _, drawnId in ipairs(addon.MapMarks.getDrawnQuestIds()) do
        if drawnId == questId then
            return true
        end
    end
    return false
end

expect(not addon.QuestState.isWatched(QUEST_ID), "the quest is not tracked")
expect(#read(QUEST_ID) == 0 and not isDrawn(QUEST_ID), "off: an untracked quest has no mark")
local trackedMarks, trackedFeatures = read(TRACKED_ID)

addon.settings.shouldMarkUntrackedQuests = true
addon.SettingsPage.apply()
wait(1)
local marks, features, minimapMarks, minimapExtras = read(QUEST_ID)
expect(#marks == 1 and isDrawn(QUEST_ID), "on: one mark on the map (" .. #marks .. ")")
expect(marks[1] and not marks[1].fadedPoints and not marks[1].areas, "without spawns or areas of its own")
expect(features == 0, "nor in the kept drawing")
expect(minimapMarks >= 1, "its mark on the minimap (" .. minimapMarks .. ")")
expect(minimapExtras == 0, "without spawns or areas there (" .. minimapExtras .. ")")
local trackedNow, featuresNow = read(TRACKED_ID)
expect(#trackedNow == #trackedMarks and featuresNow == trackedFeatures, "the tracked quest is as it was")

-- Selected, it shows in full and once, as any quest in focus
addon.Log.selectQuest(QUEST_ID)
wait(1)
local _, selectedFeatures = read(QUEST_ID)
expect(selectedFeatures == 1, "selected: its spawns and areas show (" .. selectedFeatures .. ")")
addon.Log.selectQuest(TRACKED_ID)
wait(1)

addon.settings.logQuestMarks = "game"
addon.SettingsPage.apply()
wait(1)
expect(#read(QUEST_ID) == 0, "left to the game's markers: none of ours")
addon.settings.logQuestMarks = "ours"
addon.settings.shouldMarkUntrackedQuests = false
addon.SettingsPage.apply()
wait(1)
expect(#read(QUEST_ID) == 0 and not isDrawn(QUEST_ID), "off again: gone")
