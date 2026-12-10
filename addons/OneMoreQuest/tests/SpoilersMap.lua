-- Tests: spoilers on the world map, the minimap and the waypoint: quests to pick up, where objectives are, where to
-- hand in, the map's fog, peeking with Alt, and Guide drawing exactly what it always did.

---@return string text A mark list as words, to compare two drawings
local function describeMarks(marks)
    local parts = {}
    for _, mark in ipairs(marks) do
        parts[#parts + 1] = string.format(
            "%s:%s:%.4f:%.4f:%s:%d",
            mark.kind,
            tostring(mark.questId),
            mark.x,
            mark.y,
            table.concat(mark.lines or {}, "/"),
            #(mark.spawnPoints or mark.points or {})
        )
    end
    return table.concat(parts, "\n")
end

local function startSpoilers(ns, choices)
    ns.Spoilers.create()
    for category, choice in pairs(choices) do
        ns.Spoilers.setChoice(category, choice)
    end
end

local function hasLine(mark, text)
    for _, line in ipairs(mark.lines or {}) do
        if line:find(text, 1, true) then
            return true
        end
    end
    return false
end

---Every spot of a zone's map in fog (nothing explored), until put back.
local function fogEverything()
    local saved = { info = C_MapExplorationInfo, layers = C_Map.GetMapArtLayers }
    C_MapExplorationInfo = {
        GetExploredMapTextures = function()
            return {}
        end,
    }
    C_Map.GetMapArtLayers = function()
        return { { layerWidth = 1002, layerHeight = 668 } }
    end
    return function()
        C_MapExplorationInfo, C_Map.GetMapArtLayers = saved.info, saved.layers
    end
end

test("in Guide the maps draw exactly what they did, and nothing of the spoilers is asked", function()
    local ns, state = createAddon()
    setQuest(state, 201, false, { killObjective(5, 12) })
    setQuest(state, 301, false, { killObjective(2, 12), itemObjective(0, 4) })
    ns.Tracker.create()
    ns.Focus.set(201)
    ns.Availability.prepare()
    local before = describeMarks(ns.MapMarks.compose(1420))
    ns.Spoilers.create()
    expectEqual(ns.MapMarks.getSpoilers(), nil, "nothing held back")
    expectEqual(describeMarks(ns.MapMarks.compose(1420)), before, "the same marks, in the same places")
    expectEqual(ns.MapPins.getDataKey():find("|guide", 1, true) ~= nil, true, "the maps' key says Guide, and stays so")
    local entry = ns.Model.composeEntry(201, ns.Model.getPlayer())
    expectEqual(
        ns.MapMarks.getShownStep(entry, ns.MapMarks.getSpoilers(true)),
        nil,
        "the minimap shows the quest's own places"
    )
    expectEqual(ns.Waypoints.getQuestPlace(entry) ~= nil, true, "the waypoint goes to its place")
end)

test(
    "rough: a dashed circle round each area, its middle moved off, covering every spawn; no spawns, no shapes",
    function()
        local ns, state = createAddon()
        setQuest(state, 201, false, { killObjective(5, 12) })
        ns.Tracker.create()
        ns.Focus.set(201)
        local exact = getMarks(ns.MapMarks.compose(1420), "objective")
        startSpoilers(ns, { objectives = "rough" })
        local marks = getMarks(ns.MapMarks.compose(1420), "objective")
        expectEqual(#marks, #exact, "a mark for each area, as before")
        for index, mark in ipairs(marks) do
            expectEqual(mark.isRough, true, "a rough mark")
            expectEqual(mark.roughCircles ~= nil and #mark.roughCircles, 1, "its circle")
            expectEqual(#mark.points + #mark.areas + #(mark.spawnPoints or {}), 0, "no spawn and no area of its own")
            expectEqual(hasLine(mark, "Somewhere here"), true, "it says so")
            expectEqual(mark.x ~= exact[index].x or mark.y ~= exact[index].y, true, "not on the area's own spot")
        end
        -- In the world: every place of the area within the circle, the middle not the area's middle
        local places = ns.Location.getObjectiveInfo(201, "monster", 1)
        local circles = ns.MapMarks.getRoughCircles(201, 1, places)
        expectEqual(ns.MapMarks.getRoughCircles(201, 1, places), circles, "worked out once")
        for _, circle in ipairs(circles) do
            local uiMapId = ns.Database.getUiMapId(circle.place.zoneId)
            local _, north, west = ns.Geometry.getWorldPosition(uiMapId, circle.place.x, circle.place.y)
            for _, place in ipairs(circle.places) do
                local _, placeNorth, placeWest =
                    ns.Geometry.getWorldPosition(ns.Database.getUiMapId(place.zoneId), place.x, place.y)
                expectEqual(
                    ns.Geometry.getDistance(north, west, placeNorth, placeWest) <= circle.radiusYards,
                    true,
                    "a spawn inside its circle"
                )
            end
        end
        ns.Focus.set(nil)
        local quiet = getMarks(ns.MapMarks.compose(1420), "objective")
        expectEqual(#quiet, 1, "out of focus one mark")
        expectEqual(#quiet[1].roughCircles, #circles, "with every circle")
        ns.MapPins.create()
        ns.MapPins.refresh() -- draws the circles
        local drawn = ns.MapMarks.getDrawn()
        local isHovered = false
        for _, area in ipairs(drawn.areas) do
            isHovered = isHovered or area.note == "Somewhere here"
        end
        expectEqual(isHovered, true, "a circle answers the pointer")
        local entry = ns.Model.composeEntry(201, ns.Model.getPlayer())
        expectEqual(ns.Waypoints.getQuestPlace(entry), nil, "no waypoint to the exact place")
    end
)

test("rough: who drops the item is named as chosen, the chances only with chances", function()
    local ns, state = createAddon()
    addProfitData()
    setQuest(state, 301, false, { killObjective(12, 12), itemObjective(0, 4) })
    ns.Tracker.create()
    ns.Focus.set(301)
    ns.Drops.getZones = function()
        return { { sources = { { npcId = 5002, name = "Silverpine Wolf", chance = 0.25 } } } }
    end
    startSpoilers(ns, { objectives = "rough", drops = "names" })
    local marks = getMarks(ns.MapMarks.compose(1421), "objective")
    expectEqual(#marks > 0, true, "a rough mark")
    expectEqual(hasLine(marks[1], "Dropped by Silverpine Wolf"), true, "the creature named")
    expectEqual(hasLine(marks[1], "%"), false, "no chance")
    ns.Spoilers.setChoice("drops", "chances")
    expectEqual(hasLine(getMarks(ns.MapMarks.compose(1421), "objective")[1], "25%"), true, "with the chance")
    ns.Spoilers.setChoice("drops", "found")
    expectEqual(
        hasLine(getMarks(ns.MapMarks.compose(1421), "objective")[1], "Dropped by"),
        false,
        "none dropped it yet"
    )
    ns.Spoilers.getMemory().drops[7001] = { [5002] = true }
    expectEqual(
        hasLine(getMarks(ns.MapMarks.compose(1421), "objective")[1], "Dropped by Silverpine Wolf"),
        true,
        "once it dropped"
    )
    removeProfitData()
end)

test("found: only where the player saw the objective move on, said to be found; nothing before", function()
    local ns, state = createAddon()
    setQuest(state, 201, false, { killObjective(5, 12) })
    ns.Tracker.create()
    ns.Focus.set(201)
    startSpoilers(ns, { objectives = "found" })
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "objective"), 0, "nothing found yet: nothing drawn")
    local entry = ns.Model.composeEntry(201, ns.Model.getPlayer())
    expectEqual(ns.MapMarks.getShownStep(entry, ns.MapMarks.getSpoilers(true)).isHidden, true, "nothing on the minimap")
    ns.Spoilers.getMemory().found[201] =
        { [1] = { { zoneId = TIRISFAL, x = 60, y = 50 }, { zoneId = TIRISFAL, x = 61, y = 50.5 } } }
    local marks = getMarks(ns.MapMarks.compose(1420), "objective")
    expectEqual(#marks, 1, "one mark where it was found")
    expectEqual(hasLine(marks[1], "Found by you"), true, "said to be found")
    expectEqual(#marks[1].spawnPoints, 2, "each place found its spot")
    expectEqual(marks[1].spawnPoints[1].note, "Found by you", "and its spot's tooltip says so")
    expectEqual(ns.Spoilers.getMemory().found[201][1][1].north, nil, "the saved places are left as saved")
    ns.MapPins.create()
    ns.MapPins.refresh()
end)

test("hidden objectives draw nothing, on the map, the minimap or as a waypoint; the turn-in stays as chosen", function()
    local ns, state = createAddon()
    state.playerX, state.playerY = 0.6, 0.5
    setQuest(state, 201, false, { killObjective(5, 12) })
    ns.Tracker.create()
    ns.Focus.set(201)
    startSpoilers(ns, { objectives = "hidden" })
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "objective"), 0, "no objective's mark")
    local pending = ns.MapMarks.compose(1458)
    expectEqual(#pending == 1 and pending[1].isPending, true, "where it will be handed in, in grey")
    for _, shown in ipairs((ns.MinimapPins.compose(100))) do
        expectEqual(shown.data.questId ~= 201, true, "nothing of it on the minimap")
    end
    local entry = ns.Model.composeEntry(201, ns.Model.getPlayer())
    expectEqual(ns.Waypoints.getQuestPlace(entry), nil, "no waypoint")
    ns.Spoilers.setChoice("turnIn", "hidden")
    expectEqual(#ns.MapMarks.compose(1458), 0, "the grey ? held back too")
end)

test("the minimap: a rough quest is a dashed ring with its mark, no spawn icons", function()
    local ns, state = createAddon()
    state.playerX, state.playerY = 0.6, 0.5 -- on the first bandit spawn
    setQuest(state, 201, false, { killObjective(5, 12) })
    ns.Tracker.create()
    ns.Focus.set(201)
    startSpoilers(ns, { objectives = "rough" })
    local composed, spots, areas = ns.MinimapPins.compose(100)
    local rings = 0
    for _, area in ipairs(areas) do
        expectEqual(area.isRough, true, "only rings, no shapes and no walks")
        expectEqual(#area.triangles, 0, "no fill")
        rings = rings + 1
    end
    expectEqual(rings > 0, true, "a ring round where it is")
    expectEqual(#spots, 0, "no spawn icons")
    local hasPointer = false
    for _, shown in ipairs(composed) do
        hasPointer = hasPointer or shown.isKeptOnRim
    end
    expectEqual(hasPointer, true, "the followed quest still points the way, to its circle")
end)

test("quests to pick up: all, only givers met, none", function()
    local ns = createAddon()
    ns.Availability.prepare()
    local allCount = #getMarks(ns.MapMarks.compose(1420), "giver")
    expectEqual(allCount > 0, true, "givers in Guide")
    startSpoilers(ns, { pickup = "none" })
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "giver"), 0, "none")
    ns.Spoilers.setChoice("pickup", "met")
    local metCount = 0
    for _, mark in ipairs(getMarks(ns.MapMarks.compose(1420), "giver")) do
        expectEqual(mark.itemIcon == nil, false, "only quests no one gives (a dropped item's) need a drop or a kill")
        metCount = metCount + 1
    end
    ns.Spoilers.getMemory().met[9003] = true
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "giver") > metCount, true, "the giver met shows their quests")
end)

test("where to hand in: shown, once met, hidden", function()
    local ns, state = createAddon()
    setQuest(state, 201, true, { killObjective(12, 12) })
    startSpoilers(ns, { turnIn = "hidden" })
    expectEqual(#getMarks(ns.MapMarks.compose(1458), "turnIn"), 0, "hidden")
    ns.Spoilers.setChoice("turnIn", "met")
    expectEqual(#getMarks(ns.MapMarks.compose(1458), "turnIn"), 0, "not met yet")
    ns.Spoilers.getMemory().met[9002] = true
    expectEqual(#getMarks(ns.MapMarks.compose(1458), "turnIn"), 1, "met: the ?")
    local entry = ns.Model.composeEntry(201, ns.Model.getPlayer())
    expectEqual(ns.Waypoints.getQuestPlace(entry) ~= nil, true, "and the waypoint may lead there")
end)

test("the map's fog: no giver and no rough circle in land not explored, unless a hint showed it all", function()
    local ns, state = createAddon()
    setQuest(state, 201, false, { killObjective(5, 12) })
    ns.Tracker.create()
    ns.Focus.set(201)
    ns.Availability.prepare()
    local restore = fogEverything()
    startSpoilers(ns, { objectives = "rough", pickup = "all" })
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "giver"), 0, "no giver in fog")
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "objective"), 0, "no circle in fog")
    ns.Spoilers.giveHint(201, ns.Spoilers.HINT_EXACT)
    local marks = getMarks(ns.MapMarks.compose(1420), "objective")
    expectEqual(#marks > 0 and marks[1].isRough, nil, "the hint shows it exactly, fog or not")
    restore()
end)

test("Alt held over the world map shows everything there, once a peek, and nowhere else", function()
    local ns, state = createAddon()
    setQuest(state, 201, false, { killObjective(5, 12) })
    ns.Tracker.create()
    ns.Focus.set(201)
    startSpoilers(ns, { objectives = "hidden" })
    ns.MapPins.create()
    local key = ns.MapPins.getDataKey()
    local savedAlt, savedContainer = IsAltKeyDown, WorldMapFrame.ScrollContainer
    WorldMapFrame.ScrollContainer = {
        IsMouseOver = function()
            return true
        end,
    }
    IsAltKeyDown = function()
        return true
    end
    ns.MapHover.handleModifierChange("LALT", 1)
    expectEqual(ns.MapMarks.isPeeking(), true, "peeking")
    expectEqual(ns.MapPins.getDataKey() ~= key, true, "the map is drawn again for it")
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "objective") > 0, true, "the world map shows the objectives")
    expectEqual(#getMarks(ns.MapMarks.compose(1420, true), "objective"), 0, "the minimap does not")
    expectEqual(ns.Spoilers.getMemory().peeks, 1, "counted once")
    IsAltKeyDown = function()
        return false
    end
    ns.MapHover.handleModifierChange("LALT", 0)
    expectEqual(ns.MapMarks.isPeeking(), false, "let go: back as chosen")
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "objective"), 0, "held back again")
    IsAltKeyDown, WorldMapFrame.ScrollContainer = savedAlt, savedContainer
end)

test("a quest area's drop lines follow the drops choice: chances, names, those that dropped it, none", function()
    local ns = createAddon()
    local item = {
        type = "item",
        label = "Kraul Guano",
        text = "Kraul Guano: 0/12",
        isFinished = false,
        fulfilled = 0,
        required = 12,
    }
    ns.QuestState.isInLog = function()
        return true
    end
    ns.QuestState.getQuest = function()
        return { title = "Going, Going, Guano!", objectives = { item } }
    end
    ns.Location.getObjectiveTarget = function()
        return { itemId = 5175 }
    end
    ns.Drops.getZones = function()
        return {
            {
                sources = {
                    { npcId = 1, name = "Kraul Bat", chance = 0.09 },
                    { npcId = 2, name = "Greater Kraul Bat", chance = 0.08 },
                },
            },
        }
    end
    local lines
    local tooltip = {
        AddLine = function(_, text)
            lines[#lines + 1] = text
        end,
        AddDoubleLine = function(_, left, right)
            lines[#lines + 1] = left .. "|" .. right
        end,
    }
    local function read()
        lines = {}
        ns.MapHover.addDropLines(tooltip, 1109, 1)
        return table.concat(lines, "\n")
    end
    expectEqual(read():find("Kraul Bat|", 1, true) ~= nil, true, "Guide: with the chance")
    startSpoilers(ns, { drops = "names" })
    expectEqual(read():find("|", 1, true), nil, "names: no chance")
    expectEqual(read():find("Kraul Bat", 1, true) ~= nil, true, "but the name")
    ns.Spoilers.setChoice("drops", "found")
    expectEqual(read(), "", "found: none dropped it yet")
    ns.Spoilers.getMemory().drops[5175] = { [2] = true }
    expectEqual(read(), "   Greater Kraul Bat", "only the one that dropped it")
    ns.Spoilers.setChoice("drops", "hidden")
    expectEqual(read(), "", "hidden: nothing")
end)

test("rough circles: the same creatures give the same circle, whatever the quest or objective", function()
    local ns = createAddon()
    local places = ns.Location.getObjectiveInfo(201, "monster", 1)
    local first = ns.MapMarks.getRoughCircles(201, 1, places)
    local other = ns.MapMarks.getRoughCircles(9999, 3, places)
    expectEqual(#first > 0 and #first == #other, true, "as many circles")
    for index, circle in ipairs(first) do
        expectEqual(other[index].place.x, circle.place.x, "the same middle across")
        expectEqual(other[index].place.y, circle.place.y, "the same middle down")
        expectEqual(other[index].radiusYards, circle.radiusYards, "the same reach")
    end
end)

---@return table[] marks The world map's "!" marks, and the hints among them
local function getGivers(ns)
    local hints = {}
    local marks = getMarks(ns.MapMarks.compose(1420), "giver")
    for _, mark in ipairs(marks) do
        if mark.isHint then
            hints[#hints + 1] = mark
        end
    end
    return marks, hints
end

test("quests to pick up as hints: as All in explored land; in fog a faint mark off the spot, no giver named", function()
    local ns = createAddon()
    ns.Availability.prepare()
    local exact = getMarks(ns.MapMarks.compose(1420), "giver")
    startSpoilers(ns, { pickup = "hints" })
    local marks, hints = getGivers(ns)
    expectEqual(#hints, 0, "explored land (no fog kept): no hints")
    expectEqual(describeMarks(marks), describeMarks(exact), "the same marks as All, in the same places")
    local restore = fogEverything()
    ns.Spoilers.reset() -- (the fog read again)
    marks, hints = getGivers(ns)
    expectEqual(#hints > 0 and #hints == #marks, true, "all of it in fog: every quest a hint")
    for _, mark in ipairs(hints) do
        expectEqual(mark.itemIcon, nil, "no item's picture")
        expectEqual(mark.labels, nil, "no start labels")
        for _, line in ipairs(mark.lines) do
            expectEqual(line:find(" - ", 1, true), nil, "no giver named: " .. line)
        end
        expectEqual(hasLine(mark, "Somewhere near here"), true, "it says so")
        for _, other in ipairs(exact) do
            expectEqual(mark.x ~= other.x or mark.y ~= other.y, true, "never on a giver's own spot")
        end
    end
    local shared = 0
    for _, mark in ipairs(hints) do
        shared = math.max(shared, mark.questIds and #mark.questIds or 1)
    end
    expectEqual(shared > 1, true, "one giver's quests share their hint's mark")
    restore()
end)

test("quests to pick up as hints: shown in the map's fog, where All shows none", function()
    local ns = createAddon()
    ns.Availability.prepare()
    local restore = fogEverything()
    startSpoilers(ns, { pickup = "all", objectives = "rough" }) -- (something held back: the fog counts)
    expectEqual(#getMarks(ns.MapMarks.compose(1420), "giver"), 0, "All: no giver in fog")
    ns.Spoilers.setChoice("pickup", "hints")
    local _, hints = getGivers(ns)
    expectEqual(#hints > 0, true, "Hints: the hints show, so no quest is missed")
    restore()
end)

test("quests to pick up as hints: the Available tab names no giver and no spot for those in fog", function()
    local ns = createAddon()
    ns.Availability.prepare()
    startSpoilers(ns, { pickup = "hints" })
    local quests = ns.Availability.getQuests(TIRISFAL, {})
    local kept = ns.LogList.keepToPickUp(quests, "hints")
    for index, quest in ipairs(kept) do
        expectEqual(quest, quests[index], "explored land: each quest as it is")
    end
    local restore = fogEverything()
    ns.Spoilers.reset() -- (the fog read again)
    kept = ns.LogList.keepToPickUp(quests, "hints")
    expectEqual(#kept, #quests, "every quest kept")
    local hintedCount = 0
    for index, quest in ipairs(kept) do
        if quest.isPickupHinted then
            hintedCount = hintedCount + 1
            expectEqual(quest.starterName, nil, "no giver named")
            expectEqual(quest.distance, nil, "no distance")
            expectEqual(quest ~= quests[index], true, "a copy: the quest itself is left as it is")
        end
    end
    expectEqual(hintedCount > 0, true, "the quests starting in fog are hints")
    restore()
end)

test(
    "quests to pick up as hints: a quest's page in fog says where roughly, for a giver and for a dropped item",
    function()
        local ns = createAddon()
        ns.Availability.prepare()
        local restore = fogEverything()
        startSpoilers(ns, { pickup = "hints" })
        ns.Spoilers.reset() -- (the fog read again)
        local Canvas = getmetatable(ns.Widgets.createCanvas("OneMoreQuestHintPageTestCanvas", UIParent, 200, 100))
        local savedAddText, texts = Canvas.addText, {}
        Canvas.addText = function(self, text, ...)
            texts[#texts + 1] = tostring(text)
            return savedAddText(self, text, ...)
        end
        ns.Log.create()
        ns.MapDock.create()
        ns.MapDock.apply()
        ns.Log.toggle()
        for _, questId in ipairs({ 501, 519 }) do -- (a giver's quest; one from an item a creature drops)
            texts = {}
            local isFine, problem = pcall(ns.Log.showAvailable, questId)
            expectEqual(isFine, true, "quest " .. questId .. " drawn without an error: " .. tostring(problem))
            local page = table.concat(texts, "\n")
            expectEqual(
                page:find("Find who gives it", 1, true) ~= nil,
                true,
                "quest " .. questId .. ": the hint's step"
            )
            expectEqual(page:find("Deathguard Morris", 1, true), nil, "quest " .. questId .. ": no giver named")
            expectEqual(page:find("Roadside Bandit", 1, true), nil, "quest " .. questId .. ": no creature named")
        end
        Canvas.addText = savedAddText
        restore()
    end
)

---The north-west quarter of every map explored, the rest in fog, as the game answers spot by spot.
---@return function restore
local function fogAllButNorthWest()
    local saved = C_MapExplorationInfo
    C_MapExplorationInfo = {
        GetExploredMapTextures = function()
            return nil
        end,
        GetExploredAreaIDsAtPosition = function(_, position)
            local x, y = position:GetXY()
            return (x < 0.5 and y < 0.5) and { 1 } or nil
        end,
    }
    return function()
        C_MapExplorationInfo = saved
    end
end

test("quests to pick up as hints: one rule for the map and the list, for what is a hint", function()
    local ns = createAddon()
    ns.Availability.prepare()
    local restore = fogAllButNorthWest()
    startSpoilers(ns, { pickup = "hints" })
    ns.Spoilers.reset() -- (the fog read again)
    local fogged, explored = { zoneId = 85, x = 70, y = 70 }, { zoneId = 85, x = 20, y = 20 }
    local inside = { zoneId = 85, x = -1, y = -1 }
    expectEqual(ns.Spoilers.isPickupPlaceFogged(501, fogged), true, "a start in fog is kept back")
    expectEqual(ns.Spoilers.isPickupPlaceFogged(501, explored), false, "one in explored land is not")
    expectEqual(ns.Spoilers.isPickupPlaceFogged(501, inside), false, "nor one inside an instance")
    local function isHintedEverywhere(quest)
        local isHinted = ns.Spoilers.isPickupHinted(quest)
        expectEqual(ns.MapMarks.isGiverHinted(ns.Spoilers, quest), isHinted, "the map's answer is the same")
        local kept = ns.LogList.keepToPickUp({ quest }, "hints")[1]
        expectEqual(kept.isPickupHinted == true, isHinted, "and the list's")
        return isHinted
    end
    expectEqual(isHintedEverywhere({ questId = 501, places = { fogged } }), true, "every start in fog: a hint")
    expectEqual(isHintedEverywhere({ questId = 501, places = { fogged, explored } }), false, "one explored: as All")
    expectEqual(isHintedEverywhere({ questId = 501, places = { fogged, inside } }), false, "one in an instance: too")
    expectEqual(isHintedEverywhere({ questId = 501, places = {} }), false, "no place known: nothing to keep back")
    expectEqual(ns.MapMarks.isGiverHinted(nil, { questId = 501, places = { fogged } }), false, "nothing held back")
    -- The zone's own quests: the map draws as hints exactly those the list tells as hints
    local isListHinted = {}
    for _, quest in ipairs(ns.LogList.keepToPickUp(ns.Availability.getQuests(TIRISFAL, {}), "hints")) do
        isListHinted[quest.questId] = quest.isPickupHinted == true
    end
    local hintCount, exactCount = 0, 0
    for _, mark in ipairs(getMarks(ns.MapMarks.compose(1420), "giver")) do
        for _, questId in ipairs(mark.questIds or { mark.questId }) do
            expectEqual(
                isListHinted[questId],
                mark.isHint == true,
                "quest " .. questId .. ": a hint on both, or on neither"
            )
            hintCount, exactCount = hintCount + (mark.isHint and 1 or 0), exactCount + (mark.isHint and 0 or 1)
        end
    end
    expectEqual(hintCount > 0 and exactCount > 0, true, "the zone has both kinds to compare")
    ns.Spoilers.giveHint(501, ns.Spoilers.HINT_EXACT)
    expectEqual(isHintedEverywhere({ questId = 501, places = { fogged } }), false, "shown exactly by the hint ladder")
    restore()
end)

test(
    "quests to pick up as hints: the quest picked shows no drop's spawns, no walk, and the map slides to the hint",
    function()
        local ns = createAddon()
        ns.Availability.prepare()
        startSpoilers(ns, { pickup = "hints", drops = "names" })
        local saved = {
            selected = ns.Log.getSelectedAvailableQuestId,
            highlighted = ns.Log.getHighlightedAvailableQuestId,
            showQuestPlace = ns.MapDock.showQuestPlace,
            getShownZoneId = ns.MapDock.getShownZoneId,
            npc = LibQuestieDB.Npc.Get,
        }
        local selectedId = 519 -- (starts from an item a creature drops)
        ns.Log.getSelectedAvailableQuestId = function()
            return selectedId
        end
        ns.Log.getHighlightedAvailableQuestId = function()
            return selectedId
        end
        ns.MapMarksWorld.isForced = true
        local isFine, problem = pcall(function()
            expectEqual(
                type(ns.MapMarks.getKeptPickUpItemId(519, ns.Spoilers)),
                "number",
                "explored: the kept drawing's"
            )
            local restore = fogEverything()
            ns.Spoilers.reset() -- (the fog read again)
            expectEqual(ns.MapMarks.getKeptPickUpItemId(519, ns.Spoilers), nil, "in fog: no spawns in the kept drawing")
            for _, feature in ipairs(ns.MapMarks.composeFeatures(false)) do
                expectEqual(feature.questId ~= 519, true, "nor a feature for it")
            end
            -- Who gives the quest and who takes it in both walk about: neither walk is drawn for a hint
            selectedId = 501
            local finishedBy = ns.Database.getQuestField(501, "finishedBy")
            local walkers = {}
            for _, npcId in ipairs(ns.Location.getStarterNpcIds(501)) do
                walkers[npcId] = true
            end
            for _, npcId in ipairs(type(finishedBy) == "table" and finishedBy[1] or {}) do
                walkers[npcId] = true
            end
            LibQuestieDB.Npc.Get = function(id, field)
                if walkers[id] and field == "waypoints" then
                    return { [85] = { { { 20, 20 }, { 30, 25 } } } }
                end
                return saved.npc(id, field)
            end
            expectEqual(next(walkers) ~= nil, true, "the quest has someone to walk")
            expectEqual(#ns.MapMarks.getGiverPatrolLines(1420), 0, "in fog: no walk, the giver's nor the turn-in's")
            restore()
            ns.Spoilers.reset()
            expectEqual(#ns.MapMarks.getGiverPatrolLines(1420) > 0, true, "explored: the walks are drawn")
        end)
        ns.MapMarksWorld.isForced = nil
        ns.Log.getSelectedAvailableQuestId, ns.Log.getHighlightedAvailableQuestId = saved.selected, saved.highlighted
        LibQuestieDB.Npc.Get = saved.npc
        if not isFine then
            error(problem, 0)
        end
        -- The quest clicked in the list while the map shows another zone: the map slides to the hint, not the giver
        local restore = fogEverything()
        ns.Spoilers.reset()
        local shownPlace
        ns.MapDock.showQuestPlace = function(_, place)
            shownPlace = place
        end
        ns.MapDock.getShownZoneId = function()
            return 130
        end
        ns.Log.create()
        ns.MapDock.create()
        ns.MapDock.apply()
        ns.Log.showAvailable()
        isFine, problem = pcall(function()
            ns.LogActions.selectQuest(501)
            expectEqual(type(shownPlace), "table", "the map is turned to somewhere")
            for _, place in ipairs(ns.Location.getStarterPlaces(501)) do
                expectEqual(shownPlace.x ~= place.x or shownPlace.y ~= place.y, true, "never to the giver's own spot")
            end
        end)
        ns.MapDock.showQuestPlace, ns.MapDock.getShownZoneId = saved.showQuestPlace, saved.getShownZoneId
        restore()
        if not isFine then
            error(problem, 0)
        end
    end
)

test("quests to pick up as hints: a camp shares one hint, which tells the stretch of land and no more", function()
    local ns = createAddon()
    local first = ns.MapMarks.getHintPlace({ zoneId = 85, x = 61, y = 52 })
    local second = ns.MapMarks.getHintPlace({ zoneId = 85, x = 68.5, y = 58 })
    expectEqual(first.x == second.x and first.y == second.y, true, "two givers of one stretch: the same spot")
    expectEqual(first.x > 60 and first.x < 70 and first.y > 50 and first.y < 60, true, "inside the stretch")
    local third = ns.MapMarks.getHintPlace({ zoneId = 85, x = 71, y = 52 })
    expectEqual(third.x > 70 and third.x < 80, true, "the next stretch has its own")
    local edge = ns.MapMarks.getHintPlace({ zoneId = 85, x = 100, y = 100 })
    expectEqual(edge.x < 100 and edge.y < 100, true, "a place on the map's edge: inside the last stretch")
    local place = { zoneId = 85, x = 61, y = 52 }
    expectEqual(ns.MapMarks.getHintPlace(place), ns.MapMarks.getHintPlace(place), "the same table for the same place")
end)

test(
    "quests to pick up as hints: the minimap's hint is headed as the world map's, its \"!\" faint by its alpha",
    function()
        local ns = createAddon()
        ns.Availability.prepare()
        local restore = fogEverything()
        startSpoilers(ns, { pickup = "hints" })
        ns.Spoilers.reset() -- (the fog read again)
        local hintCount = 0
        for _, shown in ipairs((ns.MinimapPins.compose(100))) do
            local mark = shown.data
            if mark.kind == "giver" and mark.isHint then
                hintCount = hintCount + 1
                expectEqual(mark.lines[1], "Somewhere near here", "headed by where, roughly")
                expectEqual(#mark.lines, #mark.questIds + 1, "then a line for each quest")
                expectEqual(ns.MapMarks.getQuestLineOffset(mark), 1, "its quests' lines told from the heading")
            end
        end
        expectEqual(hintCount > 0, true, "the minimap has hints")
        ns.MapPins.create()
        ns.MapMarks.draw(WorldMapFrame)
        local pool = ns.MapMarksState.pools.marks
        for index = 1, #pool do -- (the tests' pictures keep nothing: these note the alpha they are given)
            pool[index].bang.SetAlpha = function(self, alpha)
                self.givenAlpha = alpha
            end
        end
        ns.MapMarks.draw(WorldMapFrame)
        local faintCount = 0
        for index = 1, pool.usedCount do
            local mark = pool[index].mark
            if mark and mark.kind == "giver" and not mark.itemIcon then
                local alpha = pool[index].bang.givenAlpha
                expectEqual(alpha, mark.isHint and 0.6 or 1, 'a hint\'s "!" faint, the others whole')
                faintCount = faintCount + (mark.isHint and 1 or 0)
            end
        end
        expectEqual(faintCount > 0, true, "the world map has hints drawn")
        restore()
    end
)

test("quests to pick up as hints: the list keeps the same copies from one asking to the next", function()
    local ns = createAddon()
    ns.Availability.prepare()
    local restore = fogEverything()
    startSpoilers(ns, { pickup = "hints" })
    ns.Spoilers.reset() -- (the fog read again)
    local quests = ns.Availability.getQuests(TIRISFAL, {})
    local first, second = ns.LogList.keepToPickUp(quests, "hints"), ns.LogList.keepToPickUp(quests, "hints")
    local hintedCount = 0
    for index, quest in ipairs(first) do
        if quest.isPickupHinted then
            hintedCount = hintedCount + 1
            expectEqual(second[index], quest, "the same copy")
            expectEqual(second[index].places, quest.places, "with the same places, for what is kept by them")
        end
    end
    expectEqual(hintedCount > 0, true, "some are hints")
    ns.Spoilers.giveHint(501, ns.Spoilers.HINT_ZONE) -- (something found or chosen: worked out again)
    local third = ns.LogList.keepToPickUp(quests, "hints")
    for index, quest in ipairs(first) do
        if quest.isPickupHinted then
            expectEqual(third[index] ~= quest, true, "a new copy once what is told may have changed")
        end
    end
    restore()
end)
