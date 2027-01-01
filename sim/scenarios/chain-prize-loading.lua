--@addons QuestieDB, OneMoreQuest
--@login race=Human,class=WARRIOR,level=30
-- A chain's reward whose items the game has not loaded yet (The Legend of Stalvan: one of three, at the end of 13
-- steps): each is on the page at once, by its name in the database, the game is asked for it, and its own name takes
-- over as the answer comes, with nothing else happening. Such items were left out, and never asked for.
setProfile({ level = 30, race = "Human", class = "WARRIOR" })
moveTo(1431, 0.72, 0.47)
local addon = require("addons").byName["onemorequest"].private
local FIRST_ID, LAST_ID = 66, 98
local ITEM_IDS = { 2589, 2592, 4306 } -- (any three items: which ones the quest gives is the game's to say)
local isLoaded, asked = {}, {}

G.GetNumQuestLogChoices = function(questId)
    return questId == LAST_ID and #ITEM_IDS or 0
end
G.GetQuestLogChoiceInfo = function(index, questId)
    local itemId = questId == LAST_ID and ITEM_IDS[index]
    if not itemId then
        return nil
    end
    return isLoaded[itemId] and ("Loaded " .. itemId) or nil, 134400, 1, 2, true, itemId
end
local savedGetItemInfo, savedRequest = G.C_Item.GetItemInfo, G.C_Item.RequestLoadItemDataByID
G.C_Item.GetItemInfo = function(itemId)
    for _, rewardId in ipairs(ITEM_IDS) do
        if itemId == rewardId and not isLoaded[itemId] then
            return nil
        end
    end
    return savedGetItemInfo(itemId)
end
G.C_Item.RequestLoadItemDataByID = function(itemId)
    asked[itemId] = (asked[itemId] or 0) + 1
    return savedRequest and savedRequest(itemId)
end

---@return boolean isShown A text that holds this is on the quest's page
local function isOnPage(wanted)
    for _, region in ipairs({ addon.LogState.detail.content:GetRegions() }) do
        local text = region.GetText and region:IsShown() and region:GetText()
        if text and text:find(wanted, 1, true) then
            return true
        end
    end
    return false
end

accept(FIRST_ID)
wait(1)
key("M")
wait(1)
addon.Log.selectQuest(FIRST_ID)
wait(1)
expect(isOnPage("At the end, The Legend of Stalvan: choose one"), "the reward at the end is told while it loads")
for _, itemId in ipairs(ITEM_IDS) do
    local name = addon.Database.getItemField(itemId, "name")
    expect(name and isOnPage(name), "item " .. itemId .. " by its name in the database (" .. tostring(name) .. ")")
    expect(asked[itemId] == 1, "the game is asked for it, once (" .. tostring(asked[itemId]) .. ")")
end
for _, itemId in ipairs(ITEM_IDS) do
    isLoaded[itemId] = true
    fire("GET_ITEM_INFO_RECEIVED", itemId, true)
end
wait(1.5)
for _, itemId in ipairs(ITEM_IDS) do
    expect(isOnPage("Loaded " .. itemId), "item " .. itemId .. " loaded: the game's own name")
end
