local _, ns = ...

-- The quest log window: the Dungeons tab. Every dungeon (and raid) with quests for the player, by level, from every
-- quest provider (QuestieDB, the DungeonJournal addon, what was learned by playing). Selecting one opens its page
-- (Log/DungeonPage.lua: its runs, the party, what is left to win). A quest of it, clicked on that page, opens its own
-- page to pick it up; one already in the log opens on My quests.
local Log = ns.Log
local Style, State, Actions = ns.LogStyle, ns.LogState, ns.LogActions
local List, QuestPage, DungeonsTab, DungeonPage = ns.LogList, ns.LogQuestPage, ns.LogDungeonsTab, ns.LogDungeonPage
local drawAvailableQuest = QuestPage.drawAvailableQuest
local selectedQuestIds = State.selectedQuestIds
local COLORS, DOT = Style.COLORS, Style.DOT
local TAB_DUNGEONS = Style.TAB_DUNGEONS

local ROWS_SECONDS = 2 -- the list of dungeons is worked out again at most this often
local SECTIONS = {
    { key = "inLog", title = "In your log" },
    { key = "pickUp", title = "Pick up before you go" },
    { key = "foundInside", title = "Found inside" },
    { key = "behindLeadIn", title = "Behind a lead-in" },
    { key = "notYet", title = "Not yet" },
}

local cachedRows, cachedAt, cachedFor -- (cachedFor: Availability's change key they were worked out at)
-- What the Spoilers choice lets the tab name, asked once a drawing: which quests to pick up (List.getPickupChoice), and
-- whether quests still to come in a story are kept back (Availability.isLaterHidden)
local Told = { pickup = "all", isStoryHidden = false }

---@return table[] rows Each dungeon with quests for the player: { dungeon, run, minLevel, maxLevel, inLog, toPickUp, total }
local function getRows()
    local now = GetTime and GetTime() or 0
    -- (a few seconds, and only while who can pick up what stands: a quest taken or handed in redraws it at once)
    local changeKey = ns.Availability.getChangeKey and ns.Availability.getChangeKey()
    if cachedRows and cachedAt and now - cachedAt < ROWS_SECONDS and cachedFor == changeKey then
        return cachedRows
    end
    cachedFor = changeKey
    local rows = {}
    -- With the DungeonJournal addon, its dungeons alone: the ones it has a page for, their quests its own lists
    local isJournalOnly = ns.DungeonJournal ~= nil and ns.DungeonJournal.isOn()
    for _, dungeonId in ipairs(ns.Availability.getDungeonIds()) do
        local dungeon = ns.Database.getDungeon(dungeonId)
        if dungeon and dungeon.areaId == dungeonId and (dungeon.hasListedQuests or not isJournalOnly) then
            local run = ns.Availability.getDungeonRun(dungeonId)
            local total = 0
            for _, section in ipairs(SECTIONS) do
                total = total + #run[section.key]
            end
            -- Done ones too: a dungeon with nothing left for the player is listed as done
            local doneCount = ns.Availability.getZoneSummary(dungeonId).done
            if total > 0 or doneCount > 0 then
                local minLevel, maxLevel = ns.Availability.getZoneLevels(dungeonId)
                rows[#rows + 1] = {
                    dungeon = dungeon,
                    run = run,
                    minLevel = minLevel,
                    maxLevel = maxLevel,
                    total = total,
                    inLog = #run.inLog,
                    toPickUp = #run.pickUp + #run.foundInside,
                    doneCount = doneCount,
                    isDone = total == 0,
                    -- The row's bar: its quests done, in the log, to pick up, for later
                    counts = {
                        done = doneCount,
                        inLog = #run.inLog,
                        pickUp = #run.pickUp + #run.foundInside,
                        later = #run.behindLeadIn + #run.notYet,
                    },
                }
            end
        end
    end
    -- By level, the lowest first; a dungeon with no level known at the end
    table.sort(rows, function(first, second)
        local firstLevel, secondLevel = first.minLevel or 999, second.minLevel or 999
        if firstLevel ~= secondLevel then
            return firstLevel < secondLevel
        end
        return first.dungeon.name < second.dungeon.name
    end)
    cachedRows, cachedAt = rows, now
    return rows
end

---Forgets the worked-out list (the quests changed).
function DungeonsTab.invalidate()
    cachedRows = nil
end

---What a dungeon's card says under its name: its levels and where its way in is.
local function composeRowText(row)
    local parts = { DungeonPage.composeLevels(row) }
    local place = DungeonPage.getEntrancePlace(row.dungeon)
    parts[#parts + 1] = place and ns.Database.getZoneName(place.mapZoneId) or nil
    return table.concat(parts, DOT)
end

---@return string? text What is left of a dungeon's quests: in the log, to pick up, for later; nil when none is
local function composeStateText(row)
    local parts = {}
    if row.inLog > 0 then
        parts[#parts + 1] = ns.Lp(row.inLog, "%d in your log", "%d in your log")
    end
    if ns.Spoilers.isEveryPickupNamed(Told.pickup) then -- (a count of quests the choice does not all name would tell)
        if row.toPickUp > 0 then
            parts[#parts + 1] = ns.Lp(row.toPickUp, "%d to pick up", "%d to pick up")
        end
        if row.counts.later > 0 then
            parts[#parts + 1] = ns.Lp(row.counts.later, "%d for later", "%d for later")
        end
    end
    return #parts > 0 and table.concat(parts, DOT) or nil
end

---Opens a dungeon's page, or closes it again when it was open. With the quest details on a page of their own the
---page takes the list's place, as a quest's does, and a click on the open dungeon opens its page again.
local function selectDungeon(rowId)
    local dungeonId = -rowId
    local isOpen = State.selectedDungeonId == dungeonId and selectedQuestIds[TAB_DUNGEONS] == rowId
    if isOpen and not State.isNarrow then
        State.selectedDungeonId, selectedQuestIds[TAB_DUNGEONS] = nil, nil
    else
        State.selectedDungeonId, selectedQuestIds[TAB_DUNGEONS] = dungeonId, rowId
        Log.spreadOpenedPage()
        local dungeon = ns.Database.getDungeon(dungeonId)
        local place = dungeon and DungeonPage.getEntrancePlace(dungeon)
        if place then
            -- The map turns to the zone of its way in, where its gate is marked
            State.isMapFollowPaused = true
            ns.MapDock.showZoneMap(place.mapZoneId)
            State.isMapFollowPaused = false
        end
    end
    State.view = "quests"
    Log.refresh()
    ns.MapPins.queueRefresh()
end

---@return table[] rows The dungeons the tab lists: with the Spoilers choice, only those it lets be named (entered, or
---with quests of the player's own, or all)
local function getShownRows(rows)
    if not ns.Spoilers.isActive() then
        return rows
    end
    local shownRows = {}
    for _, row in ipairs(rows) do
        if List.isDungeonShown(row.dungeon.areaId, row.inLog > 0 or row.doneCount > 0) then
            shownRows[#shownRows + 1] = row
        end
    end
    return shownRows
end

---@return table? quest The open dungeon's quest whose page is asked for (from its page's tree), as its run has it:
---one to pick up, found inside, behind a lead-in or not yet (one in the log opens on My quests instead)
local function findRunQuest(row, questId)
    local run = List.keepRunToPickUp(row.run, Told.pickup)
    for _, key in ipairs({ "pickUp", "foundInside", "behindLeadIn", "notYet" }) do
        for _, quest in ipairs(run[key]) do
            if quest.questId == questId then
                return quest
            end
        end
    end
    return nil
end

---The list: a line for each dungeon, under the level band it is in. Its quests are on its page, not under its line.
---@return number y Below the list
---@return table? selectedRow The dungeon whose page is shown
---@return table? selectedQuest The quest of it whose page is shown instead
-- The level bands the list is split into, by how a dungeon's levels stand to the player's
local LEVEL_BANDS = {
    below = "Below your level",
    at = "At your level",
    above = "Above your level",
    unknown = "Level not known yet",
}

---@return string band Where a dungeon's levels stand to the player's: "below" (all of it), "at", "above" (more than
---two levels up), or "unknown"
local function getLevelBand(row, playerLevel)
    if not row.minLevel or playerLevel == 0 then
        return "unknown"
    elseif (row.maxLevel or row.minLevel) < playerLevel then
        return "below"
    elseif row.minLevel > playerLevel + 2 then
        return "above"
    end
    return "at"
end

local BAND_ORDER = { "below", "at", "above", "unknown" }

---@return table[] rows The rows by level band, below the player's first; by level within each (as they came)
local function sortByBand(rows, playerLevel)
    local byBand = {}
    for _, row in ipairs(rows) do
        local band = getLevelBand(row, playerLevel)
        byBand[band] = byBand[band] or {}
        table.insert(byBand[band], row)
        row.levelBand = band
    end
    local sorted = {}
    for _, band in ipairs(BAND_ORDER) do
        for _, row in ipairs(byBand[band] or {}) do
            sorted[#sorted + 1] = row
        end
    end
    return sorted
end

local function addDungeonRows(rows)
    local selectedId = selectedQuestIds[TAB_DUNGEONS]
    local selectedRow, selectedQuest
    local y = 2
    local playerLevel, shownBand = UnitLevel and UnitLevel("player") or 0, nil
    for _, row in ipairs(sortByBand(rows, playerLevel)) do
        local dungeonId = row.dungeon.areaId
        local band = row.levelBand
        if band ~= shownBand then
            shownBand = band
            y = List.addDungeonBandHeading(y, ns.L(LEVEL_BANDS[band]))
        end
        local total = row.doneCount + row.total
        y = List.addDungeonRow(y, {
            name = row.dungeon.name,
            art = ns.DungeonJournal and ns.DungeonJournal.getArt(row.dungeon.name) or nil,
            levelText = composeRowText(row),
            stateText = composeStateText(row),
            countText = total > 0 and ns.L("%d of %d", row.doneCount, total) or nil,
            counts = row.counts,
            isSelected = selectedId == -dungeonId or State.selectedDungeonId == dungeonId,
            isDone = row.isDone,
            handleClick = selectDungeon,
            data = -dungeonId,
        })
        if State.selectedDungeonId == dungeonId then
            selectedRow = selectedId == -dungeonId and row or selectedRow
            selectedQuest = selectedId and selectedId > 0 and findRunQuest(row, selectedId) or selectedQuest
        end
    end
    return y, selectedRow, selectedQuest
end

local NEXT_DUNGEON_COUNT = 2 -- the dungeons a finished one's page offers to go to next

---@return table[] nextDungeons For a finished dungeon's page: the dungeons at the player's level with quests to pick
---up or in the log, as the list orders them, each to open with a click
local function composeNextDungeons(rows, finishedRow)
    local nextDungeons = {}
    for _, row in ipairs(rows) do
        local isOpen = row.levelBand == "at" and not row.isDone and (row.toPickUp > 0 or row.inLog > 0)
        if isOpen and row ~= finishedRow and #nextDungeons < NEXT_DUNGEON_COUNT then
            local parts = { composeRowText(row) }
            parts[#parts + 1] = row.toPickUp > 0 and ns.Lp(row.toPickUp, "%d to pick up", "%d to pick up") or nil
            nextDungeons[#nextDungeons + 1] = {
                name = row.dungeon.name,
                art = ns.DungeonJournal and ns.DungeonJournal.getArt(row.dungeon.name) or nil,
                text = table.concat(parts, DOT),
                handleClick = selectDungeon,
                data = -row.dungeon.areaId,
            }
        end
    end
    return nextDungeons
end

-- What the page beside the list shows, read by its drawing functions below
local pageQuest, pageRow, pageRun, pageNextDungeons

local function drawSelectedQuestPage()
    return drawAvailableQuest(pageQuest, State.selectedDungeonId)
end

local function drawSelectedDungeonPage()
    return DungeonPage.draw(pageRow, pageRun, Told, pageNextDungeons)
end

---The page beside the list: the selected quest's, the open dungeon's, or a hint on selecting one.
local function drawDungeonsTabPage(selectedRow, selectedQuest, rows)
    if selectedQuest then
        if State.mapQuestId == selectedQuest.questId then
            Actions.showChosenQuestStart(selectedQuest)
        end
        State.mapQuestId = nil
        State.selectedAvailableQuest = selectedQuest
        pageQuest = selectedQuest
        State.frame.finishPage(drawSelectedQuestPage)
    elseif selectedRow then
        pageRow, pageRun = selectedRow, List.keepRunToPickUp(selectedRow.run, Told.pickup)
        pageNextDungeons = selectedRow.isDone and composeNextDungeons(rows, selectedRow) or {}
        State.frame.finishPage(drawSelectedDungeonPage)
    else
        QuestPage.drawHintPage(
            ns.L("Select a dungeon to see its quests, where its way in is, and what to pick up before you go.")
        )
    end
end

---Draws the Dungeons tab: the dungeons with quests for the player, the open one's quests under it, and the page.
---@return table? selected, number? dungeonCount nil while the database is being read
function DungeonsTab.drawDungeonsTab()
    if not ns.Availability.isReady() then
        List.drawDatabaseWait()
        return nil, nil
    end
    local rows = getRows()
    Told.pickup, Told.isStoryHidden = List.getPickupChoice(), ns.Availability.isLaterHidden("quest")
    rows = getShownRows(rows)
    local y, selectedRow, selectedQuest = addDungeonRows(rows)
    if #rows == 0 then
        State.list:addText(
            ns.L("No dungeon has quests for you right now."),
            10,
            y + 4,
            { color = COLORS.tan, width = State.list.width - 20 }
        )
        y = y + 24
    end
    State.list:finish(y + 8)
    State.frame.status:SetText("")
    drawDungeonsTabPage(selectedRow, selectedQuest, rows)
    return selectedQuest, #rows
end
