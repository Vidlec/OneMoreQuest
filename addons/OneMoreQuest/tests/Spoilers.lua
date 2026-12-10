-- Tests: spoilers: the presets, choices by hand, hints, and what the player has found.

test("spoilers start in Guide, where nothing is held back and nothing needs asking", function()
    local ns = createAddon()
    ns.Spoilers.create()
    expectEqual(ns.Spoilers.getPreset(), "guide", "the default")
    expectEqual(ns.Spoilers.isActive(), false, "nothing held back")
    expectEqual(ns.Spoilers.getKey(), "guide", "a key that never changes")
    expectEqual(ns.Spoilers.get("objectives", 783), "exact", "exact spawns")
    expectEqual(ns.Spoilers.isShown("pickup"), true, "quests to pick up shown")
    expectEqual(ns.Spoilers.isExplored(85, 50, 50), true, "no fog asked about")
end)

test("a preset sets every kind, and a choice by hand makes it custom until set back", function()
    local ns = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.setPreset("explorer")
    expectEqual(ns.Spoilers.getPreset(), "explorer", "the preset")
    expectEqual(ns.Spoilers.isActive(), true, "something held back")
    expectEqual(ns.Spoilers.getChoice("objectives"), "found", "objectives where found")
    expectEqual(ns.Spoilers.getChoice("pickup"), "met", "givers met")
    local key = ns.Spoilers.getKey()
    ns.Spoilers.setChoice("rewards", "hidden")
    expectEqual(ns.Spoilers.getPreset(), "custom", "changed by hand")
    expectEqual(ns.Spoilers.getChoice("rewards"), "hidden", "the choice")
    expectEqual(ns.Spoilers.getKey() ~= key, true, "the key moved on")
    ns.Spoilers.setChoice("rewards", "shown")
    expectEqual(ns.Spoilers.getPreset(), "explorer", "the preset's own choice takes the change back")
    ns.Spoilers.setChoice("rewards", "nonsense")
    expectEqual(ns.Spoilers.getChoice("rewards"), "shown", "an unknown choice is ignored")
    ns.Spoilers.setPreset("guide")
    expectEqual(ns.Spoilers.isActive(), false, "back to everything")
end)

test("the spoiler choice is kept per character", function()
    local ns = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.setPreset("purist")
    local savedName = UnitName
    UnitName = function(unit)
        return unit == "player" and "Alt" or nil
    end
    ns.Spoilers.create()
    expectEqual(ns.Spoilers.getPreset(), "guide", "another character starts in Guide")
    UnitName = savedName
    ns.Spoilers.create()
    expectEqual(ns.Spoilers.getPreset(), "purist", "this one kept Purist")
end)

test("a hint lifts one quest's choice a step at a time, and marks it as hinted", function()
    local ns = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.setPreset("purist")
    expectEqual(ns.Spoilers.get("objectives", 783), "hidden", "hidden at first")
    expectEqual(ns.Spoilers.canHint(783), true, "a hint can help")
    ns.Spoilers.giveHint(783)
    expectEqual(ns.Spoilers.getHint(783), 1, "the zone")
    expectEqual(ns.Spoilers.get("objectives", 783), "hidden", "the zone alone draws nothing")
    ns.Spoilers.giveHint(783)
    expectEqual(ns.Spoilers.get("objectives", 783), "rough", "roughly where")
    expectEqual(ns.Spoilers.get("turnIn", 783), "shown", "and the turn-in")
    expectEqual(ns.Spoilers.get("drops", 783), "names", "who drops it, without chances")
    ns.Spoilers.giveHint(783)
    expectEqual(ns.Spoilers.get("objectives", 783), "exact", "exactly where")
    expectEqual(ns.Spoilers.get("drops", 783), "chances", "with chances")
    expectEqual(ns.Spoilers.canHint(783), false, "nothing more to show")
    expectEqual(ns.Spoilers.get("objectives", 999), "hidden", "another quest is not lifted")
    expectEqual(ns.Spoilers.wasHinted(783), true, "counted as hinted")
    expectEqual(ns.Spoilers.wasHinted(999), false, "the other not")
end)

test("a hint never lowers what a choice already shows", function()
    local ns = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.setPreset("hints")
    ns.Spoilers.giveHint(783, 2)
    expectEqual(ns.Spoilers.get("objectives", 783), "rough", "rough stays rough")
    expectEqual(ns.Spoilers.get("drops", 783), "names", "names stay names")
end)

test("Explorer remembers where an objective moved on, once per place", function()
    local ns, state = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.setPreset("explorer")
    setQuest(state, 783, false, { killObjective(0, 5) })
    state.playerMapId, state.playerX, state.playerY = 1420, 0.40, 0.60
    ns.Spoilers.reset()
    for _, module in ipairs(ns.getModules()) do
        if module.name == "Spoilers" then
            module.invalidate()
            expectEqual(#ns.Spoilers.getFoundPlaces(783, 1), 0, "nothing found before a count goes up")
            state.questLog[783].objectives = { killObjective(1, 5) }
            module.invalidate()
            local places = ns.Spoilers.getFoundPlaces(783, 1)
            expectEqual(#places, 1, "found where the player stands")
            expectEqual(places[1].x, 40, "across")
            expectEqual(places[1].y, 60, "down")
            state.questLog[783].objectives = { killObjective(2, 5) }
            state.playerX = 0.405
            module.invalidate()
            expectEqual(#ns.Spoilers.getFoundPlaces(783, 1), 1, "a step away is the same place")
            state.questLog[783].objectives = { killObjective(3, 5) }
            state.playerX = 0.55
            module.invalidate()
            expectEqual(#ns.Spoilers.getFoundPlaces(783, 1), 2, "elsewhere is another")
            expectEqual(ns.Spoilers.hasFoundAny(783), true, "the quest has found places")
        end
    end
end)

test("Explorer remembers creatures killed, and nothing in Guide", function()
    local ns = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.noteKill(3244)
    expectEqual(ns.Spoilers.hasKilled(3244), false, "Guide keeps no memory")
    ns.Spoilers.setPreset("explorer")
    ns.Spoilers.noteKill(3244)
    expectEqual(ns.Spoilers.hasKilled(3244), true, "killed")
    expectEqual(ns.Spoilers.hasKilled(3245), false, "another not")
end)

test("/omq spoilers picks a preset by name", function()
    local ns = createAddon()
    ns.Spoilers.create()
    ns.Spoilers.handleCommand("Hints")
    expectEqual(ns.Spoilers.getPreset(), "hints", "picked")
    ns.Spoilers.handleCommand("nonsense")
    expectEqual(ns.Spoilers.getPreset(), "hints", "an unknown word changes nothing")
end)

---Runs a body with the game's answers about its maps replaced, and puts the game's own back whatever the body does:
---a failed expectation must not leave this test's fog to the tests after it.
---@param game table { exploration = C_MapExplorationInfo's stand-in, and C_Map's where given: getMapInfo,
---getMapArtLayers }
local function withMaps(game, body)
    local saved =
        { exploration = C_MapExplorationInfo, getMapInfo = C_Map.GetMapInfo, getLayers = C_Map.GetMapArtLayers }
    C_MapExplorationInfo = game.exploration
    C_Map.GetMapInfo = game.getMapInfo or saved.getMapInfo
    C_Map.GetMapArtLayers = game.getMapArtLayers or saved.getLayers
    local isFine, problem = pcall(body)
    C_MapExplorationInfo, C_Map.GetMapInfo, C_Map.GetMapArtLayers = saved.exploration, saved.getMapInfo, saved.getLayers
    if not isFine then
        error(problem, 0)
    end
end

test("the map's fog spot by spot, as the game answers: a zone never visited is all fog, a capital never", function()
    local ns = createAddon()
    local asked = 0
    local exploration = {
        -- A zone never set foot in: no explored textures at all (read once as "no fog here")
        GetExploredMapTextures = function()
            return nil
        end,
        GetExploredAreaIDsAtPosition = function(_, position)
            asked = asked + 1
            local x, y = position:GetXY()
            return (x < 0.5 and y < 0.5) and { 1 } or nil -- (the north-west quarter explored)
        end,
    }
    withMaps({ exploration = exploration }, function()
        ns.Spoilers.setPreset("hints")
        ns.Spoilers.reset()
        expectEqual(ns.Spoilers.isExplored(85, 20, 20), true, "explored where the game says so")
        expectEqual(ns.Spoilers.isExplored(85, 70, 70), false, "fog elsewhere, though the zone has no textures")
        expectEqual(ns.Spoilers.isExplored(1637, 70, 70), true, "a capital's map has no fog")
        local count = asked
        expectEqual(ns.Spoilers.isExplored(85, 70, 70), false, "asked again")
        expectEqual(asked, count, "answered from what was asked before")
    end)
end)

test("every quest to pick up is named, counted and listed with All and with Hints, not with the others", function()
    local ns = createAddon()
    ns.Spoilers.create()
    expectEqual(ns.Spoilers.isEveryPickupNamed(), true, "Guide")
    ns.Spoilers.setPreset("hints")
    expectEqual(ns.Spoilers.getChoice("pickup"), "hints", "the Hints preset: hints for quests to pick up")
    expectEqual(ns.Spoilers.isEveryPickupNamed(), true, "Hints names them all (those in fog by title alone)")
    ns.Spoilers.setPreset("explorer")
    expectEqual(ns.Spoilers.isEveryPickupNamed(), false, "Explorer: only givers met")
    expectEqual(ns.Spoilers.isEveryPickupNamed("all"), true, "a drawing's own choice: all")
    expectEqual(ns.Spoilers.isEveryPickupNamed("none"), false, "a drawing's own choice: none")
end)

test("a map the game draws no fog on is explored everywhere, a zone's map is not", function()
    local ns = createAddon()
    -- The game's own map table: a zone's map carries the ShowOverlays flag (2), a city's or a battleground's does not
    local flagsByMap = { [1420] = 2, [1421] = 0, [1458] = 4 }
    local function getMapInfo(mapId)
        return flagsByMap[mapId] and { mapID = mapId, mapType = 3, flags = flagsByMap[mapId] } or nil
    end
    local asked = 0
    local exploration = {
        GetExploredMapTextures = function()
            return nil
        end,
        GetExploredAreaIDsAtPosition = function()
            asked = asked + 1
            return nil -- (nothing explored anywhere: a zone never visited, and every map without fog)
        end,
    }
    withMaps({ exploration = exploration, getMapInfo = getMapInfo }, function()
        ns.Spoilers.setPreset("hints")
        ns.Spoilers.reset()
        expectEqual(ns.Database.hasMapFog(1420), true, "a zone's map has fog")
        expectEqual(ns.Database.hasMapFog(1421), false, "a map without the flag has none")
        expectEqual(ns.Database.hasMapFog(1454), nil, "a map the game says nothing about: not known")
        expectEqual(ns.Spoilers.isExplored(85, 50, 50), false, "a zone never visited is still all fog")
        expectEqual(ns.Spoilers.isExplored(130, 50, 50), true, "no fog to lift: explored, though no capital")
        expectEqual(ns.Spoilers.isExplored(1497, 50, 50), true, "another flag alone is no fog either")
        expectEqual(asked, 1, "the game is asked about a spot only where fog can lie")
        expectEqual(ns.Spoilers.isExplored(1637, 50, 50), true, "without the flag, a capital is still known")
    end)
end)

test("a spot the game fails on is asked once, and read from the explored textures instead", function()
    local ns = createAddon()
    local asked = 0
    local exploration = {
        GetExploredAreaIDsAtPosition = function()
            asked = asked + 1
            error("the game refuses the question")
        end,
    }
    withMaps({ exploration = exploration }, function()
        ns.Spoilers.setPreset("hints")
        ns.Spoilers.reset()
        expectEqual(ns.Spoilers.isExplored(85, 70, 70), true, "no answer and no textures to read: nothing hidden")
        expectEqual(ns.Spoilers.isExplored(85, 70, 70), true, "the same on asking again")
        expectEqual(asked, 1, "the failed question is not repeated")
        ns.Spoilers.isExplored(85, 30, 30)
        expectEqual(asked, 2, "another spot is its own question")
    end)
end)

test("read from the explored textures, a zone with none is all fog too, and a capital never", function()
    local ns = createAddon()
    local textures -- (none: a zone never set foot in)
    local exploration = {
        GetExploredAreaIDsAtPosition = function()
            error("the game refuses the question")
        end,
        GetExploredMapTextures = function()
            return textures
        end,
    }
    local function getMapArtLayers()
        return { { layerWidth = 1000, layerHeight = 500 } }
    end
    withMaps({ exploration = exploration, getMapArtLayers = getMapArtLayers }, function()
        ns.Spoilers.setPreset("hints")
        ns.Spoilers.reset()
        expectEqual(ns.Spoilers.isExplored(85, 20, 20), false, "no textures: all fog")
        expectEqual(ns.Spoilers.isExplored(1637, 20, 20), true, "a capital's map has no fog")
        textures = { { offsetX = 0, offsetY = 0, textureWidth = 500, textureHeight = 250 } }
        ns.Spoilers.reset()
        expectEqual(ns.Spoilers.isExplored(85, 20, 20), true, "explored under a texture")
        expectEqual(ns.Spoilers.isExplored(85, 70, 70), false, "fog beside it")
    end)
end)
