local _, ns = ...
ns.PartyQuestWire = {}
local P = ns.PartyQuestWire
P.VERSION = "0.1.2"
P.PREFIX = "OMQPartyQuest1"
P.MAX_BYTES = 90000
function P.Readable(v)
    return not (issecretvalue and issecretvalue(v)) and not (canaccessvalue and not canaccessvalue(v))
end
function P.Number(v, minimum, maximum)
    if not P.Readable(v) or type(v) ~= "number" or v ~= v or v % 1 ~= 0 then
        return nil
    end
    if v < (minimum or 0) or v > (maximum or 100000000) then
        return nil
    end
    return v
end
function P.Text(v)
    return P.Readable(v) and type(v) == "string"
end
function P.Hex(s)
    assert(P.Text(s) and #s <= 600, "text limit")
    return (s:gsub(".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end
function P.Unhex(s)
    if type(s) ~= "string" or #s > 1200 or #s % 2 ~= 0 or s:find("[^%x]") then
        return nil
    end
    return (s:gsub("..", function(c)
        return string.char(tonumber(c, 16))
    end))
end
function P.Split(s, sep)
    local out = {}
    local start = 1
    while true do
        local a, b = s:find(sep, start, true)
        if not a then
            out[#out + 1] = s:sub(start)
            break
        end
        out[#out + 1] = s:sub(start, a - 1)
        start = b + 1
    end
    return out
end
function P.Encode(quests, focus)
    assert(#quests <= 100, "quest limit")
    local lines = {}
    local seen = {}
    if focus ~= nil then
        assert(P.Number(focus), "focus")
        lines[1] = "F\t" .. focus
    end
    for _, q in ipairs(quests) do
        assert(P.Number(q.id, 1) and not seen[q.id] and P.Number(q.status, -1, 1), "quest")
        seen[q.id] = true
        lines[#lines + 1] = table.concat({ "Q", q.id, q.status, P.Hex(q.title) }, "\t")
        assert(#q.objectives <= 20, "objective limit")
        for _, o in ipairs(q.objectives) do
            assert(P.Number(o.have) and P.Number(o.need), "count")
            lines[#lines + 1] =
                table.concat({ "O", o.have, o.need, o.done and 1 or 0, P.Hex(o.kind), P.Hex(o.text) }, "\t")
        end
    end
    local data = table.concat(lines, "\n")
    assert(#data <= P.MAX_BYTES, "snapshot limit")
    return data
end
-- Validate each objective before it becomes part of an atomic snapshot.
local function decodeObjective(fields)
    local have, need = P.Number(tonumber(fields[2])), P.Number(tonumber(fields[3]))
    local kind, text = P.Unhex(fields[5]), P.Unhex(fields[6])
    if not have or not need or not kind or not text or (fields[4] ~= "0" and fields[4] ~= "1") then
        return nil
    end
    return { have = have, need = need, done = fields[4] == "1", kind = kind, text = text }
end
-- Quest identifiers are unique within a snapshot; duplicate records are rejected.
local function decodeQuest(fields, seen, count)
    local id, status = P.Number(tonumber(fields[2]), 1), P.Number(tonumber(fields[3]), -1, 1)
    local title = P.Unhex(fields[4])
    if not id or not status or not title or title == "" or seen[id] or count >= 100 then
        return nil
    end
    return { id = id, status = status, title = title, objectives = {} }
end
function P.Decode(data)
    if type(data) ~= "string" or #data > P.MAX_BYTES then
        return nil
    end
    local quests, seen = {}, {}
    local q
    if data == "" then
        return quests
    end
    for _, line in ipairs(P.Split(data, "\n")) do
        local f = P.Split(line, "\t")
        if f[1] == "F" and #f == 2 and #quests == 0 and quests.focus == nil then
            local focus = P.Number(tonumber(f[2]))
            if not focus then
                return nil
            end
            quests.focus = focus
        elseif f[1] == "Q" and #f == 4 then
            q = decodeQuest(f, seen, #quests)
            if not q then
                return nil
            end
            seen[q.id] = true
            quests[#quests + 1] = q
        elseif f[1] == "O" and #f == 6 and q and #q.objectives < 20 then
            local objective = decodeObjective(f)
            if not objective then
                return nil
            end
            q.objectives[#q.objectives + 1] = objective
        else
            return nil
        end
    end
    if quests.focus and quests.focus > 0 and not seen[quests.focus] then
        return nil
    end
    return quests
end
function P.Packets(data, token)
    local n = math.max(1, math.ceil(#data / 200))
    local out = {}
    for i = 1, n do
        out[i] = table.concat({ "1", token, i, n, data:sub((i - 1) * 200 + 1, i * 200) }, "|")
    end
    return out
end
-- Receiver is bounded, atomic and independent of the local quest log.
function P.NewReceiver()
    return { pending = {}, finished = {} }
end
function P.Receive(rx, sender, message, now)
    if type(message) ~= "string" or #message > 254 then
        return nil
    end
    local token, i, n, payload = message:match("^1|([%w_-]+)|(%d+)|(%d+)|(.*)$")
    if not token or #token > 32 then
        return nil
    end
    i, n = tonumber(i), tonumber(n)
    if not P.Number(n, 1, 450) or not P.Number(i, 1, n) or #payload > 200 then
        return nil
    end
    local session, sequence = token:match("^(%d+)_(%d+)$")
    if not session or not P.Number(tonumber(sequence), 1) then
        return nil
    end
    sequence = tonumber(sequence)
    local previous = rx.finished[sender]
    if previous and (previous.token == token or (previous.session == session and sequence <= previous.sequence)) then
        return nil
    end
    local st = rx.pending[sender]
    if not st or st.token ~= token or now - st.time > 60 then
        st = { token = token, n = n, parts = {}, count = 0, time = now }
        rx.pending[sender] = st
    end
    if st.n ~= n then
        rx.pending[sender] = nil
        return nil
    end
    if st.parts[i] and st.parts[i] ~= payload then
        rx.pending[sender] = nil
        return nil
    end
    if not st.parts[i] then
        st.parts[i] = payload
        st.count = st.count + 1
    end
    if st.count == n then
        rx.pending[sender] = nil
        local quests = P.Decode(table.concat(st.parts))
        if quests then
            rx.finished[sender] = { token = token, session = session, sequence = sequence }
            return quests
        end
    end
end
