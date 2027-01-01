-- Tests: the kinds other addons give through the public API beyond quest texts and prices: a nameplate addon's own
-- plates ("nameplates"), and an addon's own things in the tracker ("tracker").

---Runs one module's create, as the login does
local function createModule(ns, name)
    for _, module in ipairs(ns.getModules()) do
        if module.name == name and module.create then
            module.create()
        end
    end
end

---A stand-in for one of the game's widgets: a frame (it can hold others) or a region (a texture, a text)
local function createRegion(isFrame, extra)
    local region = {
        GetObjectType = function()
            return isFrame and "Frame" or "Texture"
        end,
        IsForbidden = function()
            return false
        end,
    }
    if isFrame then
        region.GetFrameLevel = function()
            return 5
        end
        region.CreateTexture = function() end
    end
    for key, value in pairs(extra or {}) do
        region[key] = value
    end
    return region
end

local WANT = { kind = "kill", questId = 10, label = "Bandit", fulfilled = 2, required = 8, isDone = false }

---@return table options What the plates show, as Nameplates.composeOptions gives it
local function composePlateOptions(look, side)
    return {
        look = look,
        side = side,
        scale = 0.8,
        max = 3,
        isDetailed = true,
        isCountShown = true,
        isChanceShown = false,
        areNamesShown = false,
        isColored = false,
        isDoneShown = false,
    }
end

test("a nameplate addon's own plate: the parts stand on it, checked, the game's plate where it draws none", function()
    local ns = createAddon()
    local hostFrame, hostBar, hostName = createRegion(true), createRegion(false), createRegion(false)
    local forbidden = createRegion(true, {
        IsForbidden = function()
            return true
        end,
    })
    local redraw
    local registered = OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "FancyPlates",
        by = "FancyPlates",
        label = "Fancy Plates",
        providers = {
            nameplates = {
                start = function(askRedraw)
                    redraw = askRedraw
                end,
                getPlate = function(unit)
                    if unit == "nameplate1" then
                        return { frame = hostFrame, bar = hostBar, name = hostName, left = "not a region" }
                    elseif unit == "nameplate2" then
                        return { frame = forbidden, bar = hostBar }
                    elseif unit == "nameplate3" then
                        return { frame = {}, bar = hostBar }
                    end
                    return nil
                end,
            },
        },
    })
    expectEqual(registered, true, "registered")
    local Anchors = ns.NameplateAnchors
    local gamePlate = { UnitFrame = { healthBar = createRegion(false), name = createRegion(false) } }
    local found = Anchors.find(gamePlate, "nameplate1")
    expectEqual(found.isHost and found.frame == hostFrame, true, "its own frame")
    expectEqual(found.bar == hostBar and found.name == hostName, true, "its bar and its name")
    expectEqual(Anchors.getLeft(found) == hostBar, true, "a left that is no region: the bar")
    for _, unit in ipairs({ "nameplate2", "nameplate3", "nameplate4" }) do
        found = Anchors.find(gamePlate, unit)
        expectEqual(found.isHost == false and found.frame == gamePlate.UnitFrame, true, "the game's plate: " .. unit)
        expectEqual(found.bar == gamePlate.UnitFrame.healthBar, true, "and its bar: " .. unit)
    end
    -- Drawn: the lines start at its bar's left edge, the icons beside its bar
    local plate = { UnitFrame = gamePlate.UnitFrame }
    ns.NameplateParts.draw(plate, "nameplate1", { WANT }, composePlateOptions("lines", "bottom"))
    local glyph = plate.oneMoreQuestParts.lines[1].glyph
    expectEqual(glyph.points[1][2] == hostBar, true, "a line under its bar")
    ns.NameplateParts.draw(plate, "nameplate1", { WANT }, composePlateOptions("icons", "right"))
    expectEqual(plate.oneMoreQuestParts.marks[1].points[1][2] == hostBar, true, "an icon beside its bar")
    -- Started once the login settled, with a way to ask for the plates again
    expectEqual(redraw, nil, "not started before the login")
    createModule(ns, "NameplateAnchors")
    expectEqual(type(redraw), "function", "started")
    local redrawn = 0
    ns.Nameplates.redraw = function()
        redrawn = redrawn + 1
    end
    redraw()
    expectEqual(redrawn, 1, "its plates drawn again when it asks")
end)

test("a nameplate addon that errors is counted, and the game's plate is used meanwhile", function()
    local ns = createAddon()
    local savedHandler, caught = geterrorhandler, 0
    geterrorhandler = function()
        return function()
            caught = caught + 1
        end
    end
    OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "BrokenPlates",
        by = "BrokenPlates",
        providers = {
            nameplates = {
                getPlate = function()
                    error("broken")
                end,
            },
        },
    })
    local plate = { UnitFrame = { healthBar = createRegion(false) } }
    expectEqual(ns.NameplateAnchors.find(plate, "nameplate1").frame == plate.UnitFrame, true, "the game's plate")
    expectEqual(caught, 1, "the error said")
    geterrorhandler = savedHandler
end)

---An addon tracking reagents to gather: its sections, how often it was asked, the clicks it got
local function registerGatherer(sections)
    local gatherer = { asked = 0, clicks = {} }
    gatherer.sections = sections
    OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "Gatherer",
        by = "Gatherer",
        label = "Gatherer",
        providers = {
            tracker = {
                start = function(onChange)
                    gatherer.onChange = onChange
                end,
                getSections = function()
                    gatherer.asked = gatherer.asked + 1
                    return gatherer.sections
                end,
                onClick = function(sectionId, lineId, mouseButton)
                    gatherer.clicks[#gatherer.clicks + 1] = tostring(sectionId)
                        .. ","
                        .. tostring(lineId)
                        .. ","
                        .. mouseButton
                end,
            },
        },
    })
    return gatherer
end

test("another addon's tracker sections: checked and copied", function()
    local ns = createAddon()
    local manyLines = {}
    for index = 1, 30 do
        manyLines[index] = { text = "Line " .. index }
    end
    registerGatherer({
        {
            id = "smelting",
            title = "Smelting |cffff0000red|r",
            lines = {
                { id = 2770, text = "Copper Ore", have = 3.7, need = 10, itemId = 2770 },
                { text = string.rep("x", 300), have = -4, need = 2 },
                { text = "Nothing needed", have = 5, need = 0 },
                { text = "Done by its addon", isDone = true, icon = "Interface\\Icons\\INV_Ore_Copper_01" },
                { text = "A bad icon", icon = "|TInterface\\Icons\\X:0|t" },
                { have = 1, need = 2 }, -- no text: left out
                "not a line",
            },
        },
        { title = "No id: its title is its id", lines = manyLines },
        { id = "untitled", lines = {} }, -- no title: left out
    })
    local shown = ns.TrackerSections.getShown()
    expectEqual(#shown, 2, "the sections with a title")
    local first = shown[1].section
    expectEqual(first.title, "Smelting ||cffff0000red||r", "its title plain text")
    expectEqual(shown[1].key, "Gatherer:smelting", "its fold kept by the addon's id and its own")
    expectEqual(#first.lines, 5, "the lines with a text")
    local ore = first.lines[1]
    expectEqual(ore.have .. "/" .. ore.need .. " " .. tostring(ore.isDone), "3/10 false", "counts whole numbers")
    expectEqual(#first.lines[2].text, 120, "a long text cut")
    expectEqual(first.lines[2].have, 0, "a count below zero is none")
    expectEqual(first.lines[3].need, nil, "nothing needed: no count")
    expectEqual(first.lines[4].isDone and first.lines[4].icon ~= nil, true, "done as its addon says, its icon")
    expectEqual(first.lines[5].icon, nil, "an escape code is no icon")
    expectEqual(shown[2].section.id, "No id: its title is its id", "a section without an id: its title")
    expectEqual(#shown[2].section.lines, 20, "at most twenty lines")
end)

test("another addon's tracker sections: drawn under the quests, asked only after a change, clicked", function()
    local ns = createAddon()
    local gatherer = registerGatherer({
        {
            id = "smelting",
            title = "Smelting",
            lines = {
                { id = 2770, text = "Copper Ore", have = 3, need = 10, icon = 135232 },
                { text = "Tin Ore", have = 4, need = 4 },
            },
        },
    })
    createModule(ns, "TrackerSections")
    expectEqual(type(gatherer.onChange), "function", "started at login")
    ns.Tracker.create()
    ns.Tracker.refresh()
    local function readLines()
        local texts = {}
        for _, line in ipairs(ns.Tracker.getDrawnLines()) do
            texts[#texts + 1] = line.left .. "|" .. line.right
        end
        return table.concat(texts, ";")
    end
    expectEqual(readLines(), "Smelting|1;|cffffd1003/10|r Copper Ore|;4/4 Tin Ore|", "a heading and its lines")
    local asked = gatherer.asked
    ns.Tracker.refresh()
    ns.Tracker.refresh()
    expectEqual(gatherer.asked, asked, "drawn again for nothing new: not asked")
    gatherer.sections[1].lines[1].have = 10
    gatherer.onChange()
    expectEqual(gatherer.asked, asked + 1, "asked again once it said something changed")
    expectEqual(readLines():find("10/10 Copper Ore", 1, true) ~= nil, true, "and drawn: " .. readLines())
    -- A line's click goes to its addon; the heading folds it
    local drawn = ns.Tracker.getDrawnLines()
    drawn[2].row:GetScript("OnClick")(drawn[2].row, "LeftButton")
    drawn[3].row:GetScript("OnClick")(drawn[3].row, "LeftButton") -- (no id: no click)
    drawn[1].row:GetScript("OnClick")(drawn[1].row, "RightButton")
    expectEqual(table.concat(gatherer.clicks, ";"), "smelting,2770,LeftButton;smelting,nil,RightButton", "clicks")
    drawn[1].row:GetScript("OnClick")(drawn[1].row, "LeftButton")
    expectEqual(readLines(), "+ Smelting|", "folded")
    expectEqual(ns.settings.collapsedTrackerSections["Gatherer:smelting"], true, "kept with the settings")
end)

---The game's recipe tracking, as Forever has it: one tracked recipe (Justicar's Pauldrons) of three reagent slots,
---one of them optional, and a currency; Solid Grinding Stone's name not sent by the server yet
local function installRecipeGame()
    local game =
        { tracked = { 16664 }, opened = {}, untracked = {}, requested = {}, names = { [3860] = "Mithril Bar" } }
    local saved = { C_TradeSkillUI, C_Item, C_CurrencyInfo, ItemUtil, IsModifiedClick, RETRIEVING_ITEM_INFO }
    C_TradeSkillUI = {
        GetRecipesTracked = function(isRecraft)
            return isRecraft and {} or game.tracked
        end,
        GetRecipeSchematic = function()
            return {
                name = "Justicar's Pauldrons",
                reagentSlotSchematics = {
                    { required = true, quantityRequired = 20, reagents = { { itemID = 3860 } } },
                    { required = true, quantityRequired = 2, reagents = { { itemID = 7966 } } },
                    { required = false, quantityRequired = 1, reagents = { { itemID = 9999 } } },
                    { required = true, quantityRequired = 5, reagents = { { currencyID = 99 } } },
                },
            }
        end,
        IsRecipeProfessionLearned = function()
            return true
        end,
        OpenRecipe = function(recipeId)
            game.opened[#game.opened + 1] = recipeId
        end,
        SetRecipeTracked = function(recipeId, isTracked)
            game.untracked[#game.untracked + 1] = recipeId .. "," .. tostring(isTracked)
        end,
        GetRecipeLink = function() end,
    }
    C_Item = {
        GetItemNameByID = function(itemId)
            return game.names[itemId]
        end,
        RequestLoadItemDataByID = function(itemId)
            game.requested[#game.requested + 1] = itemId
        end,
        GetItemCount = function(itemId)
            return itemId == 3860 and 26 or 1
        end,
        GetItemIconByID = function()
            return 133232
        end,
    }
    C_CurrencyInfo = {
        GetCurrencyInfo = function()
            return { name = "Honor", quantity = 3, iconFileID = 463448 }
        end,
    }
    ItemUtil, RETRIEVING_ITEM_INFO = nil, "Retrieving item information"
    IsModifiedClick = function()
        return false
    end
    function game.restore()
        C_TradeSkillUI, C_Item, C_CurrencyInfo, ItemUtil, IsModifiedClick, RETRIEVING_ITEM_INFO = unpack(saved, 1, 6)
    end
    return game
end

test("the recipes tracked in a profession window: in the tracker with their reagents, as the game's tracker", function()
    local ns = createAddon()
    local game = installRecipeGame()
    createModule(ns, "TrackerSections")
    ns.Tracker.create()
    ns.Tracker.refresh()
    local function readLines()
        local texts = {}
        for _, line in ipairs(ns.Tracker.getDrawnLines()) do
            texts[#texts + 1] = line.left .. "|" .. line.right
        end
        return table.concat(texts, ";")
    end
    expectEqual(
        readLines(),
        "Professions|;Justicar's Pauldrons|2;26/20 Mithril Bar|;|cffffd1001/2|r Retrieving item information|;"
            .. "|cffffd1003/5|r Honor|",
        "under Professions, the recipe, then each reagent it needs (the optional one left out)"
    )
    -- The group's heading folds it, as the game's tracker folds its parts
    local heading = ns.Tracker.getDrawnLines()[1]
    heading.row:GetScript("OnClick")(heading.row, "LeftButton")
    expectEqual(readLines(), "Professions|", "folded")
    heading.row:GetScript("OnClick")(heading.row, "LeftButton")
    expectEqual(table.concat(game.requested, ","), "7966", "the name not sent yet asked of the server")
    -- The name comes: drawn again
    game.names[7966] = "Solid Grinding Stone"
    for _, module in ipairs(ns.getModules()) do
        if module.name == "TrackedRecipes" then
            module.events.ITEM_DATA_LOAD_RESULT(7966, true)
        end
    end
    ns.Tracker.refresh()
    expectEqual(readLines():find("1/2|r Solid Grinding Stone", 1, true) ~= nil, true, "its name: " .. readLines())
    -- A click on a reagent opens the recipe; the right click's menu stops tracking it
    local drawn = ns.Tracker.getDrawnLines()
    drawn[3].row:GetScript("OnClick")(drawn[3].row, "LeftButton")
    expectEqual(table.concat(game.opened, ","), "16664", "the recipe opened")
    local buttons = {}
    local root = {
        CreateTitle = function() end,
        CreateButton = function(_, text, callback)
            buttons[text] = callback
            return {}
        end,
    }
    local savedMenu = MenuUtil
    MenuUtil = {
        CreateContextMenu = function(owner, generator)
            generator(owner, root)
        end,
    }
    drawn[2].row:GetScript("OnClick")(drawn[2].row, "RightButton")
    MenuUtil = savedMenu
    expectEqual(buttons["Open recipe"] ~= nil, true, "the menu opens the recipe")
    buttons["Untrack"]()
    expectEqual(table.concat(game.untracked, ","), "16664,false", "and stops tracking it")
    -- No recipe tracked: nothing drawn
    game.tracked = {}
    for _, module in ipairs(ns.getModules()) do
        if module.name == "TrackedRecipes" then
            module.events.TRACKED_RECIPE_UPDATE(16664, false)
        end
    end
    ns.Tracker.refresh()
    expectEqual(readLines(), "", "no recipe, no section")
    game.restore()
end)

---The game's collections tracking, as Forever has it: an appearance tracked, dropped by a boss whose place is known,
---and a mount sold by a vendor not yet known to the client
local function installCollectionsGame()
    local APPEARANCE, MOUNT, VENDOR, ENCOUNTER = 0, 1, 1, 2
    local game = { tracked = { [APPEARANCE] = { 4001 }, [MOUNT] = { 77 } }, stopped = {}, opened = {}, waypoint = nil }
    local saved = { C_ContentTracking, C_SuperTrack, ContentTrackingUtil, Enum.ContentTrackingType }
    local savedEnums = {
        Enum.ContentTrackingTargetType,
        Enum.ContentTrackingResult,
        Enum.ContentTrackingStopType,
    }
    Enum.ContentTrackingType = { Appearance = APPEARANCE, Mount = MOUNT }
    Enum.ContentTrackingTargetType = { Vendor = VENDOR, JournalEncounter = ENCOUNTER, Achievement = 3, Profession = 4 }
    Enum.ContentTrackingResult = { Success = 0, DataPending = 1, Failure = 2 }
    Enum.ContentTrackingStopType = { Manual = 0, Collected = 1 }
    local names = { [4001] = "Deadman's Hand", [77] = "Swift Raptor" }
    C_ContentTracking = {
        GetCollectableSourceTrackingEnabled = function()
            return true
        end,
        GetCollectableSourceTypes = function()
            return { APPEARANCE, MOUNT }
        end,
        GetTrackedIDs = function(trackableType)
            return game.tracked[trackableType] or {}
        end,
        GetCurrentTrackingTarget = function(trackableType)
            return trackableType == APPEARANCE and ENCOUNTER or VENDOR, trackableType == APPEARANCE and 501 or 601
        end,
        GetTitle = function(_, trackableId)
            return names[trackableId]
        end,
        GetObjectiveText = function(targetType)
            return targetType == ENCOUNTER and "Drops from Mr. Smite" or nil
        end,
        GetBestMapForTrackable = function()
            return 0, 1581
        end,
        IsNavigable = function()
            return 0, true
        end,
        GetWaypointText = function()
            return "Enter the Deadmines"
        end,
        IsTracking = function(trackableType, trackableId)
            return game.tracked[trackableType][1] == trackableId
        end,
        StopTracking = function(trackableType, trackableId, stopType)
            game.stopped[#game.stopped + 1] = trackableId .. "," .. stopType
            game.tracked[trackableType] = {}
        end,
    }
    C_SuperTrack = {
        GetSuperTrackedContent = function()
            return game.waypoint and APPEARANCE, game.waypoint
        end,
        SetSuperTrackedContent = function(_, trackableId)
            game.waypoint = trackableId
        end,
    }
    ContentTrackingUtil = {
        ProcessChatLink = function()
            return false
        end,
        OpenMapToTrackable = function(_, trackableId)
            game.opened[#game.opened + 1] = trackableId
        end,
    }
    function game.restore()
        C_ContentTracking, C_SuperTrack, ContentTrackingUtil, Enum.ContentTrackingType = unpack(saved, 1, 4)
        Enum.ContentTrackingTargetType, Enum.ContentTrackingResult, Enum.ContentTrackingStopType =
            unpack(savedEnums, 1, 3)
    end
    return game
end

test("what is tracked from the collections: in the tracker, where it comes from and the way there", function()
    local ns = createAddon()
    local game = installCollectionsGame()
    local savedModified = IsModifiedClick
    IsModifiedClick = function()
        return false
    end
    createModule(ns, "TrackerSections")
    ns.Tracker.create()
    ns.Tracker.refresh()
    local function readLines()
        local texts = {}
        for _, line in ipairs(ns.Tracker.getDrawnLines()) do
            texts[#texts + 1] = line.left .. "|" .. line.right
        end
        return table.concat(texts, ";")
    end
    expectEqual(
        readLines(),
        "Collections|;Deadman's Hand|;Drops from Mr. Smite|;Swift Raptor|;Retrieving information|",
        "each with where it comes from (a heading of words alone has no count)"
    )
    -- Made the waypoint from its menu: the way's next step under it
    local buttons = {}
    local root = {
        CreateTitle = function() end,
        CreateButton = function(_, text, callback)
            buttons[text] = callback
            return {}
        end,
    }
    local savedMenu = MenuUtil
    MenuUtil = {
        CreateContextMenu = function(owner, generator)
            generator(owner, root)
        end,
    }
    local drawn = ns.Tracker.getDrawnLines()
    drawn[2].row:GetScript("OnClick")(drawn[2].row, "RightButton")
    MenuUtil = savedMenu
    buttons["Set a waypoint"]()
    local module
    for _, each in ipairs(ns.getModules()) do
        module = each.name == "TrackedCollectables" and each or module
    end
    module.events.SUPER_TRACKING_CHANGED()
    ns.Tracker.refresh()
    expectEqual(readLines():find("Drops from Mr. Smite|;Enter the Deadmines|", 1, true) ~= nil, true, readLines())
    -- A click opens the map to it; collected, it stops being tracked
    drawn = ns.Tracker.getDrawnLines()
    drawn[3].row:GetScript("OnClick")(drawn[3].row, "LeftButton")
    expectEqual(table.concat(game.opened, ","), "4001", "the map opened to it")
    module.events.TRANSMOG_COLLECTION_SOURCE_ADDED(4001)
    expectEqual(table.concat(game.stopped, ","), "4001,1", "collected: no longer tracked")
    module.events.CONTENT_TRACKING_UPDATE(0, 4001, false)
    ns.Tracker.refresh()
    expectEqual(readLines(), "Collections|;Swift Raptor|;Retrieving information|", "gone from the tracker")
    IsModifiedClick = savedModified
    game.restore()
end)

test(
    "EllesmereUI's own nameplates: OneMoreQuest's parts stand on them, a unit it has no plate for stays the game's",
    function()
        local ns = createAddon()
        local isShown = true
        local plate = createRegion(true, {
            IsShown = function()
                return isShown
            end,
        })
        plate.health, plate.name = createRegion(true), createRegion(false)
        _G.EllesmereNameplates_NS = { plates = { nameplate1 = plate } }
        createModule(ns, "NameplateAnchors") -- (started: it watches for plates of its own)
        local integration = ns.Integrations.get("EllesmereUINameplates")
        expectEqual(ns.Integrations.getState(integration), "active", "in play while it keeps its plates")
        local gamePlate = { UnitFrame = { healthBar = createRegion(false), name = createRegion(false) } }
        local found = ns.NameplateAnchors.find(gamePlate, "nameplate1")
        expectEqual(found.isHost and found.frame == plate, true, "on its plate")
        expectEqual(found.bar == plate.health and found.name == plate.name, true, "its health bar and its name")
        expectEqual(
            ns.NameplateAnchors.find(gamePlate, "nameplate2").isHost,
            false,
            "a unit it has no plate for: the game's"
        )
        -- Its cast bar, under the health bar while the creature casts: the lines under the bar make way for it
        local isCasting, hooks, redrawn = false, {}, {}
        plate.cast = createRegion(true, {
            IsShown = function()
                return isCasting
            end,
            HookScript = function(_, script, handler)
                hooks[script] = handler
            end,
        })
        local savedNameplates = ns.Nameplates
        ns.Nameplates = {
            update = function(unit)
                redrawn[#redrawn + 1] = unit
            end,
        }
        expectEqual(ns.NameplateAnchors.find(gamePlate, "nameplate1").under, nil, "not casting: nothing under the bar")
        expectEqual(hooks.OnShow ~= nil and hooks.OnHide ~= nil, true, "its cast bar is watched")
        isCasting = true
        hooks.OnShow(plate.cast)
        expectEqual(table.concat(redrawn, ","), "nameplate1", "a cast begun draws that plate again")
        expectEqual(ns.NameplateAnchors.find(gamePlate, "nameplate1").under, plate.cast, "casting: the cast bar")
        isCasting = false
        hooks.OnHide(plate.cast)
        expectEqual(#redrawn, 2, "and the cast over, once more")
        ns.Nameplates = savedNameplates
        isShown = false
        expectEqual(ns.NameplateAnchors.find(gamePlate, "nameplate1").isHost, false, "its plate hidden: the game's")
        _G.EllesmereNameplates_NS = nil
        expectEqual(ns.Integrations.getState(integration), "absent", "without EllesmereUI: its addon not enabled")
    end
)

test("tracker button drag reports live slot geometry only to opted-in providers outside combat", function()
    local ns = createAddon()
    local api = OneMoreQuestAPI.GetInterface(1)
    local updates, placements, legacyPlacements = {}, {}, {}
    expectEqual(api.RegisterIntegration({
        id = "DragButtons",
        label = "Drag Buttons",
        providers = {
            trackerButtons = {
                place = function(slots)
                    placements[#placements + 1] = slots
                end,
                move = function(slots)
                    updates[#updates + 1] = slots
                end,
            },
        },
    }), true, "register drag-aware provider")
    expectEqual(api.RegisterIntegration({
        id = "LegacyButtons",
        label = "Legacy Buttons",
        providers = {
            trackerButtons = {
                place = function(slots)
                    legacyPlacements[#legacyPlacements + 1] = slots
                end,
            },
        },
    }), true, "register existing provider")

    local x, y = 100, 200
    local frame = {
        GetLeft = function() return x end,
        GetTop = function() return y end,
        GetWidth = function() return 16 end,
        GetHeight = function() return 18 end,
        GetEffectiveScale = function() return 1 end,
        IsVisible = function() return true end,
    }
    local row = { kind = "quest", questId = 42 }
    ns.TrackerButtons.measure(row)
    row.frames = { frame, frame }
    ns.TrackerButtons.apply({ row })
    expectEqual(#placements, 1, "initial placement")
    expectEqual(#legacyPlacements, 1, "legacy initial placement")
    expectEqual(ns.TrackerButtons.hasDragSlots(), true, "only new provider opts in")
    ns.TrackerButtons.moveSlots()
    expectEqual(#updates, 0, "stationary slot")
    x, y = 150, 225
    ns.TrackerButtons.moveSlots()
    ns.TrackerButtons.moveSlots()
    expectEqual(#updates, 1, "one callback for actual motion")
    expectEqual(updates[1][1].x, 150, "live x")
    expectEqual(updates[1][1].y, 225, "live y")
    expectEqual(updates[1][1].questId, 42, "same quest")
    expectEqual(placements[1][1].x, 100, "previous snapshot retained")
    expectEqual(#legacyPlacements, 1, "legacy callback unchanged")

    local previousLockdown = InCombatLockdown
    InCombatLockdown = function() return true end
    x = 170
    ns.TrackerButtons.moveSlots()
    InCombatLockdown = previousLockdown
    expectEqual(#updates, 1, "no movement callback in combat")

    x, y = 100, 200
    ns.TrackerButtons.finishDrag()
    ns.TrackerButtons.apply({ row })
    expectEqual(#placements, 2, "final placement even when the drag returns to its starting point")
    expectEqual(placements[2][1].x, 100, "final x")
    expectEqual(#legacyPlacements, 1, "legacy provider still unchanged")
end)
