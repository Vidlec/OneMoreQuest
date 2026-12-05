local _, ns = ...
local CreateFrame = ns.CreateFrame -- (Core: frames made inside an open gamepad window)

-- The quest log window: a quest's To do list, on its page. Where each objective is done (Spoiled.composeWhere: as
-- much as the Spoilers choices let tell), where a quest's item drops, the event to wait for, and the turn-in.
local Log = ns.Log
local Style, State, Actions = ns.LogStyle, ns.LogState, ns.LogActions
local List, QuestPage, QuestsTab, AvailableTab, SettingsView, Window =
    ns.LogList, ns.LogQuestPage, ns.LogQuestsTab, ns.LogAvailableTab, ns.LogSettingsView, ns.LogWindow
local COLORS, DOT, PADDING = Style.COLORS, Style.DOT, Style.PADDING
local Spoiled = QuestPage.Spoiled
local CHECKBOX_IMAGE, CHECKBOX_SIZE, CHECKBOX_TICK, TO_DO_LEAD =
    QuestPage.CHECKBOX_IMAGE, QuestPage.CHECKBOX_SIZE, QuestPage.CHECKBOX_TICK, QuestPage.TO_DO_LEAD
local addHeading, addStepLine, composePlaceLine =
    QuestPage.addHeading, QuestPage.addStepLine, QuestPage.composePlaceLine

---Where each objective of a quest is found, and for an item bought, made or gathered, its ways to get it.
---@return { objective: table, place: table?, distance: number?, sourceText: string?, ways: ItemWay[]? }[] details In
---the quest's order
local function composeObjectiveDetails(entry)
    local details, typeIndexes = {}, {}
    local position = ns.Geometry.getPlayerPosition()
    for _, objective in ipairs(entry.objectives) do
        typeIndexes[objective.type] = (typeIndexes[objective.type] or 0) + 1
        local stillNeeded = objective.required
                and objective.required > 0
                and math.max(objective.required - (objective.fulfilled or 0), 0)
            or nil
        local places, sourceText, otherwiseItemId =
            ns.Location.getObjectiveInfo(entry.questId, objective.type, typeIndexes[objective.type], objective.label)
        local ways = otherwiseItemId and ns.Location.getWaysToGet(otherwiseItemId, stillNeeded) or nil
        local distance, _, place = ns.Geometry.getNearest(places, position, ns.Database.getUiMapId)
        -- For an item that drops, how often: the chance of its likeliest source, the one worth hunting
        -- For an item that drops: where, zone by zone, each creature with its chance (Drops)
        local zones
        local target = objective.type == "item"
            and ns.Location.getObjectiveTarget(entry.questId, "item", typeIndexes.item)
        if target and target.itemId then
            zones = ns.Drops.getZones(target.itemId)
        end
        details[#details + 1] = {
            objective = objective,
            place = place or places[1],
            distance = distance,
            sourceText = sourceText,
            ways = ways and #ways > 0 and ways or nil,
            isGotOtherwise = ways ~= nil and #ways > 0,
            zones = zones and #zones > 0 and zones or nil,
            itemId = target and target.itemId or otherwiseItemId,
            stillNeeded = stillNeeded,
        }
    end
    return details
end

---The game's tooltip over an objective with no place: what the quest itself says, in the player's language when a
---translation addon gives it, and why there is no mark.
function QuestPage.showQuestWords(button, data)
    local words = ns.QuestState.getObjectivesText(data.questId) -- (the words the page has under "What it asks")
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(data.title or "", 1, 1, 1)
    if words then
        GameTooltip:AddLine(ns.L("The quest says"), 0.6, 0.6, 0.6)
        GameTooltip:AddLine(words, 1, 0.82, 0, true)
    else
        GameTooltip:AddLine(ns.L("The quest says nothing about where"), 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(
        ns.L("Its place is not in the quest database, so it has no mark on the map."),
        0.6,
        0.6,
        0.6,
        true
    )
    GameTooltip:Show()
end

local function showZonesTooltip(button, entry)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    ns.MapDock.addZonesToTooltip(GameTooltip, entry)
    GameTooltip:Show()
end

---The tooltip follows the click: the arrow moves to the zone now on the map. Turning the map draws the page
---again, which gives the quest a fresh entry, so the quest is known by its number; and once more on the next
---frame, after that drawing.
local function handleZonesClick(entry)
    local questId = entry.questId
    ns.MapDock.showNextQuestZone(entry)
    local function refreshTooltip()
        local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
        if owner and type(owner.data) == "table" and owner.data.questId == questId then
            showZonesTooltip(owner, owner.data)
        end
    end
    refreshTooltip()
    if C_Timer then
        C_Timer.After(0, refreshTooltip)
    end
end

local dropFolds = {} -- [fold key] = true while a folded part of a drop list is open

local function toggleDropFold(key)
    dropFolds[key] = not dropFolds[key] or nil
    Log.refresh()
end

---@return table? place Where to look first in one of an item's zones: its nearest place there with a known spot
local function getDropZonePlace(zone)
    local _, _, place = ns.Geometry.getNearest(zone.places, ns.Geometry.getPlayerPosition(), ns.Database.getUiMapId)
    if place then
        return place
    end
    for _, zonePlace in ipairs(zone.places) do
        if zonePlace.x >= 0 then
            return zonePlace
        end
    end
    return zone.places[1]
end

local composeDropZoneLines
do
    local MAX_OPEN_DROP_ZONES = 4 -- zones listed before the rest fold away
    local MAX_ZONE_CREATURES = 2 -- creatures listed in a zone before "+ N more here"

    ---A quiet link that opens or folds a part of a drop list.
    ---@return table line
    local function composeFoldLine(link, key, afterText, spaceBefore, indent)
        return {
            link = link,
            afterText = afterText,
            handleClick = toggleDropFold,
            data = key,
            isQuiet = true,
            spaceBefore = spaceBefore,
            indent = indent,
        }
    end

    ---Puts a fold ("+ 4 more here") after the creatures named: on a line of its own, or when terse, on the last one's.
    local function addFoldAfter(lines, fold, isTerse)
        local last = lines[#lines]
        if isTerse and last and not last.link then
            last.link, last.handleClick, last.data, last.isQuiet = fold.link, fold.handleClick, fold.data, true
        else
            lines[#lines + 1] = fold
        end
    end

    ---The one zone an item drops in, to click: "in <zone> x, y", or the dungeon it is inside.
    ---@param isTerse boolean? Under the To do's "Hunt", which says "in": the place alone (a dungeon's still says so)
    ---@return table line
    local function composeOneZoneLine(zone, data, handleClick, isTerse)
        local place = data.place
        local insideText = place and place.dungeonName and ns.L("Inside %s, entrance in", place.dungeonName)
        return {
            text = insideText or (not isTerse and ns.L("in") or nil),
            link = zone.name .. (place and place.x >= 0 and string.format(" %d, %d", place.x, place.y) or ""),
            handleClick = handleClick,
            data = data,
        }
    end

    ---The line over several zones: how many creatures it drops from, in how many zones. Terse under the To do's
    ---"Hunt", which says the rest: "32 creatures in 2 zones".
    ---@return table line
    local function composeDropHeading(zones, getSources, isTerse)
        local creatureNames, creatureCount = {}, 0
        for _, zone in ipairs(zones) do
            for _, source in ipairs(getSources(zone)) do
                if not creatureNames[source.name] then
                    creatureNames[source.name], creatureCount = true, creatureCount + 1
                end
            end
        end
        if creatureCount == 0 then
            return { text = ns.Lp(#zones, "In %d zone", "In %d zones") }
        elseif isTerse then
            return { text = ns.Lp(creatureCount, "%d creature in %d zones", "%d creatures in %d zones", #zones) }
        end
        return {
            text = ns.Lp(
                creatureCount,
                "Drops from %d creature in %d zones",
                "Drops from %d creatures in %d zones",
                #zones
            ),
        }
    end

    ---@return string[] facts A zone's levels, and whether the player is there, the map shows it, or it is a dungeon
    local function composeZoneFacts(zone, shownZoneId)
        local facts = {}
        if zone.minLevel then
            facts[#facts + 1] = ns.Widgets.formatLevels(zone.minLevel, zone.maxLevel, ns.Widgets.PARCHMENT_SHADE)
        end
        if zone.isPlayerZone then
            facts[#facts + 1] = ns.L("you are here")
        elseif zone.zoneId == shownZoneId then
            facts[#facts + 1] = ns.L("on the map")
        end
        return facts
    end

    ---@return string? afterText After a zone's name: a dungeon's swirl, then its levels in their colours and where the
    ---player stands ("· levels 29-31 · you are here")
    local function composeZoneAfterText(zone, shownZoneId)
        local facts = composeZoneFacts(zone, shownZoneId)
        local swirl = zone.isDungeon and (ns.Widgets.getDungeonMarkup() .. " ") or ""
        if #facts == 0 then
            return zone.isDungeon and swirl or nil
        end
        return swirl .. DOT:gsub("^ ", "") .. table.concat(facts, DOT)
    end

    ---The zones past the first few, folded into one line that names them.
    ---@return table line
    local function composeMoreZonesLine(fittingZones, firstIndex, moreKey)
        local names = {}
        for restIndex = firstIndex, #fittingZones do
            names[#names + 1] = fittingZones[restIndex].name
        end
        local count = #fittingZones - MAX_OPEN_DROP_ZONES
        return composeFoldLine(ns.Lp(count, "+ %d more zone", "+ %d more zones"), moreKey, table.concat(names, ", "), 5)
    end

    ---Where an item drops, as lines for addStepLine. In one zone: each creature with its chance behind a dot in
    ---the colour of its spawn points on the map, then the zone to click. In several: zone by zone, in the order
    ---worth going (Drops.getZones), each zone a link with its levels, its likeliest creatures under it; the
    ---rest of the zones, and the zones for much higher levels, folded into a line each.
    ---@param zones DropZone[]
    ---@param foldKey string Names this list's folds, so each quest's stay as left
    ---@param options { handleClick: function, quest: table?, questId: number?, objectiveShade: number?, isByCreature: boolean?, isTerse: boolean? }
    ---isTerse: under the To do's "Hunt", which says the rest: no "Drops from" before the creatures
    ---@return table[] lines
    function composeDropZoneLines(zones, foldKey, options)
        local lines = {}
        local isByCreature = options.isByCreature ~= false
        -- (Spoilers: with names only, no chances; with "found", only the creatures that dropped it for the player; a
        -- rough area, no spots; objectives found or hidden, no zones at all)
        local view = options.view
        local function getSources(zone)
            return view and Spoiled.keepSources(zone.sources, view, options.itemId) or zone.sources
        end
        local function getDotColor(source)
            if view and view.drops ~= "names" and view.drops ~= "chances" then
                return nil -- (the map colours a creature's places only where drops are named: no square to match)
            end
            return ns.MapMarks.getShadeColor(
                isByCreature and source.shade or options.objectiveShade,
                options.questId or (options.quest and options.quest.questId)
            )
        end
        local function getClickData(zone)
            -- (a rough area: the map turns to the zone, not to a spot in it)
            return {
                zone = zone,
                place = not (view and view.isRough) and getDropZonePlace(zone) or nil,
                quest = options.quest,
                questId = options.questId,
            }
        end
        local function formatSource(source)
            return source.name
                .. (
                    source.chance
                        and not (view and view.isChanceHidden)
                        and (DOT .. ns.Drops.formatChance(source.chance))
                    or ""
                )
        end
        local function addCreatures(zone, indent, firstPrefix)
            local zoneKey = foldKey .. ":" .. zone.zoneId
            local isOpen = dropFolds[zoneKey]
            local sources = getSources(zone)
            for index, source in ipairs(sources) do
                if index > MAX_ZONE_CREATURES and not isOpen then
                    local fold = composeFoldLine(
                        ns.Lp(#sources - MAX_ZONE_CREATURES, "+ %d more here", "+ %d more here"),
                        zoneKey,
                        nil,
                        nil,
                        indent + 14
                    )
                    addFoldAfter(lines, fold, options.isTerse)
                    return
                end
                -- The first creature after its lead ("Drops from %s"), the next ones after "or"
                local text = firstPrefix and ns.L(index == 1 and firstPrefix or "or %s", formatSource(source))
                    or formatSource(source)
                lines[#lines + 1] = { text = text, dotColor = getDotColor(source), indent = indent }
            end
            if isOpen then
                lines[#lines + 1] = composeFoldLine(ns.L("Show fewer"), zoneKey, nil, nil, indent + 14)
            end
        end

        local areZonesHidden = view and view.areZonesHidden
        if #zones == 1 and options.isTerse and not areZonesHidden then
            -- Terse: the zone first ("in" said by the To do's "Hunt"), its creatures under it
            lines[1] = composeOneZoneLine(zones[1], getClickData(zones[1]), options.handleClick, true)
            lines[1].afterText = composeZoneAfterText(zones[1], ns.MapDock.getShownZoneId())
            addCreatures(zones[1], 10)
            return lines
        end
        if #zones == 1 then
            addCreatures(zones[1], 0, not options.isTerse and "Drops from %s" or nil)
            if not areZonesHidden then
                lines[#lines + 1] = composeOneZoneLine(zones[1], getClickData(zones[1]), options.handleClick)
            end
            return lines
        end
        if areZonesHidden then
            return Spoiled.composeCreatureLines(zones, getSources, formatSource, getDotColor)
        end

        lines[1] = composeDropHeading(zones, getSources, options.isTerse)
        local shownZoneId = ns.MapDock.getShownZoneId()
        local function addZone(zone)
            lines[#lines + 1] = {
                link = zone.name,
                afterText = composeZoneAfterText(zone, shownZoneId),
                handleClick = options.handleClick,
                data = getClickData(zone),
                spaceBefore = 5,
            }
            addCreatures(zone, 10)
        end
        local fittingZones, highZones = {}, {}
        for _, zone in ipairs(zones) do
            table.insert(zone.isTooHigh and highZones or fittingZones, zone)
        end
        local moreKey, highKey = foldKey .. ":more", foldKey .. ":high"
        for index, zone in ipairs(fittingZones) do
            if index > MAX_OPEN_DROP_ZONES and not dropFolds[moreKey] then
                lines[#lines + 1] = composeMoreZonesLine(fittingZones, index, moreKey)
                break
            end
            addZone(zone)
        end
        if dropFolds[moreKey] then
            lines[#lines + 1] = composeFoldLine(ns.L("Show fewer zones"), moreKey, nil, 5)
        end
        if #highZones == 0 then
            return lines
        end
        if dropFolds[highKey] then
            for _, zone in ipairs(highZones) do
                addZone(zone)
            end
            lines[#lines + 1] = composeFoldLine(ns.L("Hide zones for higher levels"), highKey, nil, 5)
        else
            local lowest = highZones[1].minLevel
            lines[#lines + 1] = composeFoldLine(
                ns.Lp(#highZones, "+ %d zone for higher levels", "+ %d zones for higher levels"),
                highKey,
                lowest and ns.L("(levels %d+)", lowest) or nil,
                3
            )
        end
        return lines
    end
end

---Turns the map to where an objective is done, the place in the middle when the map is zoomed in, and
---remembers the zone: the map returns there whenever the quest is chosen later.
---@param target { questId: number, place: table?, zone: DropZone? }
local function showObjectivePlace(target)
    local place = target.place
    local zoneId = target.zone and target.zone.zoneId or place and (place.mapZoneId or place.groupZoneId)
    if not zoneId then
        return
    end
    ns.settings.cycledQuestZones[target.questId] = zoneId
    ns.MapDock.showQuestPlace(place and (place.mapZoneId or place.groupZoneId) or zoneId, place)
end

-- What the Spoilers choices let the To do list tell of where things are (Spoiled.view, composed with the page)

---@return table[] sources The creatures (and objects) that drop an item that may be named: all of them with names or
---chances; with "found", those that dropped it for the player; none when hidden
function Spoiled.keepSources(sources, view, itemId)
    if view.drops == "names" or view.drops == "chances" or not view.drops then
        return sources
    end
    local kept = {}
    for _, source in ipairs(view.drops == "found" and itemId and sources or {}) do
        if ns.Spoilers.hasSeenDrop(itemId, source.npcId or source.objectId) then
            kept[#kept + 1] = source
        end
    end
    return kept
end

---@return string? text An objective's source in words ("Drops from ..."), as the drops choice lets it be told; how
---to buy, make or gather an item is no spoiler and stays
function Spoiled.keepSourceText(detail, view)
    if detail.isGotOtherwise or not detail.sourceText or view.drops == "names" or view.drops == "chances" then
        return detail.sourceText
    end
    if view.drops == "found" and detail.itemId and ns.Spoilers.hasSeenDrop(detail.itemId) then
        return detail.sourceText
    end
    return nil
end

local MAX_NAMED_CREATURES = 4

---The creatures an item drops from, each once, with no zones: for objectives whose places are held back.
---@return table[] lines
function Spoiled.composeCreatureLines(zones, getSources, formatSource, getDotColor)
    local lines, isNamed, count = {}, {}, 0
    for _, zone in ipairs(zones) do
        for _, source in ipairs(getSources(zone)) do
            if not isNamed[source.name] then
                isNamed[source.name], count = true, count + 1
                if count <= MAX_NAMED_CREATURES then
                    lines[#lines + 1] = {
                        text = ns.L(count == 1 and "Drops from %s" or "or %s", formatSource(source)),
                        dotColor = getDotColor(source),
                    }
                end
            end
        end
    end
    if count > MAX_NAMED_CREATURES then
        local last = lines[#lines]
        last.text = last.text .. ns.Lp(count - MAX_NAMED_CREATURES, " and %d more", " and %d more")
    end
    return lines
end

---A zone named without a spot in it, as a link that turns the map to the zone: a rough area.
---@return table line
function Spoiled.composeZoneLine(questId, zoneId, prefix)
    return {
        text = prefix,
        link = ns.Database.getZoneName(zoneId) or ns.L("Unknown location"),
        handleClick = showObjectivePlace,
        data = { questId = questId, zone = { zoneId = zoneId } },
    }
end

local MAX_FOUND_PLACES = 3 -- the places found listed under an objective, the newest first

---@return table[] lines Where the player saw an objective move on, newest first, each a place to click; or the
---words saying they have not found any yet
function Spoiled.composeFoundLines(questId, objectiveIndex)
    local found = ns.Spoilers.getFoundPlaces(questId, objectiveIndex)
    if #found == 0 then
        return { ns.L("You have not found any yet") }
    end
    local lines = {}
    for index = #found, math.max(#found - MAX_FOUND_PLACES + 1, 1), -1 do
        local spot = found[index]
        local place = {
            mapZoneId = spot.zoneId,
            groupZoneId = spot.zoneId,
            x = math.floor(spot.x + 0.5),
            y = math.floor(spot.y + 0.5),
        }
        lines[#lines + 1] = composePlaceLine(place, {
            suffix = ns.L("found by you"),
            handleClick = showObjectivePlace,
            data = { questId = questId, place = place },
        })
    end
    if #found > MAX_FOUND_PLACES then
        lines[#lines + 1] = ns.Lp(#found - MAX_FOUND_PLACES, "and %d more place", "and %d more places")
    end
    return lines
end

---Where an objective is, as the objectives choice lets it be told: exactly (as in Guide), its zone alone (rough),
---the places the player found (found), or nothing but its source; a hint's first step adds the zone.
---@param zoneId number? The zone of the objective's places, when known
---@param exactLine table? The place as Guide tells it, for "exact"
---@return table lines For addLine: texts and lines, each under the objective
function Spoiled.composeWhere(view, questId, objectiveIndex, sourceText, zoneId, exactLine)
    if view.objectives == "exact" then
        return { exactLine or sourceText }
    end
    local lines = {}
    if view.objectives == "rough" and zoneId then
        lines[1] =
            Spoiled.composeZoneLine(questId, zoneId, sourceText and (sourceText .. DOT:gsub(" $", "")) or ns.L("in"))
        return lines
    end
    lines[1] = sourceText
    if view.objectives == "found" then
        for _, line in ipairs(Spoiled.composeFoundLines(questId, objectiveIndex)) do
            lines[#lines + 1] = line
        end
    end
    if zoneId and view.hint >= ns.Spoilers.HINT_ZONE then
        lines[#lines + 1] = Spoiled.composeZoneLine(questId, zoneId, ns.L("Somewhere in"))
    end
    return lines
end

-- The page's To do list: each objective, and under it a ledger of the ways to do it, one a row: the game's icon for
-- the way and its word (Hunt, Buy, Make, Gather, Kills, Where...), then what it says. Then the event to wait for, and
-- the turn-in.
local addToDo
do
    local TEXT_LEFT = PADDING + TO_DO_LEAD -- the list's text, after its checkboxes
    local KEY_WIDTH = 58 -- a ledger row's key: the way's icon and its word, before what the row says
    local WAY_ICON_SIZE = 14
    local LEDGER_GAP = 4 -- between a to-do's line and its ledger
    local EARLIER_COLOR, LUCKY_COLOR, UNLUCKY_COLOR, TO_GO_COLOR =
        { 0.62, 0.55, 0.4 }, { 0.25, 0.62, 0.25 }, { 0.75, 0.25, 0.16 }, { 0.42, 0.36, 0.25 }
    -- Each way of doing an objective: its word, and the game's own icon for it (its cursors and minimap marks). A
    -- profession's badge stands for "Make" when the profession is known (Crafting.PROFESSION_ATLASES).
    local WAYS = {
        hunt = { word = "Hunt", atlas = "crosshair_attack_32" },
        kill = { word = "Kill", atlas = "crosshair_attack_32" },
        loot = { word = "Loot", atlas = "crosshair_lootall_32" },
        use = { word = "Use", atlas = "crosshair_interact_32" },
        buy = { word = "Buy", atlas = "crosshair_buy_32" },
        make = { word = "Make", atlas = "professions-icon-crafter" },
        gather = { word = "Gather", atlas = "crosshair_gatherherbs_32" },
        mine = { word = "Mine", atlas = "crosshair_mine_32" },
        auction = { word = "Auction", atlas = "auctioneer" },
        bank = { word = "Bank", atlas = "banker" },
        -- Plain lines under the objective, no key: a place to click, a kill bar, say enough of themselves
        kills = {},
        at = {},
        where = {},
        also = {},
    }

    -- The game's icons fill their squares unevenly: a profession's badge is a full disc, a cursor's bag or sword covers
    -- half its square and sits off its middle. Each is drawn at a size that makes them look alike, and moved so its art
    -- is centred: scale, then the art's offset from the middle (a share of the size). Measured from the game's art at
    -- 1.60.1: the share of its square each covers (sized to cover about 0.6 of it, between 0.85 and 1.2 times), and the
    -- middle of what it covers.
    local ICON_FITS = {
        ["crosshair_attack_32"] = { 1.2, 0, 0.03 },
        ["crosshair_lootall_32"] = { 1.05, -0.05, -0.06 },
        ["crosshair_interact_32"] = { 1, -0.06, -0.06 },
        ["crosshair_buy_32"] = { 1.07, -0.11, 0 },
        ["crosshair_gatherherbs_32"] = { 1, -0.03, -0.03 },
        ["crosshair_mine_32"] = { 1, -0.02, 0 },
        ["auctioneer"] = { 0.96, 0, 0 },
        ["banker"] = { 0.98, 0, 0.02 },
        ["mobile-inscription"] = { 1.2, 0, 0 },
        ["mobile-cooking"] = { 1.2, 0, 0 },
        ["mobile-fishing"] = { 1.2, 0, 0 },
        ["mobile-mining"] = { 1.13, 0, 0 },
        ["mobile-alchemy"] = { 1.1, 0, 0 },
        ["mobile-blacksmithing"] = { 0.91, 0, 0 },
        ["mobile-firstaid"] = { 0.85, 0, 0 },
        ["mobile-enchanting"] = { 0.85, 0, 0 },
        ["mobile-skinning"] = { 0.85, 0, 0 },
    }
    local AS_DRAWN = { 1, 0, 0 }

    ---@class LedgerRow
    ---@field way string A key of WAYS
    ---@field atlas string? The row's own icon in place of the way's (a profession's badge)
    ---@field lines (string|table)[] What the row says, one under the other: texts, or lines for addStepLine
    ---@field wideLines (string|table)[]? More of it under the key, the line's full width (Hunt's zones)
    ---@field progress table? A kill bar under the lines (KillCounter.getProgress)

    local function getTextWidth()
        return State.detail.width - 2 * PADDING - TO_DO_LEAD
    end

    ---One line in a ledger row's value, in small print: a text, or a line for addStepLine (a place to click).
    ---@return number y Below it
    local function addValueLine(y, line, left, width)
        if type(line) == "table" then
            line.font = line.font or "GameFontHighlightSmall"
            return y + addStepLine(y, line, left, width) + 2
        elseif line and line ~= "" then
            return y
                + State.detail:addText(
                    line,
                    left,
                    y,
                    { font = "GameFontHighlightSmall", color = COLORS.softInk, width = width }
                )
                + 2
        end
        return y
    end

    ---@return string text Under a kill bar: the kills, the drops collected before counting began, who shares the
    ---loot, the kills still to go
    local function composeKillText(progress, textColor)
        local parts = { ns.KillCounter.formatKills(progress, DOT) }
        if (progress.earlierDrops or 0) > 0 then
            parts[#parts + 1] = ns.Lp(progress.earlierDrops, "%d collected earlier", "%d collected earlier")
        end
        if (progress.sharerCount or 1) > 1 then
            -- The drops go round between those who need them: the kills to go are for a turn of theirs each
            parts[#parts + 1] = ns.L("loot shared by %d", progress.sharerCount)
        end
        if progress.remaining >= 0.5 then
            parts[#parts + 1] = ns.Profit.formatEstimateSign(textColor)
                .. " "
                .. ns.Lp(math.floor(progress.remaining + 0.5), "%d kill to go", "%d kills to go")
        end
        return table.concat(parts, DOT)
    end

    ---Kills for a dropped item: a bar the kills fill, a gold line where an average player would be for the drops
    ---got, and a faint part for what is still to come.
    ---@return number y Below the bar and its words
    local function addKillBar(y, progress, left, width)
        local earlierKills = progress.earlierKills or 0
        local total = earlierKills + math.max(progress.expected, progress.kills) + progress.remaining
        if total <= 0 then
            return y
        end
        local top, height = y + 2, 9
        local isUnlucky = progress.isUnlucky
        -- Drops collected before counting began: a muted start, as long as their kills would be on average; then
        -- the kills, and the kills still to go
        local innerLeft, innerTop, inner, innerHeight = State.detail:addStatBar(left, top, width, height, {
            { share = earlierKills / total, color = EARLIER_COLOR },
            { share = progress.kills / total, color = isUnlucky and UNLUCKY_COLOR or LUCKY_COLOR },
            { share = progress.remaining / total, color = TO_GO_COLOR },
        })
        if (progress.drops or 0) > 0 then
            -- Where an average player would be for the drops got
            local mark = State.detail:addImage(
                innerLeft + inner * (earlierKills + progress.expected) / total - 1,
                innerTop - 2,
                2,
                innerHeight + 4,
                "Interface\\Buttons\\WHITE8X8",
                nil,
                nil,
                3
            )
            mark:SetVertexColor(COLORS.gold[1], COLORS.gold[2], COLORS.gold[3])
        end
        local textColor = isUnlucky and COLORS.warning or COLORS.softInk
        local textHeight = State.detail:addText(
            composeKillText(progress, textColor),
            left,
            top + height + 2,
            { font = "GameFontHighlightSmall", color = textColor, width = width }
        )
        return top + height + 4 + (type(textHeight) == "number" and textHeight or 12) + 2
    end

    ---One ledger row: the way's icon and its word in the key, what the row says beside it.
    ---@param row LedgerRow
    ---@return number y Below it
    local function addLedgerRow(y, row)
        local way = WAYS[row.way]
        local top, left, width = y, TEXT_LEFT, getTextWidth()
        if way.word then
            -- The word on the value's line; the icon centred on the word as the font draws it (its height differs
            -- from one client and language to another)
            local wordHeight = State.detail:addText(
                ns.L(way.word),
                TEXT_LEFT + WAY_ICON_SIZE + 3,
                y,
                { font = "GameFontHighlightSmall", color = COLORS.brown, isSingleLine = true }
            )
            local atlas = row.atlas or way.atlas
            local fit = ICON_FITS[atlas] or AS_DRAWN
            local size = math.floor(WAY_ICON_SIZE * fit[1] + 0.5)
            local middleX, middleY = TEXT_LEFT + WAY_ICON_SIZE / 2, y + (tonumber(wordHeight) or WAY_ICON_SIZE) / 2
            local iconLeft = math.floor(middleX - size / 2 + fit[2] * size + 0.5)
            local iconTop = math.floor(middleY - size / 2 + fit[3] * size + 0.5)
            State.detail:addIcon(iconLeft, iconTop, size, { atlas = atlas })
            left, width = TEXT_LEFT + KEY_WIDTH, getTextWidth() - KEY_WIDTH
        end
        for _, line in ipairs(row.lines or {}) do
            y = addValueLine(y, line, left, width)
        end
        if row.wideLines and #row.wideLines > 0 then
            y = math.max(y, top + WAY_ICON_SIZE + 2) -- (under the key's icon)
            left, width = TEXT_LEFT, getTextWidth()
            for _, line in ipairs(row.wideLines) do
                y = addValueLine(y, line, left, width)
            end
        end
        if row.progress then
            y = addKillBar(y, row.progress, left, width)
        end
        return (way.word and math.max(y, top + WAY_ICON_SIZE + 2) or y) + 1
    end

    ---@param rows LedgerRow[]
    ---@return number y Below the ledger
    local function addLedger(y, rows)
        if next(rows) ~= nil then
            y = y + LEDGER_GAP -- (room under the line it belongs to: the rows' icons stand taller than their text)
        end
        for _, row in ipairs(rows) do
            y = addLedgerRow(y, row)
        end
        return y + 5
    end

    ---A to-do's own line: the objective, the event, the turn-in.
    ---@return number y Below it
    local function addLabel(y, text, color)
        local height =
            State.detail:addText(text, TEXT_LEFT, y, { font = "QuestFont", color = color, width = getTextWidth() })
        return y + height + 3
    end

    ---@return table? line The vendor of an item nearest the player, by name, then their place to click
    local function composeVendorLine(vendorId, questId)
        local name = vendorId and ns.Database.getNpcField(vendorId, "name")
        if not name then
            return nil
        end
        local places = {}
        ns.Location.addNpcPlaces(places, vendorId)
        local _, _, place = ns.Geometry.getNearest(places, ns.Geometry.getPlayerPosition(), ns.Database.getUiMapId)
        place = place or places[1]
        if not place then
            return { text = name }
        end
        return composePlaceLine(
            place,
            { prefix = name .. ",", handleClick = showObjectivePlace, data = { questId = questId, place = place } }
        )
    end

    -- An item's ways to get it (Location.getWaysToGet), each a ledger row
    local WAY_ROWS = {
        gather = function(way)
            return { way = "gather", lines = { table.concat(way.zoneNames, ", ") } }
        end,
        mine = function(way)
            return { way = "mine", lines = { table.concat(way.zoneNames, ", ") } }
        end,
        buy = function(way, detail, questId)
            if way.vendorKinds then
                local kinds = way.vendorKinds
                return {
                    way = "buy",
                    lines = { #kinds > 1 and ns.L("any %s or %s", kinds[1], kinds[2]) or ns.L("any %s", kinds[1]) },
                }
            end
            local lines = { composeVendorLine(way.vendorId, questId) }
            if way.otherCount > 0 then
                lines[#lines + 1] =
                    ns.Lp(way.otherCount, "+ %d other vendor, on the map", "+ %d other vendors, on the map")
            end
            return { way = "buy", lines = lines }
        end,
        make = function(_, detail)
            local recipe = ns.Crafting.getRecipe(detail.itemId)
            return {
                way = "make",
                atlas = recipe and ns.Crafting.PROFESSION_ATLASES[recipe.skillLineId],
                lines = { ns.Crafting.describeRecipe(detail.itemId) },
            }
        end,
        auction = function(way)
            local money = ns.Widgets.formatMoney(way.price * way.count)
            local text = way.count > 1 and ns.Lp(way.count, "%d for about %s", "%d for about %s", money)
                or ns.L("about %s", money)
            return { way = "auction", lines = { text } }
        end,
        bank = function(way)
            return { way = "bank", lines = { ns.Lp(way.count, "%d waiting", "%d waiting") } }
        end,
    }

    ---@return LedgerRow[] rows An item's ways to get it, a row each
    local function composeWayRows(detail, questId)
        local rows = {}
        for _, way in ipairs(detail.ways or {}) do
            rows[#rows + 1] = WAY_ROWS[way.kind](way, detail, questId)
        end
        return rows
    end

    ---@return LedgerRow row Where an item drops: zone by zone, each creature with its chance behind a dot in the colour
    ---of its spawn points on the map (composeDropZoneLines); "Loot" when only objects hold it, chests and the like
    local function composeHuntRow(entry, objectiveIndex, detail, shading)
        local view = Spoiled.view
        local lines = composeDropZoneLines(detail.zones, "log:" .. entry.questId .. ":" .. objectiveIndex, {
            handleClick = showObjectivePlace,
            questId = entry.questId,
            isByCreature = objectiveIndex == shading.sourceIndex,
            objectiveShade = shading.shades[objectiveIndex],
            view = view,
            itemId = detail.itemId,
            isTerse = true,
        })
        if view and view.objectives ~= "exact" and view.objectives ~= "rough" then
            -- (the creatures' zones held back: the places found, or the zone a hint gave)
            local place = detail.place
            for _, line in
                ipairs(
                    Spoiled.composeWhere(
                        view,
                        entry.questId,
                        objectiveIndex,
                        nil,
                        place and (place.mapZoneId or place.groupZoneId)
                    )
                )
            do
                lines[#lines + 1] = type(line) == "table" and line or { text = line }
            end
        end
        local isObjectsOnly = true
        for _, zone in ipairs(detail.zones) do
            for _, source in ipairs(zone.sources) do
                isObjectsOnly = isObjectsOnly and source.objectId ~= nil
            end
        end
        -- Its first line (how many creatures, or the one zone) beside the key; the zones and their creatures under
        -- it, the line's full width
        local wideLines = {}
        for index = 2, #lines do
            wideLines[#wideLines + 1] = lines[index]
        end
        return { way = isObjectsOnly and "loot" or "hunt", lines = { lines[1] }, wideLines = wideLines }
    end

    ---@return LedgerRow[] rows For an objective the database puts nowhere on the map: what waits in the bank and what the
    ---Auction House asks (with Auctionator), its source when known, and why there is no mark. The quest's own words are
    ---on hover.
    local function composeUnplacedRows(detail)
        local rows = detail.itemId
                and composeWayRows({
                    itemId = detail.itemId,
                    ways = ns.Location.getWaysToGet(detail.itemId, detail.stillNeeded),
                })
            or {}
        local lines = { detail.sourceText } -- (its source, when known, first)
        lines[#lines + 1] = ns.L("Not on the map: the quest database does not say where")
        lines[#lines + 1] = "|cff8a7350" .. ns.L("Point at it for what the quest says") .. "|r"
        rows[#rows + 1] = { way = "where", lines = lines }
        return rows
    end
    QuestPage.composeUnplacedRows = composeUnplacedRows

    -- What an objective with a place on the map asks, by its type: a creature to kill, an object to use
    local PLACED_WAYS = { monster = "kill", object = "use" }

    ---@return LedgerRow row Where an objective that is not an item that drops is done (those list their creatures by
    ---zone): what it is and where, as the Spoilers choice lets it be told
    local function composePlacedRow(entry, objectiveIndex, detail)
        local place, view, sourceText = detail.place, Spoiled.view, detail.sourceText
        local where = (not view or view.objectives == "exact")
                and composePlaceLine(place, {
                    prefix = sourceText and (sourceText .. DOT:gsub(" $", "")) or nil,
                    handleClick = showObjectivePlace,
                    data = { questId = entry.questId, place = place },
                })
            or nil
        local lines = { where }
        if view then
            lines = Spoiled.composeWhere(
                view,
                entry.questId,
                objectiveIndex,
                sourceText,
                place.mapZoneId or place.groupZoneId,
                where
            )
        end
        return { way = PLACED_WAYS[detail.objective.type] or "where", lines = lines }
    end

    -- The ways besides hunting that an item that drops can still be had by: what the Auction House asks for it (with
    -- Auctionator; a quest's own item is never there), what waits in the bank
    local WAYS_BESIDES_HUNTING = { auction = true, bank = true }

    ---@return LedgerRow[] rows Where an item drops, then the Auction House and the bank when they have it
    local function composeHuntRows(entry, objectiveIndex, detail, shading)
        local rows = { composeHuntRow(entry, objectiveIndex, detail, shading) }
        for _, way in ipairs(ns.Location.getWaysToGet(detail.itemId, detail.stillNeeded)) do
            if WAYS_BESIDES_HUNTING[way.kind] then
                rows[#rows + 1] = WAY_ROWS[way.kind](way, detail, entry.questId)
            end
        end
        return rows
    end

    ---@return LedgerRow[] rows The ledger under an objective still to do
    ---@return boolean isUnplaced Nothing of it is on the map: the quest's own words are on hover
    local function composeObjectiveRows(entry, objectiveIndex, detail, shading)
        if detail.ways and #detail.ways > 0 then
            return composeWayRows(detail, entry.questId), false
        elseif detail.zones then
            return composeHuntRows(entry, objectiveIndex, detail, shading), false
        elseif not detail.place then
            return composeUnplacedRows(detail), true
        end
        return { composePlacedRow(entry, objectiveIndex, detail) }, false
    end

    ---A count reads inside the line, as the game writes it: "4/10 Syndicate Footpad slain".
    ---@return string label
    local function formatObjectiveLabel(objective)
        local label = (objective.shownLabel or objective.label)
        if objective.required <= 1 then
            return label
        end
        local count = objective.fulfilled .. "/" .. objective.required
        return objective.isFinished and (count .. " " .. label) or ("|cff6a3d00" .. count .. "|r " .. label)
    end

    ---One objective: the game's own checkbox, ticked in gold once it is done; its line, and under it the ledger of
    ---the ways to do it, with the kills it took so far.
    ---@return number y Below it
    local function addObjective(y, entry, objectiveIndex, detail, shading)
        local objective = detail.objective
        State.detail:addIcon(PADDING - 2, y - 2, CHECKBOX_SIZE, CHECKBOX_IMAGE)
        if objective.isFinished then
            State.detail:addIcon(PADDING - 2, y - 2, CHECKBOX_SIZE, CHECKBOX_TICK, nil, 1)
            return addLabel(y, formatObjectiveLabel(objective), COLORS.softInk) + 6
        end
        local top = y
        y = addLabel(y, formatObjectiveLabel(objective), COLORS.ink)
        local rows, isUnplaced = composeObjectiveRows(entry, objectiveIndex, detail, shading)
        local progress = ns.settings.shouldCountKills
            and objective.type == "item"
            and ns.KillCounter.getProgress(entry.questId, objectiveIndex, objective)
        if progress then
            -- Under the hunting it counts (before the Auction House and the bank), else last
            local isHunted = rows[1] and (rows[1].way == "hunt" or rows[1].way == "loot")
            table.insert(rows, isHunted and 2 or #rows + 1, { way = "kills", progress = progress })
        end
        y = addLedger(y, rows)
        if isUnplaced then
            -- Pointed at, the objective shows what the quest itself says, as the game's tooltip
            State.detail:addButton(
                TEXT_LEFT - TO_DO_LEAD,
                top - 2,
                getTextWidth() + TO_DO_LEAD,
                math.max(y - top - 4, 14),
                nil,
                { questId = entry.questId, title = entry.title, label = objective.label },
                QuestPage.showQuestWords
            )
        end
        return y
    end

    ---No objectives: what the quest asks (waiting, talking) is the one thing to do, at its NPC.
    ---@return number y Below it, unchanged for a quest with objectives
    local function addEventLine(y, entry)
        if not entry.eventText or entry.isTurnIn then
            return y
        end
        State.detail:addIcon(PADDING - 2, y - 2, CHECKBOX_SIZE, CHECKBOX_IMAGE)
        local _, _, eventPlace = ns.Geometry.getNearest(
            ns.Location.getFinisherPlaces(entry.questId),
            ns.Geometry.getPlayerPosition(),
            ns.Database.getUiMapId
        )
        local view = Spoiled.view
        if view and not view.isTurnInShown then
            eventPlace = nil -- (where it happens is the turn-in's place, held back)
        end
        local who = entry.finisherName or ns.L("the quest giver")
        y = addLabel(y, entry.eventText, COLORS.ink)
        return addLedger(y, {
            { way = "at", lines = { eventPlace and composePlaceLine(eventPlace, { prefix = who .. "," }) or who } },
        })
    end

    ---@return LedgerRow[] rows Ready to hand in: what the drops took, each counted objective's item with its bar and
    ---kills against the kills an average player would have needed
    local function composeKillRecapRows(entry)
        local rows = {}
        for objectiveIndex, objective in
            ipairs(entry.isTurnIn and ns.settings.shouldCountKills and entry.objectives or {})
        do
            local progress = objective.type == "item"
                and ns.KillCounter.getProgress(entry.questId, objectiveIndex, objective)
            if progress and progress.kills > 0 then
                rows[#rows + 1] =
                    { way = "kills", lines = { objective.shownLabel or objective.label }, progress = progress }
            end
        end
        return rows
    end

    ---The turn-in closes the list: the last thing to do, or the only one left; where, and what the drops took.
    ---@return number y Below it
    local function addTurnIn(y, entry)
        local finisherPlaces = ns.Location.getFinisherPlaces(entry.questId)
        local _, _, finisherPlace =
            ns.Geometry.getNearest(finisherPlaces, ns.Geometry.getPlayerPosition(), ns.Database.getUiMapId)
        finisherPlace = finisherPlace or finisherPlaces[1]
        -- The map's turn-in mark: the game's "?", grey until the quest is ready, as the map shows it then
        State.detail:addMark(
            PADDING - 1,
            y - 1,
            18,
            { kind = "turnIn", questId = entry.questId, isFocused = false, lines = {}, isPending = not entry.isTurnIn }
        )
        y = addLabel(
            y,
            entry.finisherName and ns.L("Turn in to %s", entry.finisherName) or ns.L("Turn in to the quest giver"),
            entry.isTurnIn and COLORS.darkGreen or COLORS.ink
        )
        local view = Spoiled.view
        local whereRow = finisherPlace and { way = "where", lines = { composePlaceLine(finisherPlace) } }
        if view and view.turnIn == "met" and view.isTurnInShown and finisherPlace then
            whereRow.lines[1] = composePlaceLine(finisherPlace, { suffix = ns.L("you have met them") })
        elseif view and not view.isTurnInShown then
            -- Held back: the name alone (the game's own words say it too); "once you met them" says they are not met yet
            whereRow = view.turnIn == "met" and { way = "where", lines = { ns.L("Not met yet") } } or nil
        end
        local rows = { whereRow }
        for _, row in ipairs(composeKillRecapRows(entry)) do
            rows[#rows + 1] = row
        end
        return addLedger(y, rows)
    end

    ---The other zones the quest leads to; under the mouse every zone, a click turns the map to the next of them.
    ---@return number y Below them
    local function addOtherZones(y, entry)
        local view = Spoiled.view
        if not entry.otherZonesText or (view and view.areZonesHidden) then
            return y
        end
        local top = y
        y = addLedger(y, {
            { way = "also", lines = { ns.Widgets.formatMoreZones(entry.otherZonesText, "6a3d00") } },
        })
        if entry.zoneIds then
            State.detail:addButton(
                PADDING - 4,
                top - 2,
                State.detail.width - 2 * PADDING + 8,
                y - top,
                handleZonesClick,
                entry,
                showZonesTooltip
            )
        end
        return y
    end

    ---What is left to do, counts first, each line with the ledger of its ways, ending with the turn-in.
    ---@return number y Below the list
    function addToDo(y, entry, details)
        y = addHeading(y, ns.L("To do"))
        local view = Spoiled.view
        local shades, _, sourceObjectiveIndex = ns.MapMarks.getObjectiveShades(entry)
        local shading = { shades = shades, sourceIndex = sourceObjectiveIndex }
        -- Done objectives left out as the tracker leaves them out, when the player chose that: the page and the
        -- tracker list the same steps. Each keeps its own number, which its colour on the map goes by.
        if view then
            for _, detail in ipairs(details) do
                detail.sourceText = Spoiled.keepSourceText(detail, view)
            end
        end
        for index, detail in ipairs(entry.isTurnIn and {} or details) do
            if not (ns.settings.shouldHideDoneObjectives and detail.objective.isFinished) then
                y = addObjective(y, entry, index, detail, shading)
            end
        end
        y = addEventLine(y, entry)
        y = addTurnIn(y, entry)
        y = addOtherZones(y, entry)
        return y + 10
    end
end

-- Shared with the other parts of the window
QuestPage.addToDo = addToDo
QuestPage.composeDropZoneLines = composeDropZoneLines
QuestPage.composeObjectiveDetails = composeObjectiveDetails
