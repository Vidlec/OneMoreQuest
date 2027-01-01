local _, ns = ...

-- Shortest Path Forever: its "Nearby services" is a page in the game's own quest panel beside the map, opened from the
-- map's or the minimap's tracking menu or by /spfnear, with a tab at the panel's side. OneMoreQuest keeps that panel
-- closed for its own window, so the page opened where nobody could see it. Now the window makes way while such a page
-- is open. The tabs are ForeverCore's (ForeverCore.QuestLogTabs: Select, ShowQuests, Selected), a library the addon
-- carries and shares with its author's other addons, so a page of theirs is shown the same way. They are only listened
-- to: nothing is changed in them.
local hookedTabs -- the library's tabs listened to
local isQuestsTabHooked = false

---@return table? tabs The library's tabs in the game's quest panel
local function getTabs()
    local core = rawget(_G, "ForeverCore")
    local tabs = type(core) == "table" and core.QuestLogTabs
    local isKnown = type(tabs) == "table"
        and type(tabs.Select) == "function"
        and type(tabs.ShowQuests) == "function"
        and type(tabs.Selected) == "function"
    return isKnown and tabs or nil
end

---The window makes way while a page is open, and comes back once the quests are chosen. The library first finishes
---what it is doing (the next frame).
local function queueLook()
    C_Timer.After(0, function()
        local tabs = getTabs()
        ns.MapDock.lendPanel(tabs ~= nil and tabs.Selected() ~= nil)
    end)
end

local function hookTabs()
    local tabs = getTabs()
    if not tabs or not hooksecurefunc or not C_Timer then
        return
    end
    if hookedTabs ~= tabs then
        hookedTabs = tabs
        hooksecurefunc(tabs, "Select", queueLook)
        hooksecurefunc(tabs, "ShowQuests", queueLook)
    end
    -- (the library's own Quests tab holds ShowQuests itself, so a click on it does not pass the hook)
    local questsTab = rawget(_G, "ForeverQuestLogQuestsTab")
    if not isQuestsTabHooked and type(questsTab) == "table" and questsTab.HookScript then
        isQuestsTabHooked = true
        questsTab:HookScript("OnMouseUp", queueLook)
    end
end

ns.Integrations.register({
    id = "ShortestPathForever",
    label = "Shortest Path Forever",
    addon = "ShortestPathForever",
    about = "Its Nearby services open beside the map, in place of OneMoreQuest's window.",
    detect = function()
        return getTabs() ~= nil
    end,
    providers = {
        moments = {
            onLoginSettled = hookTabs,
            onDockChanged = hookTabs,
        },
    },
})
