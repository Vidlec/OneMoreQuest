local _, ns = ...

-- The quest log window: the list on the left (its headings and quest rows).
local Log = ns.Log
local Style, State, Actions = ns.LogStyle, ns.LogState, ns.LogActions
local List, QuestPage, QuestsTab, AvailableTab, SettingsView, Window =
    ns.LogList, ns.LogQuestPage, ns.LogQuestsTab, ns.LogAvailableTab, ns.LogSettingsView, ns.LogWindow
local handleQuestEnter, handleQuestLeave, selectQuest, selectZone, toggleTracked =
    Actions.handleQuestEnter, Actions.handleQuestLeave, Actions.selectQuest, Actions.selectZone, Actions.toggleTracked
local selectedQuestIds = State.selectedQuestIds
local CHAIN_ICON, COLORS, DOT, DUNGEON_NAME, MEDIA, READY_ICON =
    Style.CHAIN_ICON, Style.COLORS, Style.DOT, Style.DUNGEON_NAME, Style.MEDIA, Style.READY_ICON
local SELECTED_EDGE, SELECTED_FILL, TAB_QUESTS = Style.SELECTED_EDGE, Style.SELECTED_FILL, Style.TAB_QUESTS

---------------------------------------------------------------------------------------------------------------
-- The list on the left

---A heading with a rule running to the count on the right.
---@return number y Below the heading
local function addListHeading(y, text, count, color, handleClick, data)
    local width = State.list.width
    local _, textWidth =
        State.list:addText(text:upper(), 6, y + 4, { font = "GameFontNormalSmall", color = color, isSingleLine = true })
    State.list:addText(
        count,
        width - 28,
        y + 4,
        { font = "GameFontHighlightSmall", color = COLORS.tan, width = 22, justify = "RIGHT", isSingleLine = true }
    )
    State.list:addRect(6 + textWidth + 8, y + 10, math.max(width - 30 - textWidth - 20, 0), 1, COLORS.rule)
    if handleClick then
        State.list:addButton(0, y, width, 20, handleClick, data)
    end
    return y + 22
end

local function toggleLogZone(zoneId)
    ns.settings.collapsedLogZones[zoneId] = ns.settings.collapsedLogZones[zoneId] ~= true
    Log.refresh()
end

-- The game's quest log art the list draws with (fields, not locals: the file keeps its local names few)
List.SELECTED_GLOW = { atlas = "questlog-quest-glow-yellow" }
List.READY_CHECK = { atlas = "questlog-icon-checkmark-yellow" }
List.HERE_GLOW = { atlas = "questlog-header-glow-yellow" }
local knownArt = {}

---@return boolean isKnown The client has the atlas (asked once)
function List.hasGameArt(atlas)
    if knownArt[atlas] == nil then
        knownArt[atlas] = C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(atlas) ~= nil
    end
    return knownArt[atlas]
end

State.shownZoneIds = {} -- the zones of the list as last drawn, for "open all" and "shut all"
-- State.drawnMapZoneId: the zone the map showed when the list was last drawn
-- Declared here, defined in the block below: the list calls them
-- List.getShownMapZoneId, List.addZoneHeading: shared with the other parts, set further on

do -- a block of its own, so its helpers do not count against the file's limit of local names
    local ZONE_BAR_HEIGHT = 34
    local BAND_WOOD_MIDDLE, BAND_WOOD_BOTTOM = 0.4, 0.74 -- the band's wood, against its height (its art: rows 2 to 39 of 52)
    local HERE_EDGE = { 1, 0.82, 0 } -- the zone the player is in
    local HERE_EDGE_LEFT = 3 -- the window's border covers the list's first pixels
    local PLAIN_TEXTURE = "Interface\\Buttons\\WHITE8X8"
    local ZONE_BAND = { atlas = "questlog-reward-top-frame" } -- the quest page's dark title band
    local FOLD_OPEN, FOLD_SHUT = { atlas = "campaign_headericon_open" }, { atlas = "campaign_headericon_closed" }
    local MUTED_ZONE_NAME, MUTED_DUNGEON_NAME = { 0.6, 0.56, 0.45 }, { 0.56, 0.5, 0.66 } -- no tracked quest inside
    local DUNGEON_ICON_SIZE = 16
    local dungeonIcon, dungeonIconColor -- the game's own mark of a dungeon's entrance, or our gate when it is missing

    ---The mark the world map puts at a dungeon's entrance, so a dungeon's bar is known by more than its colour.
    local function getDungeonIcon()
        if not dungeonIcon then
            local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Dungeon") ~= nil
            dungeonIcon = hasAtlas and { atlas = "Dungeon" } or MEDIA .. "GlyphDungeon"
            dungeonIconColor = not hasAtlas and DUNGEON_NAME or nil
        end
        return dungeonIcon, dungeonIconColor
    end
    List.getDungeonIcon = getDungeonIcon

    ---@return number? zoneId The zone the world map shows now
    function List.getShownMapZoneId()
        return ns.MapDock.getShownZoneId()
    end

    ---Under the mouse, a zone bar lights its name, as the game's quest log lights its own; a name cut short for
    ---room shows whole in a tooltip, and the zone the player is in says so there.
    local function showZoneBarHover(button, bar)
        bar.name:SetTextColor(1, 1, 1)
        local isCut = bar.name.IsTruncated and bar.name:IsTruncated()
        if isCut or bar.isHere then
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            GameTooltip:SetText(bar.zoneName, 1, 1, 1)
            if bar.isHere then
                GameTooltip:AddLine(ns.L("You are here"), 1, 0.82, 0)
            end
            GameTooltip:Show()
        end
    end

    local function hideZoneBarHover(_, bar)
        ns.Widgets.setColor(bar.name, bar.nameColor)
    end

    local function handleZoneBarClick(bar)
        toggleLogZone(bar.zoneId)
    end

    local SHARE_BUTTON_WIDTH, SHARE_BUTTON_HEIGHT = 16, 16
    local SHARE_ICON = { atlas = "friends-icon-friendsingroup" }

    ---The zone's shareable quests under the mouse: each with who would get it.
    local function showShareHover(button, share)
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.L("Share %d with your party", #share.questIds), 1, 0.82, 0)
        for _, questId in ipairs(share.questIds) do
            local names = {}
            for _, member in ipairs(ns.Party.getMembers(questId)) do
                if not member.isOnQuest and (member.status.state == "can" or member.status.state == "unknown") then
                    names[#names + 1] = member.name
                end
            end
            GameTooltip:AddDoubleLine(
                C_QuestLog.GetTitleForQuestID(questId) or ("Quest " .. questId),
                table.concat(names, ", "),
                1,
                1,
                1,
                0.6,
                0.8,
                1
            )
        end
        GameTooltip:AddLine(ns.L("Offered one after another, a second apart"), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end

    local function hideShareHover()
        GameTooltip:Hide()
    end

    local function handleShareClick(share)
        Log.shareQuests(share.questIds)
    end

    local function setAllZonesCollapsed(isCollapsed)
        for _, zoneId in ipairs(State.shownZoneIds) do
            ns.settings.collapsedLogZones[zoneId] = isCollapsed
        end
        Log.refresh()
    end

    ---Right-click on a zone bar: the game's menu, with the way to the zone on the map and its page, and folding
    ---every zone at once. A category such as cooking is no place, so it has only the folding.
    local function openZoneMenu(bar)
        if not MenuUtil or not MenuUtil.CreateContextMenu then
            return
        end
        local setIcon = ns.Widgets.setMenuIcon
        ns.openMenu(State.frame, function(_, root)
            ns.Widgets.setMenuFonts(root) -- Czech letters in the game's menu
            root:CreateTitle(bar.zoneName)
            if Log.addTrackMenuItems(root, bar.questIds) then
                root:CreateDivider()
            end
            if not bar.isCategory then
                setIcon(
                    root:CreateButton(ns.L("Show on the map"), function()
                        ns.MapDock.showZoneMap(bar.zoneId)
                    end),
                    "map"
                )
                setIcon(
                    root:CreateButton(ns.L("Open the zone's page"), function()
                        selectZone(bar.zoneId)
                    end),
                    "questLog"
                )
                if bar.shareable and #bar.shareable > 0 then
                    setIcon(
                        root:CreateButton(ns.L("Share %d with your party", #bar.shareable), function()
                            Log.shareQuests(bar.shareable)
                        end),
                        "party"
                    )
                end
                root:CreateDivider()
            end
            setIcon(
                root:CreateButton(ns.L("Open all zones"), function()
                    setAllZonesCollapsed(false)
                end),
                "openAll"
            )
            setIcon(
                root:CreateButton(ns.L("Shut all zones"), function()
                    setAllZonesCollapsed(true)
                end),
                "shutAll"
            )
        end)
    end

    local FOLD_SIZE = 18

    ---The gold edge down the left of a band's wood, as the settings and the chronicle mark the chosen section: the
    ---zone the player is in, the open dungeon. Drawn as pictures, over the band's own, inside the band, clear of the
    ---window's border, which covers the list's first pixels.
    local function addGoldEdge(y)
        local woodTop, woodHeight = y + 3, math.floor(ZONE_BAR_HEIGHT * BAND_WOOD_BOTTOM) - 3
        State.list:addImage(HERE_EDGE_LEFT, woodTop, 3, woodHeight, PLAIN_TEXTURE, nil, HERE_EDGE, 2)
        State.list:addImage(HERE_EDGE_LEFT + 3, woodTop, 2, woodHeight, PLAIN_TEXTURE, nil, HERE_EDGE, 2):SetAlpha(0.3)
    end

    ---The zone the player is in: the gold edge, and the game's gold glow along the band's lower edge, as the game's
    ---quest log lights the heading it means.
    local function addHereMarks(y)
        addGoldEdge(y)
        if List.hasGameArt("questlog-header-glow-yellow") then
            State.list:addImage(
                0,
                y + math.floor(ZONE_BAR_HEIGHT * BAND_WOOD_BOTTOM) - 10,
                State.list.width,
                14,
                List.HERE_GLOW,
                nil,
                nil,
                1
            )
        end
    end

    ---A zone's name: bright when a tracked quest is inside, muted when none is; a dungeon in lilac either way.
    ---@return number[] color
    local function getZoneNameColor(isDungeon, hasTracked)
        if isDungeon then
            return hasTracked and DUNGEON_NAME or MUTED_DUNGEON_NAME
        end
        return hasTracked and COLORS.white or MUTED_ZONE_NAME
    end

    ---At the right of a zone's heading, in words: the ready ones in green, then how many quests.
    ---@return string text
    local function composeZoneCountText(entries)
        local readyCount = 0
        for _, entry in ipairs(entries) do
            readyCount = readyCount + (entry.isTurnIn and 1 or 0)
        end
        local countText = ns.Lp(#entries, "%d quest", "%d quests")
        if readyCount > 0 then
            countText = "|cff7ce07c" .. ns.Lp(readyCount, "%d ready", "%d ready") .. "|r" .. DOT .. countText -- in green, as ready elsewhere
        end
        return countText
    end

    ---What a heading is when it is not a plain zone: the map's gate for a dungeon, the category's own picture for
    ---cooking or a class. Nothing for a plain zone.
    ---@return any? icon
    ---@return number[]? iconColor
    ---@return number[]? texCoords
    local function getHeadingIcon(group, isDungeon)
        if isDungeon then
            local icon, iconColor = getDungeonIcon()
            return icon, iconColor, nil
        end
        if group.isCategory then
            local icon, texCoords = ns.Database.getCategoryIcon(group.zoneId)
            return icon, nil, texCoords
        end
        return nil, nil, nil
    end

    ---@return number[] questIds The entries' quests, in their order
    local function collectQuestIds(entries)
        local questIds = {}
        for _, entry in ipairs(entries) do
            questIds[#questIds + 1] = entry.questId
        end
        return questIds
    end

    ---In a group, the quests of a zone someone could still take, offered all at once from a button at the right:
    ---only the game's group icon, as on a quest's row, the count and who gets what in its tooltip.
    ---@return number width The room it takes from the count's right (0 with nothing to share)
    local function addShareIcon(countRight, middle, shareable)
        if #shareable == 0 then
            return 0
        end
        local shareLeft = countRight - SHARE_BUTTON_WIDTH
        local shareTop = middle - SHARE_BUTTON_HEIGHT / 2
        State.list:addImage(shareLeft, shareTop, SHARE_BUTTON_WIDTH, SHARE_BUTTON_HEIGHT, SHARE_ICON, nil, nil, 6)
        return SHARE_BUTTON_WIDTH + 6
    end

    ---The share icon's button, over the bar's own button, so a click there shares rather than folds.
    local function addShareButton(countRight, middle, shareable, zoneName)
        if #shareable == 0 then
            return
        end
        local share = { questIds = shareable, zoneName = zoneName }
        State.list:addButton(
            countRight - SHARE_BUTTON_WIDTH,
            middle - SHARE_BUTTON_HEIGHT / 2,
            SHARE_BUTTON_WIDTH,
            SHARE_BUTTON_HEIGHT,
            handleShareClick,
            share,
            showShareHover,
            nil,
            hideShareHover
        ).padSkip =
            true -- (a controller shares from the heading's menu, Y)
    end

    ---The quest page's dark title band across the list, that a group's heading lies on.
    ---@return number middle Where its wood's middle is: what the band holds is centred on it (a dark lip lies below)
    local function addBand(y)
        State.list:addImage(0, y, State.list.width, ZONE_BAR_HEIGHT, ZONE_BAND, nil, nil, 0)
        return y + math.floor(ZONE_BAR_HEIGHT * BAND_WOOD_MIDDLE + 0.5)
    end

    ---A band's count at its right, in words, in tan.
    ---@return number left Where the words start
    local function addBandCount(text, right, middle)
        local _, countWidth = State.list:addText(
            text,
            right - 120,
            middle - 6,
            { font = "GameFontHighlightSmall", color = COLORS.tan, width = 120, justify = "RIGHT", isSingleLine = true }
        )
        return right - math.min(type(countWidth) == "number" and countWidth or 120, 120)
    end

    ---A band's name, after the game's + or - (as its campaign headings fold), with what the group is after it (an icon)
    ---so names always start in one place.
    ---@param band { title: string, nameColor: number[], isCollapsed: boolean, icon: any, iconColor: number[]?, texCoords: number[]? }
    ---@return table name The name's text
    local function addBandName(band, middle, rightEdge)
        State.list:addImage(
            9,
            middle - FOLD_SIZE / 2,
            FOLD_SIZE,
            FOLD_SIZE,
            band.isCollapsed and FOLD_SHUT or FOLD_OPEN,
            nil,
            nil,
            5
        )
        local nameLeft = 9 + FOLD_SIZE + 4
        local maxNameWidth = rightEdge - nameLeft - 6 - (band.icon and DUNGEON_ICON_SIZE + 6 or 0)
        local nameTop = middle - 7
        local _, nameWidth, name = State.list:addText(
            band.title,
            nameLeft,
            nameTop,
            { font = "GameFontNormalMed2", color = band.nameColor, isSingleLine = true, width = maxNameWidth }
        )
        if band.icon then
            local afterLeft = nameLeft
                + math.min(type(nameWidth) == "number" and nameWidth or maxNameWidth, maxNameWidth)
                + 6
            State.list:addIcon(afterLeft, nameTop - 1, DUNGEON_ICON_SIZE, band.icon, band.iconColor, 6, band.texCoords)
        end
        return name
    end

    ---A group's heading that is not a zone (on Available: the level that opens its quests, what else they need), drawn
    ---as a zone's: the band, the + or -, its name in the zone's muted colour with what it waits on after it, and its
    ---note at the right. A click folds it.
    ---@param group { title: string, note: string, icon: any, isFolded: boolean }
    ---@return number y Below the heading
    function List.addGroupBand(y, group, handleClick)
        local middle = addBand(y)
        local rightEdge = addBandCount(group.note, State.list.width - 10, middle)
        addBandName({
            title = group.title,
            nameColor = MUTED_ZONE_NAME,
            isCollapsed = group.isFolded,
            icon = group.icon,
        }, middle, rightEdge)
        State.list:addButton(0, y, State.list.width, ZONE_BAR_HEIGHT, handleClick, group)
        return y + ZONE_BAR_HEIGHT + (group.isFolded and 0 or 4)
    end

    ---A zone's heading, on the quest page's dark title band across the list: the game's + or - to fold it in
    ---front, then the zone's name: white when a tracked quest is inside, muted when none is. After the name a
    ---dungeon has the map's gate mark (and a lilac name, so it is told apart by more than colour), a category such
    ---as cooking its own picture, as it is not a place; the zone the player is in has a gold edge down its left
    ---("You are here" when pointed at). At the right, in words, how many of its quests are ready to hand in and how
    ---many there are, "2 ready · 4 quests". The heading itself is never highlighted: the quest inside that is
    ---selected or followed is.
    ---@return number y Below the heading
    function List.addZoneHeading(y, group, isCollapsed, hasTracked)
        -- The zone the player is in has a gold edge at its left. A category (cooking) is no place, though it opens
        -- when a quest's next step is where the player is.
        local isHere = group.isCurrent and not group.isCategory
        local width = State.list.width
        local middle = addBand(y)
        local isDungeon = ns.Database.getDungeon(group.zoneId) ~= nil
        local nameColor = getZoneNameColor(isDungeon, hasTracked)
        if isHere then
            addHereMarks(y)
        end
        local countRight = width - 10
        local shareable = Log.getShareableQuestIds(group.shownEntries)
        local shareWidth = addShareIcon(countRight, middle, shareable)
        local rightEdge = addBandCount(composeZoneCountText(group.shownEntries), countRight - shareWidth, middle)
        -- After the name: what the heading is when it is not a plain zone
        local icon, iconColor, texCoords = getHeadingIcon(group, isDungeon)
        local name = addBandName({
            title = group.zoneName,
            nameColor = nameColor,
            isCollapsed = isCollapsed,
            icon = icon,
            iconColor = iconColor,
            texCoords = texCoords,
        }, middle, rightEdge)
        local bar = {
            zoneId = group.zoneId,
            zoneName = group.zoneName,
            isCategory = group.isCategory,
            nameColor = nameColor,
            isHere = isHere,
            shareable = shareable,
            questIds = collectQuestIds(group.shownEntries),
        }
        bar.name = name
        State.list:addButton(
            0,
            y,
            width,
            ZONE_BAR_HEIGHT,
            handleZoneBarClick,
            bar,
            showZoneBarHover,
            openZoneMenu,
            hideZoneBarHover
        )
        addShareButton(countRight, middle, shareable, group.zoneName)
        return y + ZONE_BAR_HEIGHT + (isCollapsed and 0 or 4)
    end

    -- A dungeon's ring: its quests done, in the log and to pick up, each part as much of the ring as its share (the
    -- ones for later leave the dark track); a done dungeon's words, light grey
    local DUNGEON_ROW = {
        doneName = { 0.62, 0.6, 0.56 },
        ringColors = {
            done = { 0.25, 0.68, 0.16 },
            inLog = COLORS.gold,
            pickUp = { 0.94, 0.9, 0.8 },
        },
        ringOrder = { "done", "inLog", "pickUp" },
        countOrder = { "done", "inLog", "pickUp", "later" },
    }

    ---A heading over the dungeons of a level band ("At your level"), small and quiet, as the mockup's list has it.
    ---@return number y Below it
    function List.addDungeonBandHeading(y, text)
        local width = State.list.width
        local _, textWidth = State.list:addText(
            text,
            10,
            y + 8,
            { font = "GameFontNormal", color = COLORS.gold, isSingleLine = true, width = width - 20 }
        )
        -- A gold rule after the words, to the edge, as the game rules off a section
        local ruleLeft = 10 + math.min(type(textWidth) == "number" and textWidth or 100, width - 40) + 8
        State.list:addRect(ruleLeft, y + 15, width - 10 - ruleLeft, 1, SELECTED_EDGE, 0)
        return y + 30
    end

    -- A dungeon's card: the quest log's gold frame, dark inside, its medallion at the left, its words beside it
    local CARD = { height = 70, gap = 2, inset = 4, fillInset = 4, medallion = 52, pad = 10, textGap = 9 }
    local CARD_COLORS = { fill = { 0.06, 0.05, 0.035 }, level = { 1, 1, 1 }, state = COLORS.tan }
    local PICTURE_MIDDLE = 0.4 -- where across a dungeon's wide picture its medallion's square is cut, as a share

    ---@return table[] parts The medallion's ring: each part a share of the dungeon's quests, in its colour
    local function composeRingParts(counts)
        local total = 0
        for _, key in ipairs(DUNGEON_ROW.countOrder) do
            total = total + (counts[key] or 0)
        end
        local parts = {}
        for _, key in ipairs(DUNGEON_ROW.ringOrder) do
            if total > 0 and (counts[key] or 0) > 0 then
                parts[#parts + 1] = { share = counts[key] / total, color = DUNGEON_ROW.ringColors[key] }
            end
        end
        return parts
    end

    ---@return number[] texCoord A square from a dungeon's wide picture, as tall as the picture and cut a little left of
    ---its middle (where the journal's pictures put their scene); the picture files are square, so a square of them is
    ---as wide in its coordinates as it is tall
    local function cropToSquare(texCoord)
        local left, right, top, bottom = 0, 1, 0, 1
        if texCoord then
            left, right, top, bottom = texCoord[1], texCoord[2], texCoord[3], texCoord[4]
        end
        local half = math.min(bottom - top, right - left) / 2
        local middle = math.max(left + half, math.min(right - half, left + (right - left) * PICTURE_MIDDLE))
        return { middle - half, middle + half, top, bottom }
    end

    ---@return table medallion The dungeon's picture (its mark without the journal) in the ring of its quests
    local function composeMedallion(row)
        local medallion = { parts = composeRingParts(row.counts or {}), isDone = row.isDone }
        if row.art then
            medallion.picture, medallion.texCoord = row.art.texture, cropToSquare(row.art.texCoord)
        else
            medallion.picture, medallion.tint = getDungeonIcon()
        end
        return medallion
    end

    ---The card's words: its name in gold (grey when all done) with how many of its quests are done at the right, its
    ---levels and where its way in is, and what is left (in the log, to pick up, for later) in tan.
    local function addDungeonWords(row, left, top, right)
        local nameColor = row.isDone and DUNGEON_ROW.doneName or COLORS.gold
        if row.countText then
            local _, countWidth = State.list:addText(row.countText, right - 80, top + 2, {
                font = "GameFontHighlightSmall",
                color = row.isDone and DUNGEON_ROW.doneName or COLORS.white,
                width = 80,
                justify = "RIGHT",
                isSingleLine = true,
            })
            right = right - math.min(type(countWidth) == "number" and countWidth or 80, 80) - 6
        end
        local y = top
            + State.list:addText(row.name, left, top, {
                font = "GameFontNormalLarge",
                color = nameColor,
                width = right - left,
                isSingleLine = true,
            })
        for _, line in ipairs({ { row.levelText, CARD_COLORS.level }, { row.stateText, CARD_COLORS.state } }) do
            if line[1] then
                y = y
                    + 2
                    + State.list:addText(line[1], left, y + 2, {
                        font = "GameFontHighlightSmall",
                        color = row.isDone and DUNGEON_ROW.doneName or line[2],
                        width = State.list.width - CARD.inset - CARD.pad - left,
                        isSingleLine = true,
                    })
            end
        end
    end

    ---A dungeon's card, in the quest log's gold frame like the quests on its page: its medallion (its picture in a
    ---ring of its quests: done in green, in the log in gold, to pick up in white), its name and how many of its quests
    ---are done, its levels and way in, what is left. The open one glows; one all done is grey, its ring all green with
    ---the game's tick.
    ---@param row { name: string, art: table?, levelText: string?, stateText: string?, countText: string?, counts: table?, isSelected: boolean, isDone: boolean, handleClick: function, data: any }
    ---@return number y Below the card
    function List.addDungeonRow(y, row)
        local x, width, height = CARD.inset, State.list.width - 2 * CARD.inset, CARD.height
        local fill = CARD.fillInset
        State.list:addRect(x + fill, y + fill, width - 2 * fill, height - 2 * fill, CARD_COLORS.fill, 0)
        if row.isSelected then
            State.list:addImage(
                x + fill,
                y + fill,
                width - 2 * fill,
                height - 2 * fill,
                List.SELECTED_GLOW,
                nil,
                nil,
                0
            )
        end
        State.list:addNineSliceFrame(x, y, width, height, Style.GOLD_FRAME.atlas, Style.GOLD_FRAME, 1)
        local medallionTop = y + math.floor((height - CARD.medallion) / 2)
        State.list:addMedallion(x + CARD.pad, medallionTop, CARD.medallion, composeMedallion(row))
        local textLeft = x + CARD.pad + CARD.medallion + CARD.textGap
        addDungeonWords(row, textLeft, y + 11, x + width - CARD.pad)
        State.list:addButton(x, y, width, height, row.handleClick, row.data)
        if row.isSelected then
            State.selectedRowTop, State.selectedRowBottom = y, y + height
        end
        return y + height + CARD.gap
    end
end

-- The game's group icon on a quest's row, only when sharing the quest would help: someone in the party could
-- take it but has not got it, and the game lets it be shared. A click offers it to the party.
local partyShare = { icon = { atlas = "friends-icon-friendsingroup" } }

---@return number count How many of the party have the quest too (the game tells, whatever addons they run)
function Log.getPartyCount(questId)
    if not (IsInGroup and IsInGroup()) then
        return 0
    end
    local count = 0
    for _, member in ipairs(ns.Party.getMembers(questId)) do
        count = count + (member.isOnQuest and 1 or 0)
    end
    return count
end

---@return boolean canShare Sharing the quest would help: a party member who has not got it could take it (or
---nothing says they could not), and the game lets it be shared
function Log.canShareWithParty(questId)
    if not (IsInGroup and IsInGroup()) or not (C_QuestLog.IsPushableQuest and C_QuestLog.IsPushableQuest(questId)) then
        return false
    end
    for _, member in ipairs(ns.Party.getMembers(questId)) do
        if not member.isOnQuest and (member.status.state == "can" or member.status.state == "unknown") then
            return true
        end
    end
    return false
end

---@param entries { questId: number }[] A zone's quests in the log
---@return number[] questIds Those worth sharing (Log.canShareWithParty), in the list's order
function Log.getShareableQuestIds(entries)
    local questIds = {}
    if not (IsInGroup and IsInGroup()) then
        return questIds
    end
    for _, entry in ipairs(entries) do
        if Log.canShareWithParty(entry.questId) then
            questIds[#questIds + 1] = entry.questId
        end
    end
    return questIds
end

local SHARE_GAP_SECONDS = 1 -- the game offers one quest at a time; another sent at once replaces the first

---Offers several quests to the party, one after another, as the game's Share button would each.
function Log.shareQuests(questIds)
    for position, questId in ipairs(questIds) do
        if position == 1 or not (C_Timer and C_Timer.After) then
            Log.shareQuest(questId)
        else
            C_Timer.After((position - 1) * SHARE_GAP_SECONDS, function()
                if ns.QuestState.isInLog(questId) then
                    Log.shareQuest(questId)
                end
            end)
        end
    end
end

function partyShare.show(button, questId)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.L("Share with your party"), 1, 0.82, 0)
    for _, member in ipairs(ns.Party.getMembers(questId)) do
        if not member.isOnQuest then
            ns.Party.addMemberToTooltip(GameTooltip, member)
        end
    end
    GameTooltip:AddLine(ns.L("Click to share"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

function partyShare.hide()
    GameTooltip:Hide()
end

function partyShare.share(questId)
    Log.shareQuest(questId)
end

-- A quest's row, drawn in steps: what leads it (the start's icon, or the tracking mark), the marks at its right
-- (each takes its room from the right and gives back where the next one ends), its title, its second line, its
-- warnings, and the row's own button under them all.
local RING_DASHED = MEDIA .. "RingDashed"
local RING_DASHED_COLOR = { 0.42, 0.38, 0.28 }
local NO_WARNINGS = {}

---The game's own glow round the chosen quest, as its quest log shows it; a gold box where the client lacks it.
local function addSelectionGlow(y, height)
    local width = State.list.width
    if List.hasGameArt("questlog-quest-glow-yellow") then
        State.list:addImage(2, y, width - 4, height, List.SELECTED_GLOW):SetDrawLayer("BORDER", 2) -- under the row's text
    else
        State.list:addRect(2, y, width - 4, height, SELECTED_EDGE)
        State.list:addRect(3, y + 1, width - 6, height - 2, SELECTED_FILL, 1)
    end
end

---The quest's mark, as on the map, is also how it is tracked: a tracked quest shows its coin with what it wants,
---an untracked one an empty dashed ring. Clicking it tracks or untracks.
local function addTrackingMark(y, questId, line)
    local ringLeft, ringTop, ringSize = 6, y + 2, 20
    if line.isTracked then
        -- The quest's mark exactly as on the map
        State.list:addMark(ringLeft, ringTop, ringSize, {
            kind = line.isReady and "turnIn" or "objective",
            questId = questId,
            number = line.number,
            glyph = ns.MapMarks.getQuestGlyph(questId),
            progress = line.isReady and 1 or line.progress or 0,
            isFocused = false,
            lines = {},
        })
    else
        State.list:addIcon(ringLeft, ringTop, ringSize, RING_DASHED, RING_DASHED_COLOR)
    end
    -- Its click area is a square just round the mark, the same whether tracked or not; the rest of the row below it
    -- selects the quest, as the row does
    local trackButton =
        State.list:addButton(ringLeft - 3, ringTop - 3, ringSize + 6, ringSize + 6, toggleTracked, questId)
    trackButton:SetFrameLevel((trackButton:GetFrameLevel() or 1) + 2) -- over the row's own button
    trackButton.padSkip = true -- with a controller, X tracks the quest (Gamepad.lua)
end

---What leads the row: the start's icon, the tracking mark of a quest in the log, or nothing.
---@return number left Where the row's text starts
local function addRowLead(y, questId, line)
    local indent = line.indent or 0
    if line.isIconSpaceKept and not line.icon then
        return 30 + indent -- no icon, but its text lines up with the rows that have one
    end
    if line.icon then
        local icon = State.list:addIcon(8 + indent, y + 4, 16, line.icon)
        if line.iconColour then
            -- A quest's "!" or "?" in its kind's colour, as on the map (line.isTurnInIcon: the "?")
            ns.MapMarks.dressQuestIcon(icon, line.iconColour, line.isTurnInIcon)
        end
        return 30 + indent
    end
    if line.isTracked ~= nil then
        addTrackingMark(y, questId, line)
        return 32
    end
    return 10 + indent
end

---@return number right Where the next mark ends
local function addChainMark(right, y, line)
    local _, textWidth = State.list:addText(
        line.chainText,
        right - 30,
        y + 7,
        { font = "GameFontHighlightSmall", color = COLORS.tan, width = 30, justify = "RIGHT", isSingleLine = true }
    )
    right = right - math.min(textWidth, 30) - 16
    -- (a quest that opens others without being a chain's step has the branching mark there: line.chainIcon)
    State.list:addIcon(right, y + 6, 12, line.chainIcon or CHAIN_ICON, COLORS.tan)
    return right - 4
end

---How many of the party are on it too, as the game's own quest log says before a quest's name ("[2]"): the
---players mark and the count.
---@return number right Where the next mark ends
local function addPartyCount(right, y, partyCount)
    local _, countWidth = State.list:addText(
        tostring(partyCount),
        right - 14,
        y + 7,
        { font = "GameFontHighlightSmall", color = COLORS.tan, width = 14, justify = "RIGHT", isSingleLine = true }
    )
    right = right - math.min(countWidth or 14, 14) - 15
    State.list:addIcon(right, y + 5, 13, MEDIA .. "GlyphPlayers", COLORS.tan)
    return right - 4
end

---The offer to share the quest with the party, when that would help.
---@return number right Where the next mark ends
local function addShareOffer(right, y, questId)
    right = right - 16
    State.list:addImage(right, y + 4, 16, 16, partyShare.icon, nil, nil, 1)
    local shareButton =
        State.list:addButton(right - 2, y + 2, 20, 20, partyShare.share, questId, partyShare.show, nil, partyShare.hide)
    shareButton:SetFrameLevel((shareButton:GetFrameLevel() or 1) + 2) -- over the row's own button, which takes the rest
    shareButton.padSkip = true -- the gamepad shares from the row's menu (Y)
    return right - 4
end

local function showVoiceHover(button, questId)
    ns.QuestText.showVoiceTooltip(button, questId)
end

local function hideVoiceHover()
    GameTooltip:Hide()
end

---The narration, only while it plays, waits paused or waits in the queue (with its place): click plays or stops it,
---right click takes it off the queue.
---@return number right Where the next mark ends
local function addVoiceButton(right, y, questId)
    local voiceState, voicePosition = ns.QuestText.getVoiceState(questId)
    if not voiceState or voiceState == "idle" then
        return right
    end
    if voiceState == "queued" then
        local _, numberWidth = State.list:addText(tostring(voicePosition or ""), right - 14, y + 7, {
            font = "GameFontHighlightSmall",
            color = ns.QuestText.VOICE_COLORS.queued,
            width = 14,
            justify = "RIGHT",
            isSingleLine = true,
        })
        right = right - math.min(numberWidth, 14) - 1
    end
    right = right - 14
    State.list:addIcon(right, y + 5, 14, ns.QuestText.VOICE_ICON, ns.QuestText.VOICE_COLORS[voiceState])
    local voiceButton = State.list:addButton(
        right - 3,
        y + 2,
        20,
        20,
        ns.QuestText.toggleVoice,
        questId,
        showVoiceHover,
        ns.QuestText.toggleVoiceQueue,
        hideVoiceHover
    )
    voiceButton:SetFrameLevel((voiceButton:GetFrameLevel() or 1) + 2) -- over the row's own button
    return right - 4
end

---The marks at the row's right, from the edge in: the quest's item, its chain step, the party on it, the offer to
---share it, its narration.
---@return number right Where the title must end
local function addRowMarks(y, questId, line)
    local right = State.list.width - 10
    if line.itemTexture then
        right = right - 16
        State.list:addIcon(right, y + 4, 16, line.itemTexture)
        right = right - 4
    end
    if line.chainText then
        right = addChainMark(right, y, line)
    end
    if (line.partyCount or 0) > 0 then
        right = addPartyCount(right, y, line.partyCount)
    end
    -- Before the chain step: the offer to share it with the party, when that would help
    if line.canShareWithParty then
        right = addShareOffer(right, y, questId)
    end
    return addVoiceButton(right, y, questId)
end

---The line under the title: what the quest is worth, quietly at its right, and what the row says of the quest
---(green after the game's tick when it is ready).
local function addSecondLine(textY, left, line)
    local width = State.list.width
    local subRight = width - 10
    if line.profitText then
        local _, profitWidth = State.list:addText(line.profitText, width - 10 - 110, textY, {
            font = "GameFontHighlightSmall",
            color = COLORS.tan,
            width = 110,
            justify = "RIGHT",
            isSingleLine = true,
        })
        subRight = width - 10 - math.min(profitWidth, 110) - 8
    end
    if not line.subText then
        return
    end
    local subLeft = left
    if line.isReady then
        -- The tick starts the green line it belongs to: the game's yellow check, as its quest log ticks a quest
        if List.hasGameArt("questlog-icon-checkmark-yellow") then
            State.list:addImage(left, textY, 13, 11, List.READY_CHECK)
        else
            State.list:addIcon(left, textY, 11, READY_ICON)
        end
        subLeft = left + 16
    end
    State.list:addText(line.subText, subLeft, textY, {
        font = "GameFontHighlightSmall",
        color = line.isReady and COLORS.green or COLORS.tan,
        width = subRight - subLeft,
        isSingleLine = true,
    })
end

---One quest in the list.
---@param line { handleClick: fun(questId: number)?, indent: number?, title: string, titleMark: string?, level: number, subText: string?, color: number[]?, isReady: boolean?, icon: string?, itemTexture: any, canShareWithParty: boolean?, chainText: string?, chainIcon: string?, partyCount: number?, warnings: string[]?, number: number?, progress: number?, isFocused: boolean?, canFocus: boolean? }
---@return number y Below the row
local function addListQuest(y, questId, line)
    local width = State.list.width
    local warnings = line.warnings or NO_WARNINGS
    local hasSecondLine = line.subText ~= nil or line.profitText ~= nil
    local height = 24 + (hasSecondLine and 15 or 0) + #warnings * 15
    local isSelected = selectedQuestIds[State.selectedTab] == questId
        and not (State.selectedTab == TAB_QUESTS and State.selectedLogZoneId)
    if isSelected then
        State.selectedRowTop, State.selectedRowBottom = y, y + height
        addSelectionGlow(y, height)
    end
    if line.isFocused then
        State.list:addRect(width - 5, y, 3, height, COLORS.gold, 2) -- the tracker's active quest: a gold bar down the row's right edge
    end
    local left = addRowLead(y, questId, line)
    local right = addRowMarks(y, questId, line)
    local title = ns.Widgets.formatQuestTitle(line.level, line.title, ns.QuestState.getGroupInfo(questId))
    State.list:addText(
        line.titleMark and (title .. " " .. line.titleMark) or title, -- (a dungeon's quest: its swirl)
        left,
        y + 5,
        {
            font = "GameFontNormal",
            width = right - left - 4,
            isSingleLine = true,
            color = line.color or ns.Widgets.getDifficultyColor(line.level), -- the glow alone marks the chosen quest
        }
    )
    addSecondLine(y + 21, left, line)
    local textY = y + 21 + (hasSecondLine and 15 or 0)
    for _, warning in ipairs(warnings) do
        State.list:addText(
            warning,
            left,
            textY,
            { font = "GameFontHighlightSmall", color = COLORS.amber, width = width - left - 10, isSingleLine = true }
        )
        textY = textY + 15
    end
    -- A click opens the quest on the page and highlights it on the map, which turns to it; shift-click links it
    -- in chat; a right click opens its menu (focus, track, share to chat or the party, abandon)
    local openMenu = line.canFocus and Log.openLogQuestMenu
        or (questId and not line.handleClick and Log.openAvailableQuestMenu)
        or nil
    local rowButton = State.list:addButton(
        2,
        y,
        width - 4,
        height,
        line.handleClick or selectQuest,
        questId,
        handleQuestEnter,
        openMenu,
        handleQuestLeave
    )
    rowButton.isQuestRow = questId ~= nil
    return y + height + 2
end

---A chain's step on a quest's row ("2/5"), or how many quests it opens ("+3", with List's branching mark).
---@return string? text Nil for a quest that is neither
function List.composeChainText(quest)
    if quest.chainIndex then
        return string.format("%d/%d", quest.chainIndex, quest.chainTotal)
    end
    local unlockCount = quest.unlockIds and #quest.unlockIds or 0
    if unlockCount > 0 then
        return "+" .. unlockCount
    end
    return nil
end

---The mark of what starts a quest to pick up: the item's own icon, an object's scroll, or the giver's "!".
function List.getStartTypeIcon(quest)
    if quest.startType == "item" then
        local icon = quest.itemId and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(quest.itemId)
        return icon or Style.ITEM_ICON
    end
    return quest.startType == "object" and Style.OBJECT_ICON or Style.GIVER_ICON
end

---While the quest database is still being read (the Available and Dungeons tabs need it): the list says so, the
---page stays empty, and the window is drawn again once it is read.
function List.drawDatabaseWait()
    State.list:addText(
        ns.L("Reading the quest database..."),
        10,
        8,
        { color = COLORS.tan, width = State.list.width - 20 }
    )
    State.list:finish(40)
    State.detail:finish(1)
    State.frame.status:SetText("")
    ns.Availability.prepare(Log.refresh)
end

---------------------------------------------------------------------------------------------------------------
-- What the Spoilers choices let the window name (ns.Spoilers). Fields, not locals: the file keeps its local names
-- few. In Guide each answers at once with "everything", and the tabs ask once a drawing, not once a row.

---@return string choice Which quests to pick up the window names: "all", "met" (givers the player met) or "none"
function List.getPickupChoice()
    return ns.Spoilers.isActive() and ns.Spoilers.getChoice("pickup") or "all"
end

---@return boolean isShown The Available tab is there: the player uses this addon's quests to pick up, and their
---Spoilers choice names some
function List.isAvailableTabShown()
    return ns.settings.shouldUseAvailableQuests == true and List.getPickupChoice() ~= "none"
end

---@return boolean isShown The Dungeons tab is there: the Spoilers choice tells of dungeons
function List.isDungeonsTabShown()
    return not ns.Spoilers.isActive() or ns.Spoilers.getChoice("dungeons") ~= "hidden"
end

---@param hasOwnQuests boolean? The player has quests of it in the log, or has done some there: a dungeon their own
---quests lead into is one they know of
---@return boolean isShown A dungeon may be named: dungeons shown; or "entered" and the player was inside, or has quests of it
function List.isDungeonShown(dungeonId, hasOwnQuests)
    if not ns.Spoilers.isActive() then
        return true
    end
    local choice = ns.Spoilers.getChoice("dungeons")
    if choice == "entered" then
        return hasOwnQuests == true or ns.Spoilers.hasEntered(dungeonId)
    end
    return choice == "shown"
end

---@return boolean isKnown A dungeon may be named where only its id is at hand (List.isDungeonShown): with the choice
---"entered", one not entered counts as known when the player has quests of it in the log, or done
function List.isDungeonKnown(dungeonId)
    if
        not ns.Spoilers.isActive()
        or ns.Spoilers.getChoice("dungeons") ~= "entered"
        or ns.Spoilers.hasEntered(dungeonId)
    then
        return List.isDungeonShown(dungeonId)
    end
    local run = ns.Availability.getDungeonRun(dungeonId)
    return #run.inLog > 0 or (run.doneCount or 0) > 0
end

---@return boolean isFound A quest to pick up the player has come across, for the pickup choice "met": its giver
---met; one from an item once the item is had or seen dropping; one from an object once its spot on the map is
---explored (an object cannot be met); one only the game knows stays, as the game's own "!" shows it
function List.isPickupFound(quest)
    if quest.startType == "item" then
        return quest.isItemInBags == true
            or (
                quest.itemId ~= nil
                and (ns.QuestState.getItemCount(quest.itemId) > 0 or ns.Spoilers.hasSeenDrop(quest.itemId))
            )
    elseif quest.startType == "object" then
        local place = quest.nearestPlace or (quest.places or {})[1]
        return place ~= nil
            and place.x >= 0
            and ns.Spoilers.isExplored(place.mapZoneId or place.groupZoneId or place.zoneId, place.x, place.y)
    end
    local npcIds = ns.Location.getStarterNpcIds(quest.questId)
    if #npcIds == 0 then
        return quest.isFromGame == true
    end
    for _, npcId in ipairs(npcIds) do
        if ns.Spoilers.hasMet(npcId) then
            return true
        end
    end
    return false
end

---@return table quest A quest to pick up as the pickup choice "Hints" tells it while it starts in the map's fog: a
---copy with no giver's name, no distance or way, no turn-in (its NPC is often the giver), and its place where its
---hint stands on the map (MapMarks.getHintPlace); quest.isPickupHinted, and quest.hintZoneName the zone it is in
local function composeHintedQuest(quest, key)
    local copy = { hintedKey = key }
    for key, value in pairs(quest) do
        copy[key] = value
    end
    local place = quest.nearestPlace or (quest.places or {})[1]
    local hintPlace = place and place.x >= 0 and ns.MapMarks.getHintPlace(place) or nil
    copy.starterName, copy.distance, copy.direction = nil, nil, nil
    copy.finisherName, copy.finisherPlace = nil, nil
    copy.nearestPlace, copy.places = hintPlace, { hintPlace }
    copy.isPickupHinted = true
    local zoneId = place and (place.groupZoneId or place.zoneId)
    copy.hintZoneName = zoneId and ns.Database.getZoneName(zoneId) or nil
    return copy
end

-- [a quest] = its hinted copy: a drawing asks for the same quests three or four times, and what is kept by a quest's
-- places (its areas on the map) would be worked out anew for each new copy
local hintedQuests = setmetatable({}, { __mode = "k" })

---@return table quest The quest's hinted copy (composeHintedQuest), the same one while nothing found or chosen changes
local function getHintedQuest(quest)
    local key = ns.Spoilers.getKey()
    local copy = hintedQuests[quest]
    if not copy or copy.hintedKey ~= key then
        copy = composeHintedQuest(quest, key)
        hintedQuests[quest] = copy
    end
    return copy
end

---@param choice string List.getPickupChoice(), asked once by the drawing
---@return table[] quests Those of the quests to pick up the choice lets be named; the same list when it names all.
---With "Hints" every quest is kept, those starting in land not explored yet as hints (getHintedQuest).
function List.keepToPickUp(quests, choice)
    if choice == "all" then
        return quests
    end
    local kept = {}
    if choice == "hints" then
        for index, quest in ipairs(quests) do
            -- (which are hints is Spoilers' rule, the map's too: the list names no giver the map keeps back)
            kept[index] = ns.Spoilers.isPickupHinted(quest) and getHintedQuest(quest) or quest
        end
        return kept
    end
    for _, quest in ipairs(choice == "met" and quests or {}) do
        if List.isPickupFound(quest) then
            kept[#kept + 1] = quest
        end
    end
    return kept
end

---@return table run A dungeon's run with only the quests to pick up the choice lets be named (those in the log and
---those done stay); the same run when it names all
function List.keepRunToPickUp(run, choice)
    if choice == "all" then
        return run
    end
    local kept = {}
    for key, value in pairs(run) do
        kept[key] = value
    end
    for _, key in ipairs({ "pickUp", "foundInside", "behindLeadIn", "notYet" }) do
        kept[key] = List.keepToPickUp(run[key] or {}, choice)
    end
    return kept
end

-- Shared with the other parts of the window
List.addListHeading = addListHeading
List.addListQuest = addListQuest
