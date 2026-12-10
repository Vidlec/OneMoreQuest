-- Tests: the rules of integrations that hold whatever the kind: when one comes into play by itself (its addon loaded
-- late, its detect saying yes), what an outside addon's mistakes do (errors of any kind, a language OneMoreQuest does
-- not speak, input out of bounds), the waiting list, and the settings' order of those that give the same.

---The addons that count as loaded (the game's IsAddOnLoaded), and the game's error handler, catching what it is given
local function stubGame(loaded)
    local savedHandler, caught = geterrorhandler, {}
    geterrorhandler = function()
        return function(problem)
            caught[#caught + 1] = tostring(problem)
        end
    end
    _G.C_AddOns = _G.C_AddOns or {}
    _G.C_AddOns.IsAddOnLoaded = function(name)
        return loaded[name] == true
    end
    return caught, function()
        geterrorhandler, _G.C_AddOns.IsAddOnLoaded = savedHandler, nil
    end
end

---@return table provider A price addon's provider answering one price for every item
local function pricer(price)
    return {
        getPrice = function()
            return price
        end,
    }
end

---Runs one module's create, as the login does
local function createModule(ns, name)
    for _, module in ipairs(ns.getModules()) do
        if module.name == name and module.create then
            module.create()
        end
    end
end

test("an integration coming into play by itself (its addon loaded late, its detect saying yes) is told", function()
    local ns = createAddon()
    local loaded = {}
    local _, restore = stubGame(loaded)
    ns.isLoggedIn = true
    local resets = 0
    local reset = ns.Profit.reset
    ns.Profit.reset = function()
        resets = resets + 1
        reset()
    end
    local api = OneMoreQuestAPI.GetInterface(1)
    api.RegisterIntegration({ id = "LatePricer", addon = "LatePricer", providers = { prices = pricer(5) } })
    expectEqual(ns.Prices.getAuctionPrice(1), nil, "its addon not enabled: no prices")
    local before = resets
    loaded.LatePricer = true
    ns.emit("OTHER_ADDON_LOADED", "LatePricer")
    expectEqual(resets > before, true, "its addon loaded late: what was worked out from prices is forgotten")
    expectEqual(ns.Prices.getAuctionPrice(1), 5, "and its prices are used")
    -- A load that brings nothing into play forgets nothing (the game loads its own parts as it goes)
    before = resets
    ns.emit("OTHER_ADDON_LOADED", "Blizzard_TalentUI")
    expectEqual(resets, before, "another addon loaded: nothing forgotten")
    -- One whose detect says yes only later: told as it does
    local isReady = false
    loaded.SlowPricer = true
    api.RegisterIntegration({
        id = "SlowPricer",
        addon = "SlowPricer",
        detect = function()
            return isReady
        end,
        providers = { prices = pricer(7) },
    })
    ns.Prices.getAuctionPrice(1)
    before = resets
    isReady = true
    ns.Prices.getAuctionPrice(1)
    expectEqual(resets > before, true, "its detect said yes: told")
    restore()
end)

test("a detect's error is reported once, and any answer Lua reads as yes counts", function()
    local ns = createAddon()
    local caught, restore = stubGame({ Flaky = true, Truthy = true })
    local api = OneMoreQuestAPI.GetInterface(1)
    api.RegisterIntegration({
        id = "Flaky",
        detect = function()
            error("not ready")
        end,
        providers = { prices = pricer(1) },
    })
    api.RegisterIntegration({
        id = "Truthy",
        detect = function()
            return {} -- (its saved settings, say)
        end,
        providers = { prices = pricer(2) },
    })
    for _ = 1, 3 do
        ns.Integrations.getState(ns.Integrations.get("Flaky"))
    end
    expectEqual(ns.Integrations.getState(ns.Integrations.get("Flaky")), "waiting", "a detect that errors: no")
    expectEqual(#caught, 1, "its error said once, not each time it is asked")
    expectEqual(ns.Integrations.getState(ns.Integrations.get("Truthy")), "active", "a table: yes")
    restore()
end)

test("one OneMoreQuest is built on is never stopped after errors: nothing could switch it on again", function()
    local ns = createAddon()
    local _, restore = stubGame({ Core = true })
    local provider = {
        getPrice = function()
            error("broken")
        end,
    }
    ns.Integrations.register({ id = "Core", label = "Core", isRequired = true, providers = { prices = provider } })
    for _ = 1, 8 do
        ns.Integrations.call(provider, "getPrice", 1)
    end
    expectEqual(ns.Integrations.getErrorCount("Core"), 8, "every error counted")
    expectEqual(ns.Integrations.getState(ns.Integrations.get("Core")), "active", "and still in play")
    restore()
end)

test(
    "a listener's error of any kind is reported and the others are told; one added while telling hears the next",
    function()
        local ns = createAddon()
        local caught, restore = stubGame({})
        local api = OneMoreQuestAPI.GetInterface(1)
        local told = { added = 0 }
        api.On("FOCUS_CHANGED", function()
            error() -- (no message: a nil error)
        end)
        api.On("FOCUS_CHANGED", function()
            error({ code = 1 }) -- (a table)
        end)
        api.On("FOCUS_CHANGED", function(questId)
            told.last = questId
            if not told.isAdded then
                told.isAdded = true
                api.On("FOCUS_CHANGED", function()
                    told.added = told.added + 1
                end)
            end
        end)
        ns.emit("FOCUS_CHANGED", 5)
        expectEqual(told.last, 5, "the third told, though the first two failed")
        expectEqual(#caught, 2, "both errors said")
        expectEqual(told.added, 0, "one added while telling: not told this time")
        ns.emit("FOCUS_CHANGED", 6)
        expectEqual(told.added, 1, "and told the next time")
        restore()
    end
)

test("the waiting list: descriptors and functions, read at login and whenever another addon loads", function()
    local apiGiven
    OneMoreQuestPending = {
        function(api)
            apiGiven = api
        end,
        { id = "EarlyPricer", providers = { prices = pricer(3) } },
    }
    local ns = createAddon()
    local _, restore = stubGame({ EarlyPricer = true, LatePricer = true })
    ns.isLoggedIn = true
    createModule(ns, "PublicAPI")
    expectEqual(type(apiGiven) == "table" and type(apiGiven.On), "function", "a function: called with the interface")
    expectEqual(ns.Integrations.get("EarlyPricer") ~= nil, true, "a descriptor: registered")
    expectEqual(type(OneMoreQuestPending) == "table" and #OneMoreQuestPending, 0, "the list stays, emptied")
    -- An addon loaded on demand after login puts its descriptor there as it loads
    table.insert(OneMoreQuestPending, { id = "LatePricer", providers = { prices = pricer(4) } })
    ns.emit("OTHER_ADDON_LOADED", "LatePricer")
    expectEqual(ns.Integrations.get("LatePricer") ~= nil, true, "registered as its addon loaded")
    OneMoreQuestPending = nil
    restore()
end)

test("translation and narration: errors counted, a language OneMoreQuest does not speak refused", function()
    local ns = createAddon()
    local _, restore = stubGame({ Broken = true })
    ns.QuestText.start()
    local api = OneMoreQuestAPI.GetInterface(1)
    local isTaken, why = api.RegisterIntegration({
        id = "German",
        providers = {
            translation = {
                language = "de",
                isOn = function()
                    return true
                end,
                getTitle = function()
                    return "Titel"
                end,
            },
        },
    })
    expectEqual(isTaken, false, "a language OneMoreQuest does not speak: refused")
    expectEqual(
        tostring(why):find("en, cs", 1, true) ~= nil,
        true,
        "the reason names those it speaks: " .. tostring(why)
    )
    api.RegisterIntegration({
        id = "Broken",
        providers = {
            translation = {
                language = "en",
                isOn = function()
                    return true
                end,
                getTitle = function()
                    error("no title")
                end,
            },
        },
    })
    expectEqual(ns.QuestText.getTitle(1, "The Title"), "The Title", "its error: the English title")
    expectEqual(ns.Integrations.getErrorCount("Broken"), 1, "and the error counted against it")
    restore()
end)

test(
    "what other addons give is taken within bounds: whole item ids, finite counts, letters never cut in two",
    function()
        local ns = createAddon()
        local _, restore = stubGame({ Loots = true })
        OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
            id = "Loots",
            providers = {
                lootRates = {
                    getMobLoot = function()
                        return {
                            kills = 0 / 0,
                            drops = {
                                [1.5] = { chance = 0.5 },
                                [math.huge] = { chance = 0.5 },
                                [10] = { chance = 0.2 },
                            },
                        }
                    end,
                },
            },
        })
        local loot = ns.Loot.getMobLoot(100)
        local count = 0
        for _ in pairs(loot and loot.drops or {}) do
            count = count + 1
        end
        expectEqual(count, 1, "only the whole item id kept")
        expectEqual(loot and loot.kills, nil, "a kill count that is no number left out")
        expectEqual(ns.Integrations.cleanText("Přístav", 2), "P", "a Czech letter not cut in two")
        expectEqual(ns.Integrations.cleanText("Přístav", 3), "Př", "a whole one kept")
        local set = ns.Integrations.getKind("waypoints").outside.set.answer
        expectEqual(set(false), nil, "a waypoint's false: it could not set one")
        restore()
    end
)

test(
    "the order of those giving the same: three take turns first; another language's narration never competes",
    function()
        local ns = createAddon()
        local _, restore = stubGame({ A = true, B = true, C = true })
        local api = OneMoreQuestAPI.GetInterface(1)
        for _, id in ipairs({ "A", "B", "C" }) do
            api.RegisterIntegration({ id = id, providers = { prices = pricer(1) } })
        end
        local Page = ns.LogSettingsIntegrations
        local function order()
            for _, shared in ipairs(ns.Integrations.getSharedKinds()) do
                if shared.kind == "prices" then
                    return Page.describeOrder(shared), shared
                end
            end
        end
        expectEqual((order()), "1 A · 2 B · 3 C", "as registered")
        Page.changeFirst(select(2, order()))
        expectEqual((order()), "1 B · 2 C · 3 A", "Change: the next first")
        Page.changeFirst(select(2, order()))
        expectEqual((order()), "1 C · 2 A · 3 B", "and the third has its turn")
        -- A narration in English and one in Czech: while OneMoreQuest speaks English, only one narrates
        local function voice(language)
            local function nothing() end
            return {
                language = language,
                isOn = function()
                    return true
                end,
                hasRecording = nothing,
                getState = nothing,
                play = nothing,
                queue = nothing,
                stop = nothing,
            }
        end
        local _, restoreVoices = stubGame({ A = true, B = true, C = true, EnVoice = true, CsVoice = true })
        api.RegisterIntegration({ id = "EnVoice", providers = { voice = voice("en") } })
        api.RegisterIntegration({ id = "CsVoice", providers = { voice = voice("cs") } })
        for _, shared in ipairs(ns.Integrations.getSharedKinds()) do
            expectEqual(shared.kind ~= "voice", true, "one narration per language: none to put first")
        end
        restoreVoices()
        restore()
    end
)

test("an id that is no quest is not opened; an addon's tracker sections changed while asked are asked again", function()
    local ns = createAddon()
    local _, restore = stubGame({ Lister = true })
    local api = OneMoreQuestAPI.GetInterface(1)
    expectEqual(api.OpenQuest(987654321), false, "no quest of that id: nothing opened")
    local asked, tellChanged = 0, nil
    api.RegisterIntegration({
        id = "Lister",
        providers = {
            tracker = {
                start = function(onChange)
                    tellChanged = onChange
                end,
                getSections = function()
                    asked = asked + 1
                    if asked == 1 and tellChanged then
                        tellChanged() -- (its things changed as it was asked)
                    end
                    return { { id = "main", title = "Mine", lines = { { text = "A line" } } } }
                end,
            },
        },
    })
    createModule(ns, "TrackerSections")
    ns.TrackerSections.getShown()
    ns.TrackerSections.getShown()
    expectEqual(asked, 2, "told of a change while asked: asked again")
    restore()
end)

test(
    "Questie's party messages need no Questie: on without it, never in the not-enabled folder, reading while it runs",
    function()
        local ns = createAddon()
        local loaded = {}
        local _, restore = stubGame(loaded)
        local party = ns.Integrations.get("OneMoreQuest:QuestieParty")
        expectEqual(party.addon, nil, "it names no addon it needs")
        expectEqual(ns.Integrations.getState(party), "active", "Questie not installed: in play")
        for _, integration in ipairs(ns.LogSettingsIntegrations.getAbsent()) do
            expectEqual(integration.id ~= party.id, true, "not in the folder of those whose addon is not enabled")
        end
        loaded.Questie = true
        expectEqual(ns.Integrations.getState(party), "active", "Questie running here: still in play, to read")
        expectEqual(
            ns.Integrations.getStatus(party),
            "Questie is on here and talks for itself: OneMoreQuest only reads what its players send.",
            "and says it sends nothing"
        )
        restore()
    end
)

test("errors from other addons are reported with their stack, and say whose they are", function()
    local ns = createAddon()
    local traces, messages = {}, {}
    local _, restore = stubGame({ Broken = true })
    -- (the error handler as BugSack's: it reads the stack as it is told)
    geterrorhandler = function()
        return function(problem)
            messages[#messages + 1] = tostring(problem)
            traces[#traces + 1] = debug.traceback()
        end
    end
    -- A function of another addon's file, failing
    local broken = loadstring("return function() error('boom') end", "=OtherAddon.lua")()
    local api = OneMoreQuestAPI.GetInterface(1, "MyAddon")
    api.RegisterIntegration({ id = "Broken", providers = { prices = { getPrice = broken } } })
    expectEqual(ns.Integrations.get("Broken").by, "MyAddon", "no by given: the caller's name")
    ns.Prices.getAuctionPrice(1)
    expectEqual(#messages, 1, "its error reported")
    expectEqual(messages[1]:find("(Broken)", 1, true) ~= nil, true, "naming the integration: " .. tostring(messages[1]))
    expectEqual(traces[1]:find("OtherAddon.lua", 1, true) ~= nil, true, "with the failing addon's code on the stack")
    -- A listener's error names the caller
    api.On("FOCUS_CHANGED", broken)
    ns.emit("FOCUS_CHANGED", 1)
    expectEqual(messages[2]:find("MyAddon, a listener of FOCUS_CHANGED", 1, true) ~= nil, true, tostring(messages[2]))
    expectEqual(traces[2]:find("OtherAddon.lua", 1, true) ~= nil, true, "its stack kept too")
    restore()
end)

test("the interface refuses a colon call and a caller name that is no name, each at the caller's line", function()
    createAddon()
    local api = OneMoreQuestAPI.GetInterface(1)
    local isFine, problem = pcall(api.GetQuest, api, 1)
    expectEqual(isFine, false, "OMQ:GetQuest(1): an error")
    expectEqual(tostring(problem):find("OMQ.GetQuest(...) with a dot", 1, true) ~= nil, true, tostring(problem))
    expectEqual(api.GetQuest(1), nil, "with a dot: answered")
    local isNamed = pcall(OneMoreQuestAPI.GetInterface, 1, "")
    expectEqual(isNamed, false, "an empty caller name: an error")
    expectEqual(type(OneMoreQuestAPI.GetInterface(1, "MyAddon")), "table", "a name: the interface")
    -- An event OneMoreQuest does not tell: the error points at the caller's line, not OneMoreQuest's
    local _, onProblem = pcall(function()
        api.On("NOT_AN_EVENT", print)
    end)
    expectEqual(tostring(onProblem):find("IntegrationRules", 1, true) ~= nil, true, tostring(onProblem))
end)
