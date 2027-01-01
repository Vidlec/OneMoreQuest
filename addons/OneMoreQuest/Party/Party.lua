local _, ns = ...

-- Who in the party shares a quest. The game says whether a member is on a quest and gives their progress as
-- ready-made tooltip lines; inside dungeons and raids those lines are withheld. Members running OneMoreQuest or
-- Questie send their exact counts (Comms), which win over the game's lines and are there in dungeons too.
local Party = {}
ns.Party = Party

local MAX_PARTY_MEMBERS = 4

---Two letters: first and second name, or the first two letters of a single name.
function Party.getInitials(name)
    local first, second = (name or ""):match("^(%S+)%s+(%S+)")
    if first then
        return (first:sub(1, 1) .. second:sub(1, 1)):upper()
    end
    return (name or "?"):sub(1, 2):upper()
end

---@return string[] units Everyone in the group but the player: party1-4, or the raid's members in a raid
function Party.getUnits()
    local units = {}
    if not UnitExists then
        return units
    end
    if IsInRaid and IsInRaid() then
        for index = 1, 40 do
            local unit = "raid" .. index
            if UnitExists(unit) and not (UnitIsUnit and UnitIsUnit(unit, "player")) then
                units[#units + 1] = unit
            end
        end
        return units
    end
    for index = 1, MAX_PARTY_MEMBERS do
        if UnitExists("party" .. index) then
            units[#units + 1] = "party" .. index
        end
    end
    return units
end

local UNKNOWN_REASON =
    "Not on this quest. Whether they did it already or could take it, only OneMoreQuest on their side can tell."

---What a member is to a quest: on it; or, when not, their own answer if their OneMoreQuest gave one (done it, can
---take it, can't and why), else what their race, class and level say; unknown when nothing rules them out, as
---they may have done it or still need an earlier quest.
---@return { state: string, reason: string, shortReason: string } status state is "has", "done", "can", "cannot" or "unknown"
function Party.getStatus(member, questId)
    if member.isOnQuest then
        return { state = "has", reason = ns.L("On this quest"), shortReason = "" }
    end
    local answer = ns.Comms and ns.Comms.getRemoteStatus(member.fullName, questId)
    if answer and answer.state == "done" then
        return { state = "done", reason = ns.L("Done it already"), shortReason = ns.L("done") }
    elseif answer and answer.state == "can" then
        return { state = "can", reason = ns.L("Can take it"), shortReason = ns.L("can take") }
    elseif answer then
        return {
            state = "cannot",
            reason = answer.reason or ns.L("Can't take it"),
            shortReason = answer.shortReason or ns.L("can't"),
        }
    end
    local reason, shortReason = ns.Availability.getUnmetRequirement(questId, ns.Availability.getPlayer(member.unit))
    if reason then
        return { state = "cannot", reason = reason, shortReason = shortReason }
    end
    return { state = "unknown", reason = ns.L(UNKNOWN_REASON), shortReason = "?" }
end

---@return table[] members The party's members as Party.getMembers gives them, before the game's progress rows are
---asked: on the quest by the game's own check or by what their addon sent
local function readUnitMembers(questId)
    local members = {}
    if not UnitExists or not C_QuestLog.IsUnitOnQuest then
        return members
    end
    for memberIndex = 1, MAX_PARTY_MEMBERS do
        local unit = "party" .. memberIndex
        if UnitExists(unit) then
            local name = UnitName(unit)
            if type(name) == "string" then
                -- Their addon's counts are keyed by name and, for another realm, the realm
                local fullName = GetUnitName and GetUnitName(unit, true) or name
                local sharedQuest = ns.Comms and ns.Comms.getRemoteQuest(fullName, questId)
                local member = {
                    unit = unit,
                    name = name,
                    fullName = fullName,
                    initials = Party.getInitials(name),
                    isOnQuest = C_QuestLog.IsUnitOnQuest(unit, questId) == true or sharedQuest ~= nil,
                    sharedQuest = sharedQuest,
                }
                member.status = Party.getStatus(member, questId)
                members[#members + 1] = member
            end
        end
    end
    return members
end

local function normalize(text)
    return (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
end

-- The count a row that is only words (QuestState's isWordsOnly) starts with: nothing asked, so nothing to wait for.
-- What the game's lines or a member's addon say of the row still wins. Shared by every member, to read.
local NOTHING_TO_COUNT = { fulfilled = 0, required = 0, isDone = true }

---@return boolean isSecret A value the game keeps from addons in a fight: never read or compared
local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

---@return { byName: table, byGuid: table, hasEveryGuid: boolean } lookup Members by normalized name and by GUID, to
---find one by a line. hasEveryGuid: each member's GUID is known, so a row with someone else's GUID is a stranger's
local function makeLookup(members)
    local lookup = { byName = {}, byGuid = {}, hasEveryGuid = true }
    for _, member in ipairs(members) do
        lookup.byName[normalize(member.name)] = member
        local guid = UnitGUID and UnitGUID(member.unit)
        if type(guid) == "string" and not isSecret(guid) then
            lookup.byGuid[guid] = member
        else
            lookup.hasEveryGuid = false
        end
    end
    return lookup
end

---Gives each member their class and a count per objective, unknown (false) until read; a row that is only words has
---nothing to count until someone says otherwise.
local function prepareMembers(members, objectives)
    for _, member in ipairs(members) do
        -- Not "UnitClass and UnitClass(...)": "and" would keep only the first value, the class's name
        local classFile = UnitClass and select(2, UnitClass(member.unit)) or nil
        member.classFile, member.counts = classFile, {}
        for index = 1, #objectives do
            member.counts[index] = objectives[index].isWordsOnly and NOTHING_TO_COUNT or false
        end
    end
end

-- The lines the game gave each quest this frame: who is on a quest and how far are asked together, and for every
-- quest of a list, so the game is asked once a frame for each.
local frameLines, frameLinesNumber = {}, 0
local NO_LINES = {}

---@return table[] lines The game's party progress lines for a quest; none when it withholds them
local function readPartyProgressLines(questId)
    local frameNumber = ns.frameNumber or 0
    if frameNumber > 0 and frameLinesNumber ~= frameNumber then
        for cachedId in pairs(frameLines) do
            frameLines[cachedId] = nil
        end
        frameLinesNumber = frameNumber
    end
    if frameNumber > 0 and frameLines[questId] then
        return frameLines[questId]
    end
    local getProgress = C_TooltipInfo and C_TooltipInfo.GetQuestPartyProgress
    local isSuccess, tooltip = false, nil
    if getProgress then
        isSuccess, tooltip = pcall(getProgress, questId, true, true)
    end
    local lines = isSuccess and type(tooltip) == "table" and type(tooltip.lines) == "table" and tooltip.lines
        or NO_LINES
    if frameNumber > 0 then
        frameLines[questId] = lines
    end
    return lines
end

---@return boolean isGrey The game greyed the row's words out, as it does a finished objective's
local function isGreyedOut(line)
    local color = line.leftColor
    if type(color) ~= "table" or isSecret(color.r) or isSecret(color.g) then
        return false
    end
    local red, green = color.r or 1, color.g or 1
    return type(red) == "number" and type(green) == "number" and math.abs(red - green) < 0.05 and red < 0.8
end

---@return table count An objective's count read from a member's line: the numbers the game gives the row, else its
---words' "4/10", or for a one-off objective without a count, done when the game marks it completed or greys it out
local function readLineCount(line, text)
    local fulfilled, required = line.numFulfilled, line.numRequired
    if type(fulfilled) ~= "number" or type(required) ~= "number" or required <= 0 then
        fulfilled, required = text:match("(%d+)%s*/%s*(%d+)")
        fulfilled, required = tonumber(fulfilled), tonumber(required)
    end
    if not required then
        fulfilled, required = (line.completed == true or isGreyedOut(line)) and 1 or 0, 1
    end
    return { fulfilled = fulfilled, required = required, isDone = fulfilled >= required }
end

---@return boolean isWholeQuestRow The row speaks of the member's whole quest, done: the game's "ready for turn-in"
---words, or a row it marks completed that carries no count. Once a member has done every objective, the game gives
---this one row in place of the objectives' own, so none of them has a count to read. An objective's own row, done,
---carries the numbers it asked for: it speaks of that objective alone.
local function isWholeQuestRow(line, text)
    if text:find("%d+%s*/%s*%d+") or (type(line.numRequired) == "number" and line.numRequired > 0) then
        return false
    end
    if line.completed == true then
        return true
    end
    local readyWords = QUEST_PROGRESS_TOOLTIP_QUEST_READY_FOR_TURN_IN
    return type(readyWords) == "string" and readyWords ~= "" and text:find(normalize(readyWords), 1, true) ~= nil
end

---Reads one of a member's rows: an objective's count, matched by its words, or the word that the whole quest is done.
local function readMemberRow(member, line, text, objectives)
    local isObjectiveRow = false
    for index, objective in ipairs(objectives) do
        if text:find(normalize(objective.label), 1, true) then
            member.counts[index] = readLineCount(line, text)
            isObjectiveRow = true
        end
    end
    member.hasObjectiveRow = member.hasObjectiveRow or isObjectiveRow
    member.hasWholeQuestRow = member.hasWholeQuestRow or (not isObjectiveRow and isWholeQuestRow(line, text))
end

---A member whose only row was for the whole quest has done every objective, as the player's own quest asks it. With
---a row for an objective beside it, the row is taken for an objective this client words differently: nothing is said.
local function markFinishedMembers(members, objectives)
    for _, member in ipairs(members) do
        if member.hasWholeQuestRow and not member.hasObjectiveRow then
            for index, objective in ipairs(objectives) do
                local required = math.max(objective.required or 0, 1)
                member.counts[index] = member.counts[index]
                    or { fulfilled = required, required = required, isDone = true }
            end
        end
    end
end

---@return boolean isReadable None of the line's fields read here is kept secret (in a fight, some are)
local function isLineReadable(line)
    return type(line) == "table"
        and not (isSecret(line.leftText) or isSecret(line.type) or isSecret(line.guid))
        and not (isSecret(line.numFulfilled) or isSecret(line.numRequired) or isSecret(line.completed))
        and not isSecret(line.leftColor)
end

---@return boolean isOfType The game typed the line so (Enum.TooltipDataLineType); false when it gives no type
local function isLineOfType(line, typeName)
    local lineTypes = Enum and Enum.TooltipDataLineType
    return lineTypes ~= nil and lineTypes[typeName] ~= nil and line.type == lineTypes[typeName]
end

---@return table? member The member a line heads the rows of: by the GUID the game gives a member's row (its words
---leave out another realm), else by the words
---@return boolean isMemberRow The line heads someone's rows, a member found or not (the player, a stranger)
local function findRowMember(line, text, lookup)
    if isLineOfType(line, "QuestObjective") then
        return nil, false
    end
    if type(line.guid) == "string" and line.guid ~= "" then
        if lookup.byGuid[line.guid] then
            return lookup.byGuid[line.guid], true
        elseif lookup.hasEveryGuid then
            return nil, true -- someone outside the party, whatever their name: a namesake's rows are not a member's
        end
    end
    local member = lookup.byName[text] or lookup.byName[(text:match("^(%S+)") or "")]
    return member, member ~= nil or isLineOfType(line, "QuestPlayer")
end

---Whose rows follow a line, and whether the line is itself a row to read.
---@param current table? The member whose rows were being read
---@return table? owner The member whose rows follow: the one the line heads, else the one before; nil for nobody's
---@return boolean isRow The line is a row of the owner's
---@return string? text The row's words, normalized
local function readRowOwner(line, lookup, current)
    if type(line) ~= "table" then
        return nil, false
    end
    if not isLineReadable(line) then
        -- Kept secret in a fight. An objective's row is passed over, and its count stays unknown. Any other row
        -- may head someone's rows: who the next ones belong to is then not known
        local isObjectiveRow = not isSecret(line.type) and isLineOfType(line, "QuestObjective")
        return isObjectiveRow and current or nil, false
    end
    local text = normalize(line.leftText)
    local member, isMemberRow = findRowMember(line, text, lookup)
    if isMemberRow then
        return member, false
    end
    return current, current ~= nil and text ~= "", text
end

---@return boolean isNotOnQuestRow The game's word, under a member's name, that they do not have the quest
local function isNotOnQuestRow(text)
    local words = QUEST_PROGRESS_TOOLTIP_NOT_ON_QUEST
    return type(words) == "string" and words ~= "" and text:find(normalize(words), 1, true) ~= nil
end

---Marks the members the game lists progress for (hasProgressRow): a row under their name that is not its "Not on
---quest". C_QuestLog.IsUnitOnQuest says no for some members the game lists so.
local function markListedMembers(questId, members)
    local lines = readPartyProgressLines(questId)
    if #lines == 0 then
        return
    end
    local lookup = makeLookup(members)
    local current
    for _, line in ipairs(lines) do
        local isRow, text
        current, isRow, text = readRowOwner(line, lookup, current)
        if isRow and not isNotOnQuestRow(text) then
            current.hasProgressRow = true
        end
    end
end

---@return { unit: string, name: string, fullName: string, initials: string, isOnQuest: boolean, sharedQuest: table?, status: table }[] members
---Empty when solo; sharedQuest holds the counts the member's addon sent (Comms.getRemoteQuest), status what they
---are to the quest (Party.getStatus). A member is on the quest when the game's check says so, when their addon sent
---it, or when the game lists their progress on it.
function Party.getMembers(questId)
    local members = readUnitMembers(questId)
    if #members == 0 then
        return members
    end
    markListedMembers(questId, members)
    for _, member in ipairs(members) do
        if member.hasProgressRow and not member.isOnQuest then
            member.isOnQuest = true
            member.status = Party.getStatus(member, questId)
        end
    end
    return members
end

---Reads the game's lines into the members' counts: a member's row, then their objectives, matched by words.
local function readGameCounts(questId, objectives, members)
    local lookup = makeLookup(members)
    local current
    for _, line in ipairs(readPartyProgressLines(questId)) do
        local isRow, text
        current, isRow, text = readRowOwner(line, lookup, current)
        if isRow then
            readMemberRow(current, line, text, objectives)
        end
    end
    markFinishedMembers(members, objectives)
end

---Exact counts sent by a member's addon win over the game's lines, which may be withheld or out of date.
---@return boolean isAnyUnknown A member is not on the quest, and nothing says why
local function applySharedCounts(members, objectives)
    local isAnyUnknown = false
    for _, member in ipairs(members) do
        isAnyUnknown = isAnyUnknown or member.status.state == "unknown"
        for index, count in ipairs(member.sharedQuest and member.sharedQuest.objectives or {}) do
            if index <= #objectives then
                member.counts[index] =
                    { fulfilled = count.fulfilled, required = count.required, isDone = count.isFinished }
            end
        end
    end
    return isAnyUnknown
end

---@return boolean isAwaited The quest's rows are only its words, and the player's own quest is not done: the words are
---something still to bring about (a wait, an escort), as for a quest without rows. Whether a member has done it is
---then not known from here. Once the player's own is done, a member on it has only the hand-in left.
local function isAwaited(questId, objectives)
    if #objectives == 0 then
        return false
    end
    for _, objective in ipairs(objectives) do
        if not objective.isWordsOnly then
            return false
        end
    end
    return not ns.QuestState.getQuest(questId).isComplete
end

---Each party member's progress on a quest's objectives, read from the lines the game gives its own quest
---tooltips: a member's name, then their objectives, each with its count. An objective is matched to the
---player's own by its words. The game withholds the lines inside dungeons and raids, and a member who does
---not have the quest has none; their counts are then unknown. In a fight the game keeps some rows secret: those
---are passed over.
---@param objectives { label: string, required: number }[] The player's objectives, in their order
---@param hasEvent boolean? The quest's goal is an event (an escort, a place to explore), not nothing at all
---@return { name: string, unit: string, classFile: string?, isOnQuest: boolean, counts: ({ fulfilled: number, required: number, isDone: boolean }|false)[], share: number?, objectives: table[] }[] members
---share is how much of the quest they have done, 0 to 1, nil when it cannot be told
function Party.getProgress(questId, objectives, hasEvent)
    local members = Party.getMembers(questId)
    if #members == 0 then
        return members
    end
    hasEvent = hasEvent or isAwaited(questId, objectives)
    prepareMembers(members, objectives)
    readGameCounts(questId, objectives, members)
    local isAnyUnknown = applySharedCounts(members, objectives)
    if isAnyUnknown and ns.Comms then
        ns.Comms.askStatus(questId) -- their OneMoreQuest can say whether they did it already, or could take it
    end
    for _, member in ipairs(members) do
        member.objectives = objectives
        member.share = member.isOnQuest and Party.getShare(member, hasEvent) or nil
    end
    return members
end

---@return number? share How much of the quest a member on it has done, 0 to 1: their counts together, each
---objective's up to what it asks; for a quest with nothing to count (no objectives, or rows that are only words), 1
---when ready and 0 when not yet. Nil when a count is unknown (inside a dungeon, without their addon).
function Party.getShare(member, hasEvent)
    if member.sharedQuest and member.sharedQuest.isComplete then
        return 1
    end
    local done, total = 0, 0
    for _, count in ipairs(member.counts or {}) do
        if not count then
            return nil
        end
        done, total = done + math.min(count.fulfilled, count.required), total + count.required
    end
    if total > 0 then
        return done / total
    end
    local word = Party.getReadiness(member, hasEvent)
    return word == "ready" and 1 or word == "not yet" and 0 or nil
end

---Whether a member on the quest is ready to hand it in, for quests whose party row is a single one (nothing to
---count, or the player's own part done): from their addon's word on the whole quest when it gave one (Questie's
---messages give none for a quest without objectives), else from the game's lines.
---@param hasEvent boolean The quest's goal is an event (an escort, a place to explore) rather than nothing at all
---@return string word "ready", "not yet" or "?"
function Party.getReadiness(member, hasEvent)
    local sharedQuest = member.sharedQuest
    if sharedQuest and sharedQuest.isComplete ~= nil then
        return sharedQuest.isComplete and "ready" or "not yet"
    end
    local isKnown, hasCount = true, false
    for _, count in ipairs(member.counts or {}) do
        if count and not count.isDone then
            return "not yet"
        end
        isKnown = isKnown and count ~= false
        hasCount = hasCount or count ~= NOTHING_TO_COUNT
    end
    if not hasCount then
        return hasEvent and "?" or "ready" -- a talk-to quest has nothing to do before the turn-in
    end
    return isKnown and "ready" or "?"
end

---A member's count for one objective as short text: a tick when done, "4/10", or "?" when unknown.
---@param isOnPaper boolean? For the quest page's parchment: dark ink rather than white
---@return string text
function Party.formatCount(count, isOnPaper)
    if count and count.isDone then
        return "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
    end
    local faint, plain = isOnPaper and "8a7a5a" or "a0a0a0", isOnPaper and "2b1d0e" or "ffffff"
    if not count then
        return "|cff" .. faint .. "?|r"
    end
    local color = count.fulfilled == 0 and faint or plain
    return string.format("|cff%s%d/%d|r", color, count.fulfilled, count.required)
end

local RACE_PORTRAIT = "Interface\\CharacterFrame\\TemporaryPortrait-%s-%s"
local STATE_COLORS = {
    has = { 1, 1, 1 },
    done = { 0.49, 0.88, 0.49 },
    can = { 1, 0.82, 0 },
    cannot = { 1, 0.4, 0.3 },
    unknown = { 0.66, 0.66, 0.66 },
}
Party.STATE_COLORS = STATE_COLORS

---Puts a member's face on a texture as the game's party frames show it; while the game cannot draw it (they
---are out of sight), its portrait of their race and sex.
function Party.setPortrait(texture, unit)
    texture:SetTexCoord(0, 1, 0, 1)
    if SetPortraitTexture and (not UnitIsVisible or UnitIsVisible(unit)) then
        SetPortraitTexture(texture, unit)
        return
    end
    local _, raceFile = UnitRace(unit)
    local sex = UnitSex and UnitSex(unit)
    if raceFile then
        texture:SetTexture(string.format(RACE_PORTRAIT, sex == 3 and "Female" or "Male", raceFile))
    else
        texture:SetTexture("Interface\\CharacterFrame\\TemporaryPortrait")
    end
end

---@return number red, number green, number blue A class's colour, as the game's raid frames give it; white unknown
local function getClassColor(classFile)
    local classColor = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if not classColor then
        return 1, 1, 1
    end
    return classColor.r or 1, classColor.g or 1, classColor.b or 1
end
Party.getClassColor = getClassColor

---A member under the mouse: their name in their class's colour, then on the quest how far they are and every
---count; off it, why.
function Party.addMemberToTooltip(tooltip, member)
    local _, classFile = UnitClass(member.unit)
    tooltip:AddLine(member.name, getClassColor(classFile))
    if not member.isOnQuest then
        local color = STATE_COLORS[member.status.state]
        tooltip:AddLine(member.status.reason, color[1], color[2], color[3], true)
        return
    end
    if member.share == 1 then
        tooltip:AddLine(ns.L("Ready to turn in"), STATE_COLORS.done[1], STATE_COLORS.done[2], STATE_COLORS.done[3])
    elseif member.share == nil then
        tooltip:AddLine(
            ns.L("On the quest; how far is unknown here (inside a dungeon, without their addon)"),
            0.66,
            0.66,
            0.66,
            true
        )
    else
        tooltip:AddLine(ns.L("In progress, %d%%", math.floor(member.share * 100 + 0.5)), 1, 1, 1)
    end
    for index, objective in ipairs(member.objectives or {}) do
        Party.addCountLine(tooltip, objective.shownLabel or objective.label, member.counts and member.counts[index])
    end
end

---One objective's line in a person's block: its label on the left, greyed once done, and the count on the right
---(Party.formatCount). Nothing stands in from the left (QuestTooltip): the name above in its class's colour heads
---the block. An objective with no number, still to do, gets no count.
---@param count table|false|nil The count ({ fulfilled, required, isDone }); false or nil when nobody told it ("?");
---NOTHING_TO_COUNT adds no line
function Party.addCountLine(tooltip, label, count)
    if count == NOTHING_TO_COUNT then -- (a row with nothing to count has no count to show)
        return
    end
    local shade = count and count.isDone and 0.6 or 1
    local text = count and count.required == 0 and not count.isDone and "" or Party.formatCount(count)
    tooltip:AddDoubleLine(label, text, shade, shade, shade, 1, 1, 1)
end

---@return table count Your own count of an objective, in the shape the party's counts take (Party.addCountLine)
function Party.readOwnCount(objective)
    return {
        fulfilled = objective.fulfilled or 0,
        required = objective.required or 0,
        isDone = objective.isFinished == true,
    }
end

---Your name in your class's colour: the head of your block in a tooltip that lists the party person by person.
function Party.addOwnName(tooltip)
    local _, classFile = UnitClass("player")
    tooltip:AddLine(UnitName("player") or "", getClassColor(classFile))
end

---Adds the party's blocks to a tooltip, after yours, as the game's own quest tooltips list a party: each member's
---name in their class's colour, then their objectives under it as yours are (label, count), greyed once done; a
---member not on the quest gets why beside their name.
---@param members table[] The party, with their counts (Party.getProgress)
function Party.addMembersToTooltip(tooltip, members)
    for _, member in ipairs(members) do
        local red, green, blue = getClassColor(member.classFile)
        if not member.isOnQuest then
            -- Why not, in a word or two, as the badge on their face says it: done it, can take it, the level
            local color = STATE_COLORS[member.status.state]
            local word = member.status.state == "unknown" and ns.L("not on it") or member.status.shortReason
            tooltip:AddDoubleLine(member.name, word, red, green, blue, color[1], color[2], color[3])
        else
            tooltip:AddLine(member.name, red, green, blue)
            for index, objective in ipairs(member.objectives or {}) do
                Party.addCountLine(tooltip, objective.shownLabel or objective.label, member.counts[index])
            end
        end
    end
end

-- GROUP_ROSTER_UPDATE comes often in a group without anyone joining or leaving: redraw only when who is in the
-- group, or who of them is online, changed
local lastRoster

ns.registerModule({
    name = "Party",
    changes = {
        GROUP_ROSTER_UPDATE = function()
            local parts = {}
            for _, unit in ipairs(Party.getUnits()) do
                parts[#parts + 1] = tostring(UnitGUID and UnitGUID(unit) or UnitName and UnitName(unit))
                    .. (UnitIsConnected and not UnitIsConnected(unit) and "-" or "+")
            end
            local roster = table.concat(parts, ",")
            local changed = roster ~= lastRoster
            lastRoster = roster
            return changed
        end,
    },
})
