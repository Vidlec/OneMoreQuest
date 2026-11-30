local _, ns = ...
local R, P = ns.PartyQuest, ns.PartyQuestWire
local receiver = P.NewReceiver()
local queue, pending, index = {}, nil, 1
local sequence, session = 0, nil
local previous, lastSent, lastPoll, lastPacket = nil, -100, 0, 0
local stateKey = ""
local function normalize(name)
    return ns.Comms.normalizeName(name)
end
local function member(name)
    return ns.Comms.getGroupMembers()[normalize(name)]
end
local function snapshot()
    local quests, ids = {}, {}
    for _, id in ipairs(ns.QuestState.getLogQuestIds()) do
        local e = ns.QuestState.getQuest(id)
        local q = { id = id, title = e.englishTitle or e.title, status = e.isComplete and 1 or 0, objectives = {} }
        if ns.QuestState.isFailed(id) then
            q.status = -1
        end
        for _, o in ipairs(e.objectives) do
            q.objectives[#q.objectives + 1] = {
                text = o.text or o.label,
                kind = o.type,
                done = o.isFinished,
                have = o.fulfilled,
                need = o.required,
            }
        end
        quests[#quests + 1] = q
        ids[id] = true
    end
    -- Native focus only. Never echo a received companion focus back to the group.
    local focus = R.getOwnFocus()
    if not focus or not ids[focus] then
        focus = 0
    end
    return P.Encode(quests, focus)
end
local function prepare(payload)
    session = session or tostring(time and time() or math.floor(GetTime() * 1000))
    sequence = sequence + 1
    queue = P.Packets(payload, session .. "_" .. sequence)
    index = 1
end
local function receive(prefix, message, channel, sender)
    if prefix ~= P.PREFIX or channel ~= "PARTY" or not member(sender) then
        return
    end
    sender = normalize(sender)
    if message == "OFF" then
        R.peers[sender] = nil
        receiver.pending[sender] = nil
        R.changed()
        return
    end
    local quests = P.Receive(receiver, sender, message, GetTime())
    if quests then
        R.accept(sender, quests)
    end
end
local function discardDepartedPeers(now)
    local members = ns.Comms.getGroupMembers()
    for name, data in pairs(R.peers) do
        if not members[name] or now - data.received >= 90 then
            R.peers[name] = nil
            R.changed()
        end
    end
    for name in pairs(receiver.pending) do
        if not members[name] then
            receiver.pending[name] = nil
            receiver.finished[name] = nil
        end
    end
end
local function tick()
    local now = GetTime()
    if now - lastPoll >= 1 then
        lastPoll = now
        discardDepartedPeers(now)
        local inParty = IsInGroup() and not IsInRaid()
        local sharing = inParty and ns.settings.shouldShareProgress ~= false
        if not sharing then
            if previous ~= nil and inParty then
                C_ChatInfo.SendAddonMessage(P.PREFIX, "OFF", "PARTY")
            end
            previous = nil
            queue = {}
            pending = nil
            index = 1
        elseif not (InCombatLockdown and InCombatLockdown()) then
            local ok, payload = pcall(snapshot)
            if ok and (payload ~= previous or now - lastSent >= 25) then
                previous = payload
                lastSent = now
                if index > #queue then
                    prepare(payload)
                else
                    pending = payload
                end
            end
        end
        local owner = R.peer()
        local key = table.concat({
            tostring(ns.settings.partyQuestEnabled),
            tostring(ns.settings.partyQuestFollow),
            tostring(ns.settings.partyQuestNavigate),
            owner or "",
            tostring(R.active()),
        }, ":")
        if key ~= stateKey then
            stateKey = key
            R.changed()
            -- Clear an old remote arrow even when the tracker has just become empty/hidden.
            if R.navKey then
                ns.Waypoints.clear()
                R.navKey = nil
            end
        end
    end
    if now - lastPacket >= 0.12 and IsInGroup() and not IsInRaid() then
        lastPacket = now
        if queue[index] then
            C_ChatInfo.SendAddonMessage(P.PREFIX, queue[index], "PARTY")
            index = index + 1
        elseif pending then
            local data = pending
            pending = nil
            prepare(data)
        end
    end
end
R.receive = receive -- explicit test seam; no global namespace export
R.snapshot = snapshot
R.tick = tick
ns.registerModule({
    name = "PartyQuest",
    create = function()
        C_ChatInfo.RegisterAddonMessagePrefix(P.PREFIX)
        local frame = ns.CreateFrame("Frame")
        frame:SetScript("OnUpdate", function()
            tick()
        end)
    end,
    events = {
        CHAT_MSG_ADDON = receive,
        GROUP_ROSTER_UPDATE = function()
            previous = nil
            lastSent = -100
        end,
    },
})
