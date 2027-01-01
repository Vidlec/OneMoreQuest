--@addons QuestieDB, OneMoreQuest
--@login race=Tauren,class=WARRIOR,level=48
-- "Chain rewards at the top" (Settings, Quest window): what the rest of a chain gives stands at the top of the quest's
-- page, over what the quest asks, and not a second time over the chain's steps; off, over the steps alone. The same
-- on the page of a quest to pick up.
setProfile({ level = 48, race = "Tauren", class = "WARRIOR" })
moveTo(1412, 0.4, 0.5)
local addon = require("addons").byName["onemorequest"].private
local QUEST_ID = 2965 -- Portents of Uldum: a step of a chain, more to come after it
local page = addon.LogState

---@return number? y How far down the page a text that begins so stands, nil when it is not there
---@return number count How many such texts there are
local function findText(start)
    local top, count = nil, 0
    for _, region in ipairs({ page.detail.content:GetRegions() }) do
        local text = region.GetText and region:IsShown() and region:GetText()
        if text and text:find(start, 1, true) == 1 then
            local _, _, _, _, y = region:GetPoint(1)
            top, count = math.min(top or math.huge, -y), count + 1
        end
    end
    return top, count
end

local function switch(isOn)
    addon.settings.shouldShowChainPrizeFirst = isOn
    addon.SettingsPage.apply()
    addon.Log.refresh()
    wait(0.5)
end

local function check(name, heading)
    switch(false)
    local prize, count = findText("Left in the chain:")
    local asks = findText(heading)
    expect(prize and asks and count == 1 and prize > asks, name .. ", off: the chain's rewards are down by its steps")
    switch(true)
    prize, count = findText("Left in the chain:")
    asks = findText(heading)
    expect(count == 1, name .. ", on: they are there once (" .. count .. ")")
    expect(prize and asks and prize < asks, name .. ', on: at the top, over "' .. heading .. '"')
    switch(false)
end

key("M")
wait(1)
addon.Log.showQuestAnywhere(QUEST_ID)
wait(1)
check("a quest to pick up", "How to start")
accept(QUEST_ID)
wait(1)
addon.Log.selectQuest(QUEST_ID)
wait(1)
check("a quest in the log", "What it asks")
