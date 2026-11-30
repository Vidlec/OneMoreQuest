local checks = 0
local function check(v, msg)
    assert(v, msg)
    checks = checks + 1
end
local now, members, ownFocus = 10, { Ragna = true }, 10
local sent, nativeFocusCalls, waypoint = {}, {}, nil
GetTime = function()
    return now
end
time = function()
    return 12345
end
IsInGroup = function()
    return next(members) ~= nil
end
IsInRaid = function()
    return false
end
InCombatLockdown = function()
    return false
end
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() end,
    SendAddonMessage = function(p, m, c)
        sent[#sent + 1] = { p, m, c }
    end,
}
local ns = {
    settings = {
        partyQuestEnabled = true,
        partyQuestFollow = true,
        partyQuestNavigate = true,
        partyQuestPeer = "",
        shouldShareProgress = true,
        collapsedZones = {},
    },
    frameNumber = 0,
}
ns.L = function(s, ...)
    return string.format(s, ...)
end
ns.print = function() end
ns.queueRefresh = function() end
ns.registerModule = function() end
ns.Comms = {
    normalizeName = function(n)
        return n:gsub("%-Realm$", "")
    end,
    getGroupMembers = function()
        return members
    end,
}
ns.MapMarks = {
    getFocusedQuestId = function()
        return ownFocus
    end,
}
ns.Focus = {
    get = function()
        return ownFocus
    end,
    getPicked = function()
        return ownFocus
    end,
    set = function(id)
        nativeFocusCalls[#nativeFocusCalls + 1] = id
        ownFocus = id
    end,
}
local localQuest = {
    questId = 10,
    title = "Own quest",
    englishTitle = "Own quest",
    level = 5,
    isComplete = false,
    objectives = {
        {
            label = "Own target",
            text = "Own target: 1/9",
            type = "monster",
            isFinished = false,
            fulfilled = 1,
            required = 9,
        },
    },
}
ns.QuestState = {
    getShownOnMapQuestIds = function()
        return { 10 }
    end,
    getWatchNumbers = function()
        return { [10] = 1 }
    end,
    getObjectiveLabel = function(s)
        return s:gsub(": %d+/%d+$", "")
    end,
    getLogQuestIds = function()
        return { 10 }
    end,
    getQuest = function(id)
        assert(id == 10, "remote quest must never be read from local log")
        return localQuest
    end,
    isFailed = function()
        return false
    end,
    isInLog = function(id)
        return id == 10
    end,
}
ns.Model = {
    forgetEntries = function() end,
    getPlayer = function()
        return { zoneId = 215 }
    end,
    composeOtherZonesText = function()
        return nil
    end,
    composeEntry = function(id)
        return localQuest
    end,
}
ns.Model.compose = function(active, options)
    return {
        questCount = 1,
        activeQuestId = active,
        groups = { { zoneId = 215, entries = { ns.Model.composeEntry(10, ns.Model.getPlayer()) } } },
    }
end
ns.QuestText = {
    getTitle = function(id, s)
        return s
    end,
    getObjective = function(id, s)
        return s
    end,
}
ns.Database = {
    getQuestField = function(id, key)
        return key == "questLevel" and 5 or nil
    end,
    getUiMapId = function()
        return 1412
    end,
}
ns.Geometry = {
    getNearest = function(p)
        return 12, "N", p[1]
    end,
}
ns.Location = {
    composeStep = function(e)
        local places = e.questId == 999 and {} or { { zoneId = 215, x = e.isComplete and 47 or 55, y = 60 } }
        return {
            zoneId = 215,
            isTurnIn = e.isComplete,
            places = places,
            allPlaces = places,
            unlocatedCount = #places == 0 and 1 or 0,
        }
    end,
}
ns.Waypoints = {
    getQuestPlace = function(e)
        return e and e.places[1]
    end,
    set = function(e, p)
        waypoint = { id = e.questId, x = p.x }
        return true
    end,
    clear = function()
        waypoint = nil
    end,
    followFocusedQuest = function() end,
}
local function load(path)
    assert(loadfile(ADDON_ROOT .. "/" .. path))("OneMoreQuest", ns)
end
load("PartyQuest/Protocol.lua")
load("PartyQuest/Integration.lua")
load("PartyQuest/Transport.lua")
local R, P = ns.PartyQuest, ns.PartyQuestWire
local function q(id, have, status)
    return {
        id = id,
        title = "Remote " .. id,
        status = status or 0,
        objectives = {
            { kind = "monster", text = "Target: " .. have .. "/9", have = have, need = 9, done = have == 9 },
        },
    }
end
local quests = { q(10, 3), q(754, 4) }
quests.focus = 754
local packets = P.Packets(P.Encode(quests, 754), "999_1")
for _, packet in ipairs(packets) do
    R.receive(P.PREFIX, packet, "PARTY", "Intruder")
end
check(next(R.peers) == nil, "reject nonparty sender")
for _, packet in ipairs(packets) do
    R.receive(P.PREFIX, packet, "WHISPER", "Ragna")
end
check(next(R.peers) == nil, "reject wrong channel")
for i = #packets, 1, -1 do
    R.receive(P.PREFIX, packets[i], "PARTY", "Ragna-Realm")
end
check(R.active() == 754, "atomic out-of-order snapshot and focus")
check(ns.Focus.get() == 754 and ownFocus == 10, "remote focus never changes native focus")
local model = ns.Model.compose(ns.Focus.getPicked())
check(#model.groups == 1 and model.questCount == 2, "shared quests occur once in companion block")
check(model.groups[1].zoneId == -900001, "native tracker has companion group")
check(model.groups[1].entries[1].objectives[1].fulfilled == 3, "peer progress wins only in companion display")
check(ns.QuestState.getQuest(10).objectives[1].fulfilled == 1, "local quest untouched")
check(model.groups[1].entries[2].partyQuestOwner == "Ragna", "ownership explicit")
check(ns.Model.compose(10, { questIds = { 10 } }).groups[1].entries[1] == localQuest, "own log model unchanged")
check(#ns.QuestState.getShownOnMapQuestIds() == 2, "completed locally remote quest enters map provider")
check(ns.QuestState.getWatchNumbers()[754] == 2, "map number for remote quest")
local e = ns.Model.composeEntry(754, ns.Model.getPlayer())
ns.Waypoints.followFocusedQuest(e)
check(waypoint and waypoint.id == 754 and waypoint.x == 55, "remote active quest passes to navigation")
R.select(10)
check(R.active() == 754, "manual selection cannot override follow mode")
ns.settings.partyQuestFollow = false
R.select(10)
check(R.active() == 10, "manual selection supported")
ns.Focus.set(754)
check(R.active() == 754 and #nativeFocusCalls == 0, "manual peer focus stays out of native API")
local encoded = P.Decode(R.snapshot())
check(encoded.focus == 10 and #encoded == 1, "only actual own log and native focus transmitted")
quests = { q(754, 9, 1) }
quests.focus = 754
R.accept("Ragna", quests)
e = ns.Model.composeEntry(754, ns.Model.getPlayer())
ns.Waypoints.followFocusedQuest(e)
check(e.isTurnIn and waypoint.x == 47, "peer completion navigates to turn-in even if local quest absent")
quests = { q(999, 0) }
quests.focus = 999
R.accept("Ragna", quests)
ns.settings.partyQuestFollow = true
e = ns.Model.composeEntry(999, ns.Model.getPlayer())
ns.Waypoints.followFocusedQuest(e)
check(waypoint == nil, "unknown target never leaves misleading arrow")
quests.focus = 0
R.accept("Ragna", quests)
check(
    ns.Focus.get() == nil and ns.Model.compose(10).activeQuestId == nil,
    "cleared peer focus does not revive own focus"
)
check(select("#", R.active()) == 1, "no active quest must return one explicit nil")
check(tostring(R.active()) == "nil", "transport key accepts empty focus")
check(tostring(ns.Focus.get()) == "nil", "map and minimap keys accept empty focus")
check(tostring(ns.Focus.getPicked()) == "nil", "tracker accepts empty focus")
check(tostring(ns.MapMarks.getFocusedQuestId()) == "nil", "map focus wrapper accepts empty focus")
now = now + 2
R.tick()
check(true, "transport tick with peer but no focus")
quests.focus = 123456
R.accept("Ragna", quests)
check(tostring(ns.Focus.get()) == "nil", "missing quest focus returns explicit nil")
ns.settings.partyQuestFollow = false
R.focus = nil
check(tostring(R.active()) == "nil", "manual mode without selected quest returns explicit nil")
ns.settings.partyQuestFollow = true

quests = { q(754, 4) }
quests.focus = 754
R.accept("Ragna", quests)
ns.settings.partyQuestEnabled = false
check(ns.Focus.get() == 10 and #ns.QuestState.getShownOnMapQuestIds() == 1, "disabled restores own focus and map")
ns.settings.partyQuestEnabled = true
now = 112
R.tick()
check(R.peer() == nil, "stale peer discarded")
now = 113
R.accept("Ragna", quests)
members = {}
R.tick()
check(R.peer() == nil, "departure clears remote state")
members = { Ragna = true }
now = 115
R.tick()
check(#sent > 0, "snapshot packets sent")
R.accept("Ragna", quests)
R.receive(P.PREFIX, "OFF", "PARTY", "Ragna")
check(R.peers.Ragna == nil, "sharing off clears peer")
check(ns.QuestState.isInLog(754) == false, "remote quest never added to native log")
print("PASS " .. checks .. " integration checks")
-- Exercise the original OneMoreQuest location resolver against actual QuestieDB
-- records from the user's 1.1.7 package, then its real TomTom adapter.
local fixture = dofile(ADDON_ROOT .. "/tests/Companion/fixture.lua")
for _, kind in ipairs({ "Quest", "Npc", "Object", "Item" }) do
    ns.Database["get" .. kind .. "Field"] = function(id, key)
        return (fixture[kind][id] or {})[key]
    end
end
ns.Database.getParentZoneId = function(id)
    return id
end
ns.Database.getDungeon = function()
    return nil
end
ns.Database.getDungeonsVersion = function()
    return 1
end
ns.Database.isAvailable = function()
    return true
end
ns.Database.isNpcFriendly = function()
    return true
end
ns.Database.isInHostileTown = function()
    return false
end
ns.Database.getZoneName = function()
    return "Mulgore"
end
ns.QuestState.getTagId = function()
    return nil
end
ns.QuestState.getObjectiveGlyph = function()
    return "event"
end
load("Quests/Location.lua")
quests = {
    {
        id = 754,
        title = "Winterhoof Cleansing",
        status = 0,
        objectives = {
            { kind = "event", text = "Cleanse the Winterhoof Water Well", have = 0, need = 1, done = false },
        },
    },
}
quests.focus = 754
R.accept("Ragna", quests)
e = ns.Model.composeEntry(754, ns.Model.getPlayer())
check(#e.places == 1 and math.abs(e.places[1].x - 51.76) < 0.001, "actual database Winterhoof event target located")
check(math.abs(e.places[1].y - 68.43) < 0.001, "actual Winterhoof Y coordinate")
local remoteFollow = ns.Waypoints.followFocusedQuest
ns.Spoilers = {
    isActive = function()
        return false
    end,
}
ns.ADDON_TITLE = "OneMoreQuest"
C_Map = {}
local tomtom
TomTom = {
    AddWaypoint = function(self, map, x, y, opts)
        tomtom = { map = map, x = x, y = y, opts = opts }
        return "uid"
    end,
    RemoveWaypoint = function()
        tomtom = nil
    end,
}
ns.ADDON_FOLDER = "OneMoreQuest"
ns.isAddOnLoaded = function(name)
    return name == "TomTom"
end
ns.on = function() end
ns.settings.integrations = {}
ns.settings.integrationOrder = {}
load("Core/Integrations.lua")
load("Core/PublicAPI.lua")
load("Map/Waypoints.lua")
load("Integrations/TomTom.lua")
ns.Waypoints.followFocusedQuest = remoteFollow
R.navKey = nil
ns.Waypoints.followFocusedQuest(e)
check(tomtom and math.abs(tomtom.x - 0.5176) < 0.00001, "real TomTom adapter receives event coordinates")
check(
    tomtom.map == 1412 and tomtom.opts.world and tomtom.opts.minimap and tomtom.opts.crazy,
    "world pin, minimap and arrow requested"
)
quests[1].status = 1
quests[1].objectives[1].done = true
R.accept("Ragna", quests)
e = ns.Model.composeEntry(754, ns.Model.getPlayer())
check(e.isTurnIn and #e.places > 0 and e.finisherName == "Mull Thunderhorn", "actual Winterhoof turn-in located")
ns.Waypoints.followFocusedQuest(e)
check(math.abs(tomtom.x - 0.5176) > 0.001, "navigation switches from well to quest giver")
local kill = { id = 745, title = "Sharing the Land", status = 0, objectives = {} }
for i = 1, 3 do
    kill.objectives[i] = { kind = "monster", text = "Target " .. i, have = 0, need = 5, done = false }
end
quests = { kill }
quests.focus = 745
R.accept("Ragna", quests)
e = ns.Model.composeEntry(745, ns.Model.getPlayer())
check(#e.places > 0 and e.unlocatedCount == 0, "actual Sharing the Land objectives resolve")
local all = #e.places
kill.objectives[1].done = true
R.accept("Ragna", quests)
e = ns.Model.composeEntry(745, ns.Model.getPlayer())
check(#e.places < all and #e.places > 0, "completed kill objective removed from destinations")
load("Core/Locale.lua")
load("Locales/CzechCompanion.lua")
ns.settings.language = "cs"
check(ns.L("Show companion quests") == "Přebírat questy kolegy z party", "Czech locale loaded")
check(ns.L("Companion quests: %s", "Ragna") == "Questy kolegy: Ragna", "Czech peer label formatting")
print("PASS " .. checks .. " total checks including real Location/Waypoints and database fixtures")
