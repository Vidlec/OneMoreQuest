local _, ns = ...
-- Experimental companion quest integration. No game API is replaced.
-- A remote quest never becomes a quest in the player's actual quest log.
local R = { peers = {}, cache = {}, focus = nil }
ns.PartyQuest = R
local localComposeEntry = ns.Model.composeEntry
local localCompose = ns.Model.compose
local localFocusGet, localFocusPicked, localFocusSet = ns.Focus.get, ns.Focus.getPicked, ns.Focus.set
R.getOwnFocus = localFocusPicked
local shownOnMap, watchNumbers = ns.QuestState.getShownOnMapQuestIds, ns.QuestState.getWatchNumbers
local ownFollow = ns.Waypoints.followFocusedQuest
local GROUP_ID = -900001

function R.peer()
    if not ns.settings or not ns.settings.partyQuestEnabled then
        return nil
    end
    local members = ns.Comms.getGroupMembers()
    local names = {}
    for name, data in pairs(R.peers) do
        if members[name] and GetTime() - data.received < 90 then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    local chosen = ns.settings.partyQuestPeer
    for _, name in ipairs(names) do
        if name == chosen then
            return name, R.peers[name]
        end
    end
    if names[1] then
        return names[1], R.peers[names[1]]
    end
    return nil
end
function R.quest(id)
    local name, data = R.peer()
    return data and data.byId[id], name
end
function R.active()
    local _, data = R.peer()
    if not data then
        return nil
    end
    local id = ns.settings.partyQuestFollow and data.focus or R.focus
    if id and data.byId[id] then
        return id
    end
    -- Lua distinguishes no return values from one nil in tostring(f()).
    -- All focus consumers require exactly one value, even without a selection.
    return nil
end
function R.changed()
    R.cache = {}
    ns.Model.forgetEntries()
    ns.queueRefresh()
end
function R.accept(name, quests)
    local byId = {}
    for _, q in ipairs(quests) do
        byId[q.id] = q
    end
    R.peers[name] = { quests = quests, byId = byId, focus = quests.focus, received = GetTime() }
    R.changed()
end
function R.nextPeer()
    local names = {}
    for name in pairs(ns.Comms.getGroupMembers()) do
        names[#names + 1] = name
    end
    table.sort(names)
    local current = R.peer()
    for i, name in ipairs(names) do
        if name == current then
            ns.settings.partyQuestPeer = names[i % #names + 1]
            R.focus = nil
            R.changed()
            return
        end
    end
    ns.settings.partyQuestPeer = names[1] or ""
    R.focus = nil
    R.changed()
end
function R.select(id)
    if ns.settings.partyQuestFollow then
        ns.print(ns.L("Turn off Follow companion focus to choose a companion quest."))
        return
    end
    R.focus = id
    R.changed()
end
function R.entry(id, player)
    local q, owner = R.quest(id)
    if not q then
        return nil
    end
    local cached = R.cache[id]
    if
        cached
        and cached.owner == owner
        and cached.q == q
        and cached.zone == player.zoneId
        and cached.language == ns.settings.language
    then
        local e = cached.entry
        e.number = ns.QuestState.getWatchNumbers()[id]
        e.distance, e.direction, e.nearestPlace =
            ns.Geometry.getNearest(e.places, player.position, ns.Database.getUiMapId)
        return e
    end
    local objectives = {}
    for _, o in ipairs(q.objectives) do
        local translated = ns.QuestText.getObjective(id, o.text, o.have, o.need, o.kind, #q.objectives)
        objectives[#objectives + 1] = {
            label = ns.QuestState.getObjectiveLabel(o.text),
            text = o.text,
            shownLabel = ns.QuestState.getObjectiveLabel(translated),
            shownText = translated,
            type = o.kind,
            isFinished = o.done,
            fulfilled = o.have,
            required = o.need,
        }
    end
    local e = {
        questId = id,
        title = ns.QuestText.getTitle(id, q.title, true),
        englishTitle = q.title,
        level = ns.Database.getQuestField(id, "questLevel") or 0,
        isComplete = q.status == 1,
        isFailed = q.status == -1,
        objectives = objectives,
        partyQuestOwner = owner,
    }
    local step = ns.Location.composeStep(e, player.zoneId)
    e.zoneId, e.isTurnIn, e.finisherName = step.zoneId, step.isTurnIn, step.finisherName
    e.unlocatedCount = step.unlocatedCount or 0
    e.places, e.allPlaces = step.places or {}, step.allPlaces or step.places or {}
    if step.isEvent and #objectives == 0 then
        local texts = ns.Database.getQuestField(id, "objectivesText")
        e.eventText = type(texts) == "table" and texts[1] or ns.L("Speak with %s", e.finisherName or "?")
    end
    e.unlockIds, e.requiredIds = {}, {}
    e.otherZonesText = ns.Model.composeOtherZonesText(step.otherZoneIds)
    e.distance, e.direction, e.nearestPlace = ns.Geometry.getNearest(e.places, player.position, ns.Database.getUiMapId)
    -- No usable item button: the companion's quest item need not exist in our bags.
    e.number = ns.QuestState.getWatchNumbers()[id]
    R.cache[id] = { owner = owner, q = q, zone = player.zoneId, language = ns.settings.language, entry = e }
    return e
end
function ns.Model.composeEntry(id, player)
    if not R.localOnly then
        local entry = R.entry(id, player)
        if entry then
            return entry
        end
    end
    return localComposeEntry(id, player)
end
function ns.Model.compose(active, options)
    -- The normal quest log stays local. For the tracker, shared quests are represented
    -- once, in the companion block, with the companion's counts clearly labelled.
    R.localOnly = true
    local ok, model = pcall(localCompose, active, options)
    R.localOnly = false
    if not ok then
        error(model)
    end
    if options and options.questIds then
        return model
    end
    local owner, data = R.peer()
    if not data then
        return model
    end
    local groups = {}
    local count = 0
    for _, group in ipairs(model.groups) do
        local entries = {}
        for _, entry in ipairs(group.entries) do
            if not data.byId[entry.questId] then
                entries[#entries + 1] = entry
                count = count + 1
            end
        end
        if #entries > 0 then
            local copy = {}
            for k, v in pairs(group) do
                copy[k] = v
            end
            copy.entries = entries
            groups[#groups + 1] = copy
        end
    end
    local group = {
        zoneId = GROUP_ID,
        zoneName = ns.L("Companion quests: %s", owner),
        isCategory = true,
        isCurrent = true,
        isCollapsed = ns.settings.collapsedZones[GROUP_ID] == true,
        hasTurnIn = false,
        entries = {},
    }
    local player = ns.Model.getPlayer()
    for _, q in ipairs(data.quests) do
        local e = R.entry(q.id, player)
        group.entries[#group.entries + 1] = e
        count = count + 1
        group.hasTurnIn = group.hasTurnIn or e.isTurnIn
    end
    if #group.entries > 0 then
        groups[#groups + 1] = group
    end
    model.groups, model.questCount = groups, count
    local remoteFocus = R.active()
    model.activeQuestId = remoteFocus
    if remoteFocus then
        group.isCollapsed = false
    end
    return model
end
function ns.QuestState.getShownOnMapQuestIds()
    local ids, seen = {}, {}
    for _, id in ipairs(shownOnMap()) do
        ids[#ids + 1] = id
        seen[id] = true
    end
    local _, data = R.peer()
    if data then
        for _, q in ipairs(data.quests) do
            if not seen[q.id] then
                ids[#ids + 1] = q.id
                seen[q.id] = true
            end
        end
    end
    return ids
end
function ns.QuestState.getWatchNumbers()
    local numbers = {}
    local max = 0
    for id, n in pairs(watchNumbers()) do
        numbers[id] = n
        max = math.max(max, n)
    end
    local _, data = R.peer()
    if data then
        for _, q in ipairs(data.quests) do
            if not numbers[q.id] then
                max = max + 1
                numbers[q.id] = max
            end
        end
    end
    return numbers
end
function ns.Focus.get()
    if R.peer() and ns.settings.partyQuestFollow then
        return R.active()
    end
    return R.active() or localFocusGet()
end
function ns.Focus.getPicked()
    if R.peer() and ns.settings.partyQuestFollow then
        return R.active()
    end
    return R.active() or localFocusPicked()
end
function ns.Focus.set(id)
    if id and R.quest(id) then
        R.select(id)
        return
    end
    if R.active() and not id then
        R.select(nil)
        return
    end
    R.focus = nil
    return localFocusSet(id)
end
function ns.Waypoints.followFocusedQuest(entry)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if entry and entry.partyQuestOwner then
        if not ns.settings.partyQuestNavigate then
            ns.Waypoints.clear()
            R.navKey = nil
            return
        end
        local place = ns.Waypoints.getQuestPlace(entry)
        if not place then
            ns.Waypoints.clear()
            R.navKey = nil
            return
        end
        local key = table.concat({ entry.partyQuestOwner, entry.questId, place.zoneId or 0, place.x, place.y }, ":")
        if R.navKey ~= key then
            if ns.Waypoints.set(entry, place) then
                R.navKey = key
            end
        end
        return
    end
    if R.navKey then
        ns.Waypoints.clear()
        R.navKey = nil
    end
    return ownFollow(entry)
end
function R.openMenu(entry, owner)
    if not MenuUtil or not MenuUtil.CreateContextMenu then
        return
    end
    ns.openMenu(owner, function(_, root)
        ns.Widgets.setMenuFonts(root)
        root:CreateTitle(ns.L("Companion quests: %s", entry.partyQuestOwner))
        root:CreateButton(ns.L("Focus"), function()
            R.select(entry.questId)
        end)
        if ns.Waypoints.getQuestPlace(entry) then
            root:CreateButton(ns.L("Set a TomTom waypoint"), function()
                ns.Waypoints.set(entry)
            end)
        end
    end)
end
-- An open local quest log must not replace the companion's focus on the map.
if ns.MapMarks and ns.MapMarks.getFocusedQuestId then
    local getMapFocus = ns.MapMarks.getFocusedQuestId
    function ns.MapMarks.getFocusedQuestId()
        if R.peer() and ns.settings.partyQuestFollow then
            return R.active()
        end
        return R.active() or getMapFocus()
    end
end
