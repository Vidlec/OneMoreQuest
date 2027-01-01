local addonName, ns = ... -- the addon's folder, which its pictures are read from
local CreateFrame = ns.CreateFrame -- (Core: frames made inside an open gamepad window)

-- The quest panels joined to the right side of the game's world map (see MapDock): a dark list, then the
-- selected quest on parchment, with actions under it. Two tabs: the quests in the log, grouped by where their
-- next step takes place, and the quests available in a zone.
local Log = {}
ns.Log = Log

-- The window is made of parts, each a file under Log\, loaded in this order:
--   Base          what every part shares: the look (ns.LogStyle), the window's state (ns.LogState), and actions on
--                 quests (ns.LogActions: select, focus, track, their menus)
--   List          the list on the left: headings and quest rows (ns.LogList)
--   QuestPage     the page on parchment: what its parts share, a quest of the log's page, a zone's page
--                 (ns.LogQuestPage, which the page's parts below share through)
--   PageHeader, PageRewards, PageChain, PageToDo, PageParty, HintLadder, AvailablePage
--                 the page's parts: its header, what a quest gives, the quests around it, its To do list, the party
--                 on it, the hint ladder, and the page of a quest to pick up
--   QuestsTab     the My quests tab (ns.LogQuestsTab)
--   AvailableTab  the Available tab: quests to pick up, dungeon runs (ns.LogAvailableTab)
--   SettingsView  the settings, drawn in the window (ns.LogSettingsView)
--   Window        the window itself and its public functions, ns.Log (ns.LogWindow for its own parts)
-- A part reaches another only through these tables. What is set once is copied into a local at the top of the
-- part that uses it; what changes (the selected tab, the shown quest) lives in ns.LogState and is read there.
local Style, State, Actions = {}, {}, {}
ns.LogStyle, ns.LogState, ns.LogActions = Style, State, Actions
ns.LogList, ns.LogQuestPage, ns.LogQuestsTab, ns.LogAvailableTab, ns.LogSettingsView, ns.LogWindow =
    {}, {}, {}, {}, {}, {}
ns.LogDiagram = {} -- the quest diagram, a window of its own opened from a quest's page
ns.LogDungeonsTab = {} -- the Dungeons tab: every dungeon with quests for the player
ns.LogDungeonPage = {} -- a dungeon's page on that tab: its runs, the party, what is left to win
ns.LogDungeonDiagram = {} -- a dungeon's runs as a diagram, in the quest diagram's window

local LIST_WIDTH, PAGE_WIDTH = 330, 330
local PANEL_WIDTH = LIST_WIDTH + PAGE_WIDTH + 4
local PAGE_CONTENT_WIDTH = PAGE_WIDTH - ns.Widgets.SCROLL_BAR_WIDTH -- the page itself; the scroll bar stands beside it
local BAR_HEIGHT = 40 -- the button bar under the page
-- Over the list: the tabs as pictures from the game's Group Finder
local TAB_ROW_HEIGHT = 37 -- the window's 3 of edge, then the tabs (34), nothing round them
local LIST_TOP = TAB_ROW_HEIGHT
local PAGE_TOP = 1 -- the quest page starts at the window's top: the tab row is only as wide as the list
local SEARCH_HEIGHT = 32
local LOW_LEVEL_BAR_HEIGHT = 30 -- the fixed line under the Available list
local ZONE_MENU_HEIGHT = 420 -- the location menu scrolls beyond this
local SCROLL_ARROW_HEIGHT = 18 -- the scroll bar's arrow buttons sit beyond its two ends
local PADDING = 14
local TAB_QUESTS, TAB_AVAILABLE, TAB_DUNGEONS = 1, 2, 3
local TAB_LABELS = { "My quests", "Available", "Dungeons" }
local READY_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\"
local MAX_OPEN_CHAIN = 5 -- longer chains fold their finished and later steps
local FILTERS = { "all", "ready", "tracked" }
local PAPER_FILL = { 0.85, 0.79, 0.64 }
local CHAIN_ICON = "Interface\\AddOns\\" .. addonName .. "\\Media\\Chain"
local GIVER_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local OBJECT_ICON = "Interface\\Icons\\INV_Scroll_03"
local ITEM_ICON = "Interface\\Icons\\INV_Misc_Note_01"

local COLORS = ns.Widgets.COLORS
local DOT = ns.Widgets.MIDDLE_DOT
local BACKGROUND = { 0.1, 0.075, 0.05 } -- the list: dark, in the warm brown of the frame's wood
local HEADER_BAR_LOW, HEADER_BAR_HIGH = { 0.23, 0.16, 0.09 }, { 0.31, 0.22, 0.13 }
local DUNGEON_NAME = { 0.91, 0.83, 1 }
local SWITCH_EDGE, SWITCH_TRACK = { 0.42, 0.32, 0.22 }, { 0.07, 0.05, 0.03 }
local RED_BUTTON_EDGE, RED_BUTTON_LIT = { 0.1, 0.04, 0.02 }, { 0.66, 0.13, 0.09 } -- tabs, where the game's own are missing
local BAR_BACKGROUND = { 0.13, 0.11, 0.08 }
local SELECTED_FILL = { 0.29, 0.24, 0.09 }
local SELECTED_EDGE = { 0.79, 0.64, 0.15 }

-- State.frame, State.list, State.detail: shared with the other parts, set further on
-- State.toggleButton: shared with the other parts, set further on
State.selectedTab = TAB_QUESTS
local selectedQuestIds = {} -- [tab] = questId
-- State.shownPlace: where "Show on map" leads
-- State.shownTurnInPlace: where "Show turn-in on map" leads
-- State.pickedZoneId: the zone the Available tab shows; nil follows the player
State.isPickingZone = false
State.isUpcomingShown = false
State.logFilter = "all"
-- State.selectedLogZoneId: set while the zone page is shown in place of a quest
State.isChainExpanded = false
State.isNarrow = false -- quest details on a page of their own (the setting): one pane, the list or a quest's page in its place
State.isPageSpread = false -- in the one pane: the quest's page in the list's place (opened by a click, or the controller's A)

---With the quest details on a page of their own, and the mouse: what was just opened (a quest clicked in the list,
---on the map, in the tracker) takes the one pane, in the list's place. The controller opens it with A instead
---(Gamepad.lua): its d-pad selects the quests as it moves over them.
function Log.spreadOpenedPage()
    if State.isNarrow and not (ns.Gamepad and ns.Gamepad.isGamepadUI()) then
        State.isPageSpread = true
    end
end
State.isDocked = false
State.isMapFollowPaused = false -- set while a button turns the map, so the Available list does not follow it
-- State.selectedAvailableQuest: the quest on the Available tab's page, with its giver and turn-in places
State.view = "quests" -- what the window shows: "quests" (the two tabs), "settings" or "chronicle"
State.isSettingsDrawn = false -- the last drawing was the settings, so the quest list's places are kept aside
State.settingsSectionIndex = 1 -- the section of the settings on the page
-- State.setLowLevelCount: defined with the Available tab
-- State.zoneDropdown: the Available tab's location, as the game's own dropdown, when the client has one
-- Which quests the list keeps (all, ready, tracked): the game's dropdown beside the search, and how many quests
-- each filter keeps, for its lines
local filterDropdown = { counts = {} }
-- State.lowLevelBar, State.lowLevelCheck, State.lowLevelLabel: the fixed line under the Available list
-- State.shownTab: the tab the list was last drawn for
-- State.scrollTargetQuestId: a quest chosen outside the list (on the map, in the tracker), to bring into view
-- State.selectedRowTop, State.selectedRowBottom: where the selected quest's row was drawn in the list
local listScrollByTab = {} -- how far each tab's list was scrolled when it was last shown
local listOpening = {} -- while the panels open: isOpening, and the scrollTop of the group to start the list at
local detailScrollByTab = {} -- the same for the page beside the list
local shownDetailSubjectByTab = {}
local shownSubjectByTab = {} -- what each tab's list was last about, to start at the top when that changes
-- State.mapQuestId: a quest just chosen by hand, whose zone the map should turn to

Log.PANEL_WIDTH = PANEL_WIDTH
State.searchText = ""

---A modified click that does something else than selecting: Shift (the game's chat-link click) puts the quest's
---link in the chat; Ctrl on a quest of the log puts it in focus (or lets go of it), as its Focus button does.
---@return boolean isHandled
local function handleModifiedClick(questId)
    if not questId then
        return false
    end
    if ns.QuestState.isLinkClick() then
        ns.QuestState.linkInChat(questId)
        return true
    end
    if State.selectedTab == TAB_QUESTS and ns.QuestState.isFocusClick() then
        Log.focusQuest(questId)
        return true
    end
    return false
end

---Turns the map to a zone, sliding to a spot in it when one is given, without the Available list following the
---map: the list keeps its location and its selected quest.
---@param place table? The spot; nil shows the zone
local function showPlaceOnMap(zoneId, place)
    State.isMapFollowPaused = true
    ns.MapDock.showQuestPlace(zoneId, place)
    State.isMapFollowPaused = false
end

---@return table[] places Where an available quest starts: its givers, or where the item that starts it is found
local function getStartPlaces(questId)
    local places = ns.Location.getStarterPlaces(questId)
    if #places > 0 then
        return places
    end
    local itemSource = ns.Location.getStartItemSource(questId)
    return itemSource and itemSource.places or {}
end

---An available quest picked up away from the map (a dungeon's quest given in The Barrens, a lead-in in a city):
---the map turns to where it starts, and the list stays where it is.
local function showAvailableQuestStart(questId)
    local places = getStartPlaces(questId)
    local shownZoneId = ns.MapDock.getShownZoneId()
    for _, place in ipairs(places) do
        if ns.Database.getParentZoneId(place.mapZoneId or 0) == shownZoneId or place.groupZoneId == shownZoneId then
            return -- on the map already
        end
    end
    if #places == 0 then
        return
    end
    local _, _, nearestPlace = ns.Geometry.getNearest(places, ns.Geometry.getPlayerPosition(), ns.Database.getUiMapId)
    nearestPlace = nearestPlace or places[1]
    showPlaceOnMap(nearestPlace.mapZoneId or nearestPlace.groupZoneId, nearestPlace.x >= 0 and nearestPlace or nil)
end

---A quest chosen by hand on the Available or Dungeons tab: the map turns to where it starts and slides to it, as
---for a quest in the log. The list stays on its location meanwhile, though the map now shows another zone.
local function showChosenQuestStart(quest)
    local place = quest.nearestPlace or quest.places[1]
    if place and place.x >= 0 then
        showPlaceOnMap(place.mapZoneId or place.groupZoneId, place)
    end
end

---A click on a quest in the list. The selected quest is the highlighted one: its page is open and the map
---shows it in full (on the Available tab: where it starts and ends). Clicking it again deselects it, which
---leaves nothing highlighted.
local function selectQuest(questId)
    if handleModifiedClick(questId) then
        return
    end
    -- With the settings open, a click opens the quest, even the one that was selected before
    local wasShowingSettings = State.view == "settings"
    State.view = "quests"
    local isSameQuest = not wasShowingSettings
        and selectedQuestIds[State.selectedTab] == questId
        and not (State.selectedTab == TAB_QUESTS and State.selectedLogZoneId)
    -- (in the one pane the list shows the open quest highlighted: a click opens its page again, it never closes it)
    if isSameQuest and not State.isNarrow then
        questId = nil
    end
    if questId then
        Log.spreadOpenedPage()
    end
    selectedQuestIds[State.selectedTab] = questId
    State.unfocusedSelection = nil -- (picked in the list: the map shows it again, Log.getSelectedQuestId)
    State.selectedLogZoneId, State.isChainExpanded = nil, false
    -- The map turns to the quest clicked; the window by itself opens no map for it: its page alone
    local isMapTurned = not Log.isAlone()
    State.mapQuestId = isMapTurned and questId or nil
    if questId and isMapTurned and State.selectedTab == TAB_AVAILABLE then
        showAvailableQuestStart(questId)
    end
    Log.refresh()
    ns.MapPins.queueRefresh()
end

local function selectZone(zoneId)
    State.view = "quests"
    State.selectedLogZoneId = zoneId
    Log.spreadOpenedPage()
    ns.MapDock.showZoneMap(zoneId)
    Log.refresh()
end

---Puts a quest in focus: it becomes the tracker's active quest, tracked first if it was not, and the one
---the map draws in full. Done again on the same quest, it takes the focus off.
local function focusQuest(questId)
    if questId == ns.Focus.get() then
        ns.Focus.set(nil) -- focusing the focused quest again lets go of it
        return
    end
    -- Only a tracked quest can be followed; when the game will not track it, it says why
    if ns.QuestState.addWatch(questId) then
        ns.Focus.set(questId)
    end
end

Log.focusQuest = focusQuest

local hoveredQuestIds = {} -- [tab] = the quest under the mouse in that tab's list

---Hovering a quest in the list highlights it on the map until the mouse moves on, as the game's quest log does.
local function handleQuestEnter(_, questId)
    hoveredQuestIds[State.selectedTab] = questId
    ns.MapPins.queueHoverRefresh() -- once the mouse rests on it, not for every row it crosses
end

local function handleQuestLeave()
    -- (whichever quest: a pooled row redrawn under a resting pointer holds another quest by the time it is left)
    if hoveredQuestIds[State.selectedTab] ~= nil then
        hoveredQuestIds[State.selectedTab] = nil
        ns.MapPins.queueHoverRefresh()
    end
end

local function toggleTracked(questId)
    if ns.QuestState.isWatched(questId) then
        C_QuestLog.RemoveQuestWatch(questId)
        ns.QuestState.forgetWatches()
        ns.Focus.handleQuestGone(questId, true) -- lets go of it everywhere, this list included; still in the log
    else
        ns.QuestState.addWatch(questId)
    end
    Log.refresh()
    ns.Tracker.queueRefresh()
end

local function refreshTracking()
    Log.refresh()
    ns.Tracker.queueRefresh()
end

---Adds "Untrack all quests" to a menu only while at least one quest is tracked.
---@return boolean isAdded Something was added
function Log.addUntrackAllQuestsMenuItem(root)
    local questIds = ns.QuestState.getWatchedQuestIds()
    if #questIds == 0 then
        return false
    end
    ns.Widgets.setMenuIcon(
        root:CreateButton(ns.L("Untrack all quests"), function()
            ns.QuestState.unwatchAll(questIds)
            refreshTracking()
        end),
        "untrack"
    )
    return true
end

---A zone's "Track all" and "Untrack all" in a right-click menu, as the game's tracker has them on its zone
---headings: each only when it would change something.
---@param questIds number[] The zone's quests in the log
---@return boolean isAdded Something was added (a zone with all of it tracked and none to track adds nothing)
function Log.addTrackMenuItems(root, questIds)
    local watchedCount = ns.QuestState.countWatched(questIds or {})
    if watchedCount < #(questIds or {}) then
        ns.Widgets.setMenuIcon(
            root:CreateButton(ns.L("Track all"), function()
                ns.QuestState.watchAll(questIds)
                refreshTracking()
            end),
            "track"
        )
    end
    if watchedCount > 0 then
        ns.Widgets.setMenuIcon(
            root:CreateButton(ns.L("Untrack all"), function()
                ns.QuestState.unwatchAll(questIds)
                refreshTracking()
            end),
            "untrack"
        )
    end
    return #(questIds or {}) > 0
end

---A quest menu's sharing (the quest list's, the tracker's): to chat; with the party, greyed while it cannot be
---shared (not in a group, or a quest the game will not share); and a translation addon's narration, when it has one.
---@param isInLog boolean The player has the quest: only then can it be shared with the party
function Log.addShareMenuItems(root, questId, isInLog)
    ns.Widgets.setMenuIcon(
        root:CreateButton(ns.L("Share to chat"), function()
            ns.QuestState.linkInChat(questId)
        end),
        "chat"
    )
    if isInLog then
        local share = root:CreateButton(ns.L("Share with the party"), function()
            Log.shareQuest(questId)
        end)
        ns.Widgets.setMenuIcon(share, "party")
        local canShare = C_QuestLog.IsPushableQuest
            and C_QuestLog.IsPushableQuest(questId)
            and IsInGroup
            and IsInGroup()
        if not canShare and share.SetEnabled then
            share:SetEnabled(false)
        end
    end
    ns.QuestText.addVoiceMenuItems(root, questId)
end

---A quest menu's first group in the quest list: the focus and the tracker, for a quest in the log.
function Log.addFocusMenuItems(root, questId)
    local isFocused = questId == ns.Focus.get()
    ns.Widgets.setMenuIcon(
        root:CreateButton(ns.L(isFocused and "Unfocus" or "Focus"), function()
            focusQuest(questId)
        end),
        "focus"
    )
    local isWatched = ns.QuestState.isWatched(questId)
    ns.Widgets.setMenuIcon(
        root:CreateButton(ns.L(isWatched and "Untrack" or "Track"), function()
            toggleTracked(questId)
        end),
        isWatched and "untrack" or "track"
    )
    root:CreateDivider()
end

---Right-click on a quest in the list: the game's menu of what can be done with it, in groups split by lines. A quest
---in the log can be focused, tracked, looked up, shared to chat and with the party, or abandoned; one to pick up can
---be looked up, shared to chat, or hidden.
function Log.openQuestMenu(questId, isInLog)
    if not MenuUtil or not questId then
        return
    end
    -- The game's menu belongs to a frame: the list it was opened from
    local canvas = Log.getListCanvas()
    ns.openMenu(canvas and canvas.content or UIParent, function(_, root)
        ns.Widgets.setMenuFonts(root) -- Czech letters in the game's menu
        ns.PublicAPI.tagQuestMenu(root, questId) -- other addons' entries after ours
        root:CreateTitle(ns.QuestText.getQuestName(questId) or ("Quest " .. questId))
        if isInLog then
            Log.addFocusMenuItems(root, questId)
        end
        ns.LogDiagram.addMenuItem(root, questId)
        ns.WowheadLink.addMenuItem(root, questId)
        root:CreateDivider()
        Log.addShareMenuItems(root, questId, isInLog)
        root:CreateDivider()
        if isInLog then
            ns.Widgets.setMenuIcon(
                root:CreateButton("|cffff5040" .. ns.L("Abandon") .. "|r", function()
                    Log.abandonQuest(questId)
                end),
                "abandon"
            )
        else
            -- One to pick up the player does not want offered (or the realm does not have): hidden till brought back
            ns.Widgets.setMenuIcon(
                root:CreateButton(ns.L("Hide this quest"), function()
                    ns.QuestHiding.hide(questId)
                end),
                "hide"
            )
        end
    end)
end

-- Fields, not locals: this file is near Lua's limit of locals in one chunk
function Log.openLogQuestMenu(questId)
    Log.openQuestMenu(questId, true)
end
function Log.openAvailableQuestMenu(questId)
    Log.openQuestMenu(questId, false)
end

---Gives a small window of the quest window's own (the drop window, the hint ladder) its flat look: a fill and a
---1px edge.
---@param edge number[] The edge's colour
---@param back number[] The fill's colour, its alpha 1 unless given
function Style.setEdged(frame, edge, back)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(back[1], back[2], back[3], back[4] or 1)
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
end

---Puts the flat cross the quest window's drawn parts use (Media\Close), lit on hover, in a small window's top
---right corner: a click hides the window.
---@param inset number How far from the window's top and right edges
---@return Button close
function Style.addCloseButton(window, inset)
    local close = CreateFrame("Button", nil, window)
    close:SetSize(14, 14)
    close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -inset, -inset)
    local crossFile = MEDIA .. "Close"
    local cross = close:CreateTexture(nil, "ARTWORK")
    cross:SetAllPoints(close)
    cross:SetTexture(crossFile)
    cross:SetVertexColor(0.85, 0.85, 0.85)
    local lit = close:CreateTexture(nil, "HIGHLIGHT")
    lit:SetAllPoints(close)
    lit:SetTexture(crossFile)
    lit:SetBlendMode("ADD")
    lit:SetAlpha(0.5)
    close:SetScript("OnClick", function()
        window:Hide()
    end)
    return close
end

local function isMatch(...)
    if State.searchText == "" then
        return true
    end
    for index = 1, select("#", ...) do
        local text = select(index, ...)
        if text and text:lower():find(State.searchText, 1, true) then
            return true
        end
    end
    return false
end

-- Shared with the other parts of the window
Style.BACKGROUND = BACKGROUND
Style.BAR_BACKGROUND = BAR_BACKGROUND
Style.BAR_HEIGHT = BAR_HEIGHT
Style.CHAIN_ICON = CHAIN_ICON
Style.UNLOCK_ICON = MEDIA .. "Unlock" -- a quest that opens others, where the chain's mark would stand
Style.COLORS = COLORS
-- Where an integration stands, by meaning (the settings' Integrations page): in play green, held back grey, failing red
Style.INTEGRATION_STATE_COLORS = {
    active = COLORS.green,
    waiting = COLORS.grey,
    absent = COLORS.grey,
    off = COLORS.grey,
    stopped = { 1, 0.35, 0.29 },
}
-- Its small tags: what it gives (a chip), who made it (a badge)
Style.INTEGRATION_CHIP = { rim = { 0.42, 0.32, 0.16 }, ground = { 0.16, 0.13, 0.09 }, text = { 0.9, 0.84, 0.69 } }
Style.INTEGRATION_BADGE = { rim = { 0.33, 0.33, 0.33 }, ground = { 0.1, 0.09, 0.08 }, text = { 0.73, 0.73, 0.73 } }
Style.DOT = DOT
Style.DUNGEON_NAME = DUNGEON_NAME
Style.FILTERS = FILTERS
Style.GIVER_ICON = GIVER_ICON
Style.LOCK_ICON = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK" -- the game's padlock, for a quest that cannot be taken yet
Style.HEADER_BAR_HIGH = HEADER_BAR_HIGH
Style.HEADER_BAR_LOW = HEADER_BAR_LOW
Style.ITEM_ICON = ITEM_ICON
Style.LIST_WIDTH = LIST_WIDTH
Style.LOW_LEVEL_BAR_HEIGHT = LOW_LEVEL_BAR_HEIGHT
Style.MAX_OPEN_CHAIN = MAX_OPEN_CHAIN
Style.MEDIA = MEDIA
Style.OBJECT_ICON = OBJECT_ICON
Style.PADDING = PADDING
Style.PAGE_CONTENT_WIDTH = PAGE_CONTENT_WIDTH
Style.PAGE_TOP = PAGE_TOP
Style.PAGE_WIDTH = PAGE_WIDTH
Style.PANEL_WIDTH = PANEL_WIDTH
Style.PAPER_FILL = PAPER_FILL
Style.READY_ICON = READY_ICON
Style.RED_BUTTON_EDGE = RED_BUTTON_EDGE
Style.RED_BUTTON_LIT = RED_BUTTON_LIT
Style.SCROLL_ARROW_HEIGHT = SCROLL_ARROW_HEIGHT
Style.SEARCH_HEIGHT = SEARCH_HEIGHT
Style.SELECTED_EDGE = SELECTED_EDGE
Style.SELECTED_FILL = SELECTED_FILL
Style.SWITCH_EDGE = SWITCH_EDGE
Style.SWITCH_TRACK = SWITCH_TRACK
Style.TAB_AVAILABLE = TAB_AVAILABLE
Style.TAB_DUNGEONS = TAB_DUNGEONS
Style.TAB_LABELS = TAB_LABELS
Style.TAB_QUESTS = TAB_QUESTS
Style.TAB_ROW_HEIGHT = TAB_ROW_HEIGHT
Style.SECTIONS_WIDTH = 210 -- the settings' sections and the chronicle's chapters: narrower than the quest list, so the page gets the room
Style.BACK_ARROW_MARKUP = "|TInterface\\Buttons\\UI-SpellbookIcon-PrevPage-Up:22:22:-4:0|t" -- the game's back arrow, before a way back's words
Style.LIST_TOP = LIST_TOP
-- The tabs' marks, before their names: the quest log's ?, the ! of quests to pick up (the Dungeons tab's swirl is
-- Widgets.getDungeonMarkup)
-- The newer quest log's gold frame, drawn round a card in nine pieces (Canvas:addNineSliceFrame): the dungeons in the
-- list and a run's quests on a dungeon's page. A corner is 24 of the art's pixels drawn in 12, so its gold edge keeps
-- half its width, as the newer quest log draws it
Style.GOLD_FRAME = { atlas = "questlog-frame", margin = 24, corner = 12 }
Style.TAB_MARKS = { "Interface\\GossipFrame\\ActiveQuestIcon", "Interface\\GossipFrame\\AvailableQuestIcon" }
-- Each tab's picture, from the game's Group Finder: the open road, the green wilds, a dungeon's hall
-- The tabs' pictures, from the Group Finder: the open road, the green wilds, and for Dungeons the delves' violet hall,
-- the violet a dungeon's page shades into
Style.TAB_PICTURES = { "groupfinder-button-questing", "groupfinder-button-custom-pve", "groupfinder-button-delves" }
Style.ZONE_MENU_HEIGHT = ZONE_MENU_HEIGHT
State.detailScrollByTab = detailScrollByTab
State.filterDropdown = filterDropdown
Actions.focusQuest = focusQuest
Actions.handleQuestEnter = handleQuestEnter
Actions.handleQuestLeave = handleQuestLeave
State.hoveredQuestIds = hoveredQuestIds
Actions.isMatch = isMatch
State.listOpening = listOpening
State.listScrollByTab = listScrollByTab
Actions.selectQuest = selectQuest
Actions.showChosenQuestStart = showChosenQuestStart
Actions.showPlaceOnMap = showPlaceOnMap
Actions.selectZone = selectZone
State.selectedQuestIds = selectedQuestIds
State.shownDetailSubjectByTab = shownDetailSubjectByTab
State.shownSubjectByTab = shownSubjectByTab
Actions.toggleTracked = toggleTracked
