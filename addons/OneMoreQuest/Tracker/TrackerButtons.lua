local _, ns = ...

-- Other addons' own things in the tracker's rows: a button beside a quest's title (Next!'s, that targets a creature the
-- quest wants), an icon or a button on one of another addon's lines (a crafting addon's recipe). Each such addon is an
-- integration of the kind "trackerButtons" (Integrations.lua). As the tracker draws a row, each addon in play says
-- whether it wants a slot there and how wide; the tracker keeps the room right of the row's text, before its own marks
-- (the narration's speaker, the chain's mark and step), and shortens the text to end before it, so nothing covers
-- anything. A frame later, never inside the drawing, each addon is given its slots: a frame of the row's own for each
-- (its plain UI goes on it, and scrolls and hides with the row), and that frame's place on the screen and scale, for
-- a button the game protects (targeting, casting): such a button may not be anchored to the tracker (what a
-- protected frame is anchored to becomes protected too), so the addon places its own by screen position, as
-- OneMoreQuest's quest item buttons are (ItemButtons.lua), and keeps it still through a fight. It is given its slots
-- again whenever they change, and once a fight is over.
local TrackerButtons = {}
ns.TrackerButtons = TrackerButtons

local Integrations = ns.Integrations
local Clean = Integrations.Clean

local LOOK = {
    defaultWidth = 16, -- a slot's width when its addon says none
    minWidth = 8,
    maxWidth = 48,
    columnGap = 2, -- between two addons' slots on one row
}
local MAX_SLOTS = 60 -- slots one addon is given at most (the rows in view are fewer)

---@class TrackerButtonsProvider
---@field width number? Its slots' width, from 8 to 48 (16 by default); as tall as the row
---@field wants (fun(row: TrackerButtonRow): boolean)? Whether it wants a slot on this row; without it, on every
---quest's title row
---@field place fun(slots: TrackerButtonSlot[]) Its slots now, in view (an empty list: none)
---@field move (fun(slots: TrackerButtonSlot[]))? Updated screen positions during a drag, outside combat

---@class TrackerButtonRow A row an addon is asked about
---@field kind "quest"|"line"
---@field questId number? A quest's title row
---@field integration string? Another addon's line: that addon's integration id
---@field section number|string? its section's id
---@field line number|string? the line's own id

---@class TrackerButtonSlot : TrackerButtonRow
---@field frame table The slot: a frame of the row's own, for the addon's plain UI (not a protected button)
---@field x number Its top left corner on the screen, in its scale, from the screen's bottom left: for a protected
---button set to that scale, placed on UIParent's bottom left
---@field y number
---@field width number
---@field height number
---@field scale number Relative to UIParent

local function cleanWidth(value)
    if type(value) ~= "number" or value ~= value then
        return nil
    end
    return math.max(LOOK.minWidth, math.min(LOOK.maxWidth, math.floor(value)))
end

Integrations.defineKind("trackerButtons", {
    policy = "merge",
    label = "Tracker buttons",
    required = { "place" },
    onChange = function()
        TrackerButtons.forget()
    end,
    outside = {
        width = { value = cleanWidth },
        wants = { answer = Clean.flag },
        place = { answer = Clean.nothing, isRequired = true },
        move = { answer = Clean.nothing },
    },
})

local told = {} -- [provider] = the slots it was last given, as a signature (told again only when they differ)
local dragSlots, dragTold = {}, {} -- last placed slots and most recent live position, for opt-in providers
local waiting = {} -- [provider] = the slots to give it at the next frame
local isTelling = false -- a telling is queued for the next frame
local askedRow = {} -- the row an addon is asked about (one table, filled again for each question)

---@return boolean isWanted An addon in play puts things in the tracker's rows: the tracker asks about its rows
function TrackerButtons.isWanted()
    return #Integrations.getActive("trackerButtons") > 0
end

---@return number width A provider's slots' width
local function getWidth(provider)
    return provider.width or LOOK.defaultWidth
end

---@return boolean isWanted Whether the addon wants a slot on this row (one without wants: every quest's title)
local function isRowWanted(provider, row)
    if not provider.wants then
        return row.kind == "quest"
    end
    askedRow.kind, askedRow.questId = row.kind, row.questId
    askedRow.integration, askedRow.section, askedRow.line = row.integration, row.section, row.line
    return Integrations.call(provider, "wants", askedRow) == true
end

---Asks the addons in play about a row as it is drawn: which want a slot on it, right to left.
---@param row TrackerButtonRow Filled with providers (those wanting a slot, in order) and widths
---@return number room The room the slots take on the row (0: none)
function TrackerButtons.measure(row)
    local providers, widths, room = {}, {}, 0
    for _, provider in ipairs(Integrations.getActive("trackerButtons")) do
        if isRowWanted(provider, row) then
            providers[#providers + 1] = provider
            widths[#widths + 1] = getWidth(provider)
            room = room + getWidth(provider) + (room > 0 and LOOK.columnGap or 0)
        end
    end
    row.providers, row.widths = providers, widths
    return room
end
TrackerButtons.COLUMN_GAP = LOOK.columnGap

---Forgets what every addon was told: each is given its slots again after the next drawing (one came into play or
---left, or a fight ended). One no longer in play takes its things away: given no slots, once.
function TrackerButtons.forget()
    local isActive = {}
    for _, provider in ipairs(Integrations.getActive("trackerButtons")) do
        isActive[provider] = true
    end
    for provider in pairs(told) do
        if not isActive[provider] then
            Integrations.call(provider, "place", {})
        end
    end
    told, dragSlots, dragTold = {}, {}, {}
    if ns.Tracker and ns.Tracker.queueRefresh then
        ns.Tracker.queueRefresh()
    end
end

---@return string signature The slots in a word, to tell whether they changed
local function sign(slots)
    local parts = {}
    for index, slot in ipairs(slots) do
        parts[index] = string.format(
            "%s:%s:%s:%s:%.1f:%.1f:%.1f:%.3f:%s",
            slot.kind,
            tostring(slot.questId or slot.integration),
            tostring(slot.section),
            tostring(slot.line),
            slot.x,
            slot.y,
            slot.width,
            slot.scale,
            tostring(slot.frame)
        )
    end
    return table.concat(parts, ";")
end

---Gives every addon whose slots changed its slots: a frame after the drawing, never inside it.
local function tellWaiting()
    isTelling = false
    for provider, slots in pairs(waiting) do
        waiting[provider] = nil
        local signature = sign(slots)
        if told[provider] ~= signature then
            told[provider] = signature
            if provider.move then
                dragSlots[provider] = #slots > 0 and slots or nil
                dragTold[provider] = nil
            end
            Integrations.call(provider, "place", slots)
        end
    end
end

local function queueTelling()
    if not isTelling then
        isTelling = true
        if C_Timer and C_Timer.After then
            C_Timer.After(0, tellWaiting)
        else
            tellWaiting()
        end
    end
end

---@return TrackerButtonSlot? slot One slot, as its addon is given it; nil while its frame is not placed
local function makeSlot(row, frame)
    local x, y = frame:GetLeft(), frame:GetTop()
    if type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    local parentScale = UIParent and UIParent:GetEffectiveScale() or 1
    return {
        kind = row.kind,
        questId = row.questId,
        integration = row.integration,
        section = row.section,
        line = row.line,
        frame = frame,
        x = x,
        y = y,
        width = frame:GetWidth(),
        height = frame:GetHeight(),
        scale = frame:GetEffectiveScale() / parentScale,
    }
end

---Only an integration with something visible and a move callback needs drag updates.
function TrackerButtons.hasDragSlots()
    return next(dragSlots) ~= nil
end

---Reads only the current slot frames, without laying out or redrawing any rows.
function TrackerButtons.moveSlots()
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    for _, provider in ipairs(Integrations.getActive("trackerButtons")) do
        local previous = dragSlots[provider]
        if previous and not waiting[provider] then
            local slots = {}
            for _, slot in ipairs(previous) do
                if slot.frame:IsVisible() then
                    slots[#slots + 1] = makeSlot(slot, slot.frame)
                end
            end
            local signature = sign(slots)
            if signature ~= (dragTold[provider] or told[provider]) then
                dragTold[provider] = signature
                Integrations.call(provider, "move", slots)
            end
        end
    end
end

---Makes the next redraw deliver an authoritative final position even if it equals the pre-drag position.
function TrackerButtons.finishDrag()
    for provider in pairs(dragTold) do
        told[provider] = nil
    end
    dragTold = {}
end

---After a drawing: each addon in play is given (a frame later) its slots on the rows in view.
---@param rows TrackerButtonRow[] The rows in view with slots, each with providers and frames (its slots' frames, in
---the same order); an empty list while the tracker is hidden
function TrackerButtons.apply(rows)
    local providers = Integrations.getActive("trackerButtons")
    for _, provider in ipairs(providers) do
        waiting[provider] = {}
    end
    for _, row in ipairs(rows) do
        for index, provider in ipairs(row.providers or {}) do
            local slots = waiting[provider]
            local slot = slots and #slots < MAX_SLOTS and row.frames and row.frames[index]
            slot = slot and makeSlot(row, slot)
            if slot then
                slots[#slots + 1] = slot
            end
        end
    end
    if #providers > 0 then
        queueTelling()
    end
end

-- Once a fight is over, every addon is given its slots again, though they did not change: its protected buttons
-- stayed where they were through the fight
ns.registerModule({ name = "TrackerButtons", afterCombat = TrackerButtons.forget })
