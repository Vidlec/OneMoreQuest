local _, ns = ...

-- A creature's tooltip (hovered in the world, on its nameplate, or on the target's portrait) says what it is
-- worth to your quests: for each quest in your log it counts for, the quest's name, then each unfinished
-- objective it helps with: an item it drops, with the count and the drop chance, or a kill, with the count.
-- The game's own tooltip names the quest and its counts too ("0/4 Jumbo Crawfish Shell"): where ours have something
-- to say of the creature, they stand in for the game's lines, which are left out as the game adds them, so nothing
-- is said twice. After them come the quests it takes back, gives, and those an item it drops would start (GiverTooltip,
-- StarterTooltip), under a setting of their own.
local UnitTooltip = {}
ns.UnitTooltip = UnitTooltip

local CREATURES, KILL_CREDITS = 1, 5 -- the quest database's objective lists: creatures, and kill credit groups
local TITLE_COLOR = { 1, 0.82, 0 }
local LINE_COLOR = { 0.9, 0.9, 0.9 }
local CHANCE_COLOR = { 0.55, 0.8, 1 }
local DONE_COLOR = { 0.5, 0.5, 0.5 }
-- The kinds of line the game's own tooltip says a creature's quests with (Enum.TooltipDataLineType)
local GAME_QUEST_LINES = { "QuestTitle", "QuestObjective", "QuestPlayer" }

---@return number? npcId The creature a unit GUID belongs to ("Creature-0-…-npcId-spawn"); nil for players, pets,
---objects, and a GUID the game keeps secret
function UnitTooltip.getNpcId(guid)
    if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then
        return nil
    end
    local kind, npcId = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" and kind ~= "Vehicle" then
        return nil
    end
    return tonumber(npcId)
end

---@return boolean isTarget The creature is one a kill objective asks for: itself, or one of its kill credit group
local function isKillTarget(questId, typeIndex, npcId)
    local objectives = ns.Database.getQuestField(questId, "objectives") or {}
    local creatures, killCredits = objectives[CREATURES] or {}, objectives[KILL_CREDITS] or {}
    local creature = creatures[typeIndex]
    if creature then
        return creature[1] == npcId
    end
    local killCredit = killCredits[typeIndex - #creatures]
    for _, creditNpcId in ipairs(killCredit and killCredit[1] or {}) do
        if creditNpcId == npcId then
            return true
        end
    end
    return false
end

---@class UnitTooltipQuest
---@field questId number
---@field title string "[12] Plainstrider Menace"
---@field lines { text: string, label: string, fulfilled: number, required: number, chance: number?, isDone: boolean, kind: string }[] What the creature gives towards it:

---@return boolean isTold Which quest a creature is for may be told (Spoilers' "creatures": always, after the first
---kill of one, or never; a hint lifts it)
local function isCreatureTold(questId, npcId)
    local choice = ns.Spoilers.get("creatures", questId)
    return choice == "always" or (choice == "killed" and ns.Spoilers.hasKilled(npcId))
end

---@return boolean isTold, boolean isChanceTold That a creature drops a quest's item may be told, and how often
---(Spoilers' "drops": with chances, names only, once it dropped it for the player, hidden)
local function isDropTold(questId, itemId, npcId)
    local choice = ns.Spoilers.get("drops", questId)
    if choice == "chances" then
        return true, true
    end
    return choice == "names" or (choice == "found" and ns.Spoilers.hasSeenDrop(itemId, npcId)), false
end

---@return string title A quest of the log's title with its level, "[12] Plainstrider Menace"
local function composeQuestTitle(quest, questId)
    local level = quest.level or ns.Database.getQuestField(questId, "questLevel")
    local title = quest.title
        or ns.QuestText.getTitle(questId, ns.Database.getQuestField(questId, "name") or ("Quest " .. questId))
    -- The database gives 0 for a level it does not know: then no level is shown
    local hasLevel = type(level) == "number" and level > 0
    return hasLevel and string.format("[%d] %s", level, title) or title
end

---@return table? line An item objective's line when the creature drops its item and that may be told
local function composeLootLine(questId, itemIndex, npcId, isSpoiling)
    local target = ns.Location.getObjectiveTarget(questId, "item", itemIndex)
    local itemId = target and target.itemId
    if not itemId then
        return nil
    end
    local chance = ns.Drops.getChance(itemId, npcId)
    local isDropShown, isChanceShown = true, true
    if isSpoiling then
        isDropShown, isChanceShown = isDropTold(questId, itemId, npcId)
    end
    -- (not every humanoid for a Healing Potion a vendor sells: Drops.isHuntedFrom)
    if not (isDropShown and ns.Drops.isHuntedFrom(itemId, npcId)) then
        return nil
    end
    return { chance = isChanceShown and chance or nil, kind = "loot" }
end

---@return table[] lines What a creature gives towards one quest of the log: its items to loot and kills
local function composeQuestLines(quest, questId, npcId, isSpoiling)
    local lines, typeIndexes = {}, {}
    local isTold = not isSpoiling or isCreatureTold(questId, npcId)
    for index, objective in ipairs(isTold and quest and not quest.isComplete and quest.objectives or {}) do
        typeIndexes[objective.type] = (typeIndexes[objective.type] or 0) + 1
        local line
        if objective.type == "item" then
            line = composeLootLine(questId, typeIndexes.item, npcId, isSpoiling)
        elseif objective.type == "monster" and isKillTarget(questId, typeIndexes.monster, npcId) then
            line = { kind = "kill" }
        end
        if line then
            -- (the count first, as the game's own tooltip and the tracker write it: "0/4 Jumbo Crawfish Shell")
            local count = (objective.required or 0) > 1
                    and string.format("%d/%d ", objective.fulfilled or 0, objective.required)
                or ""
            line.label = objective.shownLabel or objective.label
            line.text = count .. line.label
            line.objectiveIndex = index
            line.fulfilled, line.required = objective.fulfilled or 0, objective.required or 0
            line.isDone = objective.isFinished == true
            lines[#lines + 1] = line
        end
    end
    return lines
end

---@return boolean hasOpen A line is of an objective still to do
local function hasOpenLine(lines)
    for _, line in ipairs(lines) do
        if not line.isDone then
            return true
        end
    end
    return false
end

---What a creature is worth to the quests in the log: only what the player's spoiler choices let be told (in Guide,
---everything, nothing asked).
---@return UnitTooltipQuest[] quests In the log's order; empty when it counts for none
function UnitTooltip.compose(npcId)
    local quests = {}
    if not npcId then
        return quests
    end
    local isSpoiling = ns.Spoilers.isActive()
    for _, questId in ipairs(ns.QuestState.getLogQuestIds()) do
        local quest = ns.QuestState.getQuest(questId)
        local lines = composeQuestLines(quest, questId, npcId, isSpoiling)
        -- Only quests it still helps with: a finished objective is shown only beside one that is not
        if hasOpenLine(lines) then
            quests[#quests + 1] = { questId = questId, title = composeQuestTitle(quest, questId), lines = lines }
        end
    end
    return quests
end

---@return table[] members The party members on a quest, with their counts (Party.getProgress); none when solo
local function getQuestMembers(questId)
    if not (IsInGroup and IsInGroup()) then
        return {}
    end
    local quest = ns.QuestState.getQuest(questId)
    local members = {}
    for _, member in ipairs(ns.Party.getProgress(questId, quest and quest.objectives or {})) do
        if member.isOnQuest then
            members[#members + 1] = member
        end
    end
    return members
end

---A quest's lines with party members on it, person by person as the game's own tooltip lists a party (ours stand in
---for its lines): your name and your counts of what the creature gives, then each member's name in their class's
---colour and their counts of the same. No drop chances: they are yours alone, and the solo lines tell them. A count
---nobody told reads "?", as in the tracker: the game's own rows for the quest are left out, so a member without a
---line would be missing from the tooltip.
local function addPartyBlocks(tooltip, quest, members)
    ns.Party.addOwnName(tooltip)
    for _, line in ipairs(quest.lines) do
        local count = { fulfilled = line.fulfilled, required = line.required, isDone = line.isDone }
        ns.Party.addCountLine(tooltip, line.label, count)
    end
    for _, member in ipairs(members) do
        tooltip:AddLine(member.name, ns.Party.getClassColor(member.classFile))
        for _, line in ipairs(quest.lines) do
            ns.Party.addCountLine(tooltip, line.label, member.counts and member.counts[line.objectiveIndex])
        end
    end
end

local function addObjectiveLine(tooltip, line)
    local color = line.isDone and DONE_COLOR or LINE_COLOR
    if line.chance then
        tooltip:AddDoubleLine(
            "  " .. line.text,
            ns.Drops.formatChance(line.chance),
            color[1],
            color[2],
            color[3],
            CHANCE_COLOR[1],
            CHANCE_COLOR[2],
            CHANCE_COLOR[3]
        )
    else
        tooltip:AddLine("  " .. line.text, color[1], color[2], color[3])
    end
end

---Adds the lines for a creature to a tooltip.
function UnitTooltip.addLines(tooltip, npcId)
    local quests = UnitTooltip.compose(npcId)
    if #quests == 0 then
        return false
    end
    tooltip:AddLine(" ")
    for _, quest in ipairs(quests) do
        ns.QuestTooltip.addTitle(tooltip, quest.title, quest.questId, TITLE_COLOR)
        local members = getQuestMembers(quest.questId)
        if #members > 0 then
            addPartyBlocks(tooltip, quest, members)
        else
            for _, line in ipairs(quest.lines) do
                addObjectiveLine(tooltip, line)
            end
        end
    end
    tooltip:Show() -- to fit the new lines
    return true
end

-- An item's tooltip (in the bags, the bank, a link) says the same for the quests that ask for it: each quest's title
-- with its level and experience, then how many of it it wants and how many are still to get. Which quests ask for
-- which item is worked out once from the log (itemQuests) and again only after it changes, so a hover is one lookup.
local itemQuests -- [itemId] = { { questId, objectiveIndex } }; nil: worked out at the next hover
local LEFT_COLOR = { 1, 0.6, 0.48 }

local function buildItemQuests()
    itemQuests = {}
    for _, questId in ipairs(ns.QuestState.getLogQuestIds()) do
        local quest = ns.QuestState.getQuest(questId)
        local itemIndex = 0
        for index, objective in ipairs(quest and quest.objectives or {}) do
            if objective.type == "item" then
                itemIndex = itemIndex + 1
                local target = ns.Location.getObjectiveTarget(questId, "item", itemIndex)
                local itemId = target and target.itemId
                if itemId then
                    local list = itemQuests[itemId] or {}
                    itemQuests[itemId] = list
                    list[#list + 1] = { questId = questId, objectiveIndex = index }
                end
            end
        end
    end
end

---Adds the quests an item is for to its tooltip.
---@return boolean isAdded It is for one at least
function UnitTooltip.addItemLines(tooltip, itemId)
    if not itemQuests then
        buildItemQuests()
    end
    local uses = itemQuests[itemId]
    if not uses then
        return false
    end
    tooltip:AddLine(" ")
    for _, use in ipairs(uses) do
        local quest = ns.QuestState.getQuest(use.questId)
        local objective = quest and quest.objectives and quest.objectives[use.objectiveIndex]
        if objective then
            ns.QuestTooltip.addTitle(tooltip, composeQuestTitle(quest, use.questId), use.questId, TITLE_COLOR)
            local fulfilled, required = objective.fulfilled or 0, objective.required or 1
            local count = string.format("%d/%d", math.min(fulfilled, required), required)
            if objective.isFinished then
                tooltip:AddDoubleLine(
                    "  " .. (objective.shownLabel or objective.label),
                    count,
                    DONE_COLOR[1],
                    DONE_COLOR[2],
                    DONE_COLOR[3],
                    DONE_COLOR[1],
                    DONE_COLOR[2],
                    DONE_COLOR[3]
                )
            else
                tooltip:AddDoubleLine(
                    "  " .. count .. " " .. (objective.shownLabel or objective.label),
                    ns.Lp(math.max(required - fulfilled, 0), "%d left", "%d left"),
                    LINE_COLOR[1],
                    LINE_COLOR[2],
                    LINE_COLOR[3],
                    LEFT_COLOR[1],
                    LEFT_COLOR[2],
                    LEFT_COLOR[3]
                )
            end
        end
    end
    tooltip:Show() -- to fit the new lines
    return true
end

local addedTo = {} -- [tooltip] = the creature whose lines it shows, until the game clears it
local itemAddedTo = {} -- [tooltip] = the item whose lines it shows, until the game clears it

---@return boolean isShowing Questie runs with its own quest lines on creatures' tooltips: ours would repeat them
local function isQuestieShowingTooltips()
    local isLoaded = ns.isAddOnLoaded("Questie")
    if not isLoaded then
        return false
    end
    local isRead, isEnabled = pcall(function()
        return Questie.db.profile.enableTooltips
    end)
    return not isRead or isEnabled ~= false -- when its setting cannot be read, it is taken to be on
end
UnitTooltip.isQuestieShowingTooltips = isQuestieShowingTooltips

---@return boolean isOurs The game's tooltip, and Questie not adding its own quest lines (which already name
---objectives and the quests a drop starts)
local function isTooltipForUs(tooltip)
    return tooltip == GameTooltip and not isQuestieShowingTooltips()
end

---@return boolean isShown Our objective lines (drops and kills) go on the tooltip
local function isObjectivesShown(tooltip)
    return ns.settings.shouldShowUnitQuests and isTooltipForUs(tooltip)
end

---@return boolean isShown Our lines for quests a dropped item starts go on the tooltip
local function isStartersShown(tooltip)
    return ns.settings.shouldShowStarterQuests and isTooltipForUs(tooltip)
end

---@return number? npcId The creature a tooltip is of: by the data the game fills it from, else by its unit
local function getTooltipNpcId(tooltip, data)
    local guid = data and data.guid
    if not guid and tooltip.GetUnit then
        local _, unit = tooltip:GetUnit()
        if unit and not (issecretvalue and issecretvalue(unit)) and UnitGUID then
            guid = UnitGUID(unit)
        end
    end
    return UnitTooltip.getNpcId(guid)
end

-- The game's own quest lines on a creature's tooltip: left out where ours stand in for them, quest by quest. The game
-- gives a quest's title row, then the player's objectives, then each party member's row and theirs: every line
-- follows its title's fate. A quest ours say nothing of (one only a party member has, one the spoiler choices hold
-- back, one the database does not tie to the creature) keeps the game's lines.
local gameLinesOf = {} -- [tooltip] = the creature its game's quest lines were decided for, until the game clears it
local ourQuestsOf = {} -- [tooltip] = { [questId] = true }: the quests our lines cover on it
local isQuestLeftOut = {} -- [tooltip] = the lines of the quest whose title came last are left out

---@return table questIds { [questId] = true } for the quests our lines say something of on a creature
local function composeQuestSet(npcId)
    local questIds = {}
    for _, quest in ipairs(UnitTooltip.compose(npcId)) do
        questIds[quest.questId] = true
    end
    return questIds
end

---@return boolean isTitle The line is a quest's title row: the rows after it are that quest's
---@return number? questId The quest it names, when the game gives it openly
local function readTitle(lineData)
    local lineTypes = Enum.TooltipDataLineType
    if type(lineData) ~= "table" or not lineTypes or (issecretvalue and issecretvalue(lineData.type)) then
        return false, nil
    end
    if lineData.type ~= lineTypes.QuestTitle then
        return false, nil
    end
    local questId = lineData.id
    if (issecretvalue and issecretvalue(questId)) or type(questId) ~= "number" then
        return true, nil
    end
    return true, questId
end

---The game is about to add one of its quest lines (the quest's name, an objective's count, a party member's).
---@return boolean isLeftOut The line is not added: ours say it
local function leaveOutGameLine(tooltip, lineData)
    if not isObjectivesShown(tooltip) then
        return false
    end
    local info = tooltip.processingInfo
    local data = type(info) == "table" and info.tooltipData or nil
    if type(data) ~= "table" or data.type ~= Enum.TooltipDataType.Unit then
        return false -- (a quest's own tooltip, an item's: theirs to say)
    end
    local npcId = getTooltipNpcId(tooltip, data)
    if not npcId then
        return false
    end
    local isNewTooltip = gameLinesOf[tooltip] ~= npcId
    if isNewTooltip then
        gameLinesOf[tooltip] = npcId
        ourQuestsOf[tooltip] = composeQuestSet(npcId)
    end
    local isTitle, questId = readTitle(lineData)
    if questId then
        isQuestLeftOut[tooltip] = ourQuestsOf[tooltip][questId] == true
    elseif isNewTooltip or isTitle then
        -- A quest the game does not name openly (before any title, or a title without its quest): all or nothing,
        -- by whether ours cover any quest. Never the quest before's answer, which is of another quest
        isQuestLeftOut[tooltip] = next(ourQuestsOf[tooltip]) ~= nil
    end
    return isQuestLeftOut[tooltip] == true
end
UnitTooltip.leaveOutGameLine = leaveOutGameLine

local function handleUnitTooltip(tooltip, data)
    local isObjectives, isStarters = isObjectivesShown(tooltip), isStartersShown(tooltip)
    if not (isObjectives or isStarters) then
        return
    end
    local npcId = getTooltipNpcId(tooltip, data)
    -- The game can run the post-call again for the same tooltip without clearing it: the lines go in once
    if not npcId or addedTo[tooltip] == npcId then
        return
    end
    local isAdded = isObjectives and UnitTooltip.addLines(tooltip, npcId)
    local isStartAdded = isStarters and ns.StarterTooltip.addCreatureLines(tooltip, npcId)
    if isAdded or isStartAdded then
        addedTo[tooltip] = npcId
    end
end

local function handleItemTooltip(tooltip, data)
    local isObjectives, isStarters = isObjectivesShown(tooltip), isStartersShown(tooltip)
    if not (isObjectives or isStarters) then
        return
    end
    local itemId = data and data.id
    if not itemId and tooltip.GetItem then
        local _, link = tooltip:GetItem()
        itemId = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    if type(itemId) ~= "number" or (issecretvalue and issecretvalue(itemId)) or itemAddedTo[tooltip] == itemId then
        return
    end
    local isAdded = isObjectives and UnitTooltip.addItemLines(tooltip, itemId)
    local isStartAdded = isStarters and ns.StarterTooltip.addItemLines(tooltip, itemId)
    if isAdded or isStartAdded then
        itemAddedTo[tooltip] = itemId
    end
end

---Hooks creature and item tooltips: the game's tooltip data post-calls, or, on an older client, the tooltip's own
---OnTooltipSetUnit and OnTooltipSetItem.
function UnitTooltip.create()
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipCleared", function(tooltip)
            addedTo[tooltip], itemAddedTo[tooltip] = nil, nil
            gameLinesOf[tooltip], ourQuestsOf[tooltip], isQuestLeftOut[tooltip] = nil, nil, nil
        end)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, handleUnitTooltip)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, handleItemTooltip)
        local lineTypes = Enum.TooltipDataLineType
        for _, name in ipairs(TooltipDataProcessor.AddLinePreCall and lineTypes and GAME_QUEST_LINES or {}) do
            if lineTypes[name] then
                TooltipDataProcessor.AddLinePreCall(lineTypes[name], leaveOutGameLine)
            end
        end
    elseif GameTooltip and GameTooltip.HasScript then
        if GameTooltip:HasScript("OnTooltipSetUnit") then
            GameTooltip:HookScript("OnTooltipSetUnit", function(tooltip)
                handleUnitTooltip(tooltip)
            end)
        end
        if GameTooltip:HasScript("OnTooltipSetItem") then
            GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
                handleItemTooltip(tooltip)
            end)
        end
    end
end

ns.registerModule({
    name = "UnitTooltip",
    create = UnitTooltip.create,
    -- The log changed (a redraw of everything): which quests ask for which item is worked out again at the next hover
    invalidate = function()
        itemQuests = nil
    end,
})
