local _, ns = ...
local CreateFrame = ns.CreateFrame -- (Core: frames made inside an open gamepad window)

-- Diagnostics: the game's gamepad state must stay untainted (an addon's taint in it makes the game refuse its own
-- calls later). A few times a second with the gamepad interface on, the game's gamepad tables are looked through; the
-- first value found tainted is kept in the errorLog with what OneMoreQuest did just before (ns.getActivityText), which
-- names the culprit where the stack of a later refusal cannot. Only ever read: nothing of the game's is changed.
local Gamepad = ns.Gamepad

local SCAN_SECONDS, SCAN_MAX_VALUES = 0.25, 4000
-- The map's own gamepad fields: each looked at itself, then into
local MAP_KEYS = {
    "currentFocus",
    "questLogTooltipBindings",
    "worldMapCursorBindings",
    "questDetailCursorBindings",
    "navBarBindings",
    "worldMapFooter",
    "questLogFooter",
    "questDetailsFooter",
}
local MAP_PATHS = {}
for index = 1, #MAP_KEYS do
    MAP_PATHS[index] = "WorldMapFrame." .. MAP_KEYS[index]
end

-- Reused across scans so clean 4 Hz scans on gamepad UI allocate no tables or strings
local scanSeen = {}
local scanBudget = { left = 0 }

---@return boolean isSecure The table's value at the key is untainted (keys the game cannot ask of: taken as untainted;
---asked safely, the watch must never break the game)
---@return string? taintedBy The addon that tainted it
local function isSecureAt(container, key)
    local keyType = type(key)
    if type(issecurevariable) ~= "function" or (keyType ~= "string" and keyType ~= "number") then
        return true
    end
    local isAsked, isSecure, taintedBy = pcall(issecurevariable, container, key)
    if not isAsked then
        return true
    end
    return isSecure, taintedBy
end

---@return string? suffix The first tainted value's key path within root, to a depth, within the scan's budget
---@return string? taintedBy
local function scanTable(root, depth, seen, budget)
    if type(root) ~= "table" or seen[root] or budget.left <= 0 then
        return nil
    end
    seen[root] = true
    for key, value in pairs(root) do
        budget.left = budget.left - 1
        if budget.left <= 0 then
            return nil
        end
        local isSecure, taintedBy = isSecureAt(root, key)
        if not isSecure then
            return tostring(key), taintedBy
        end
        -- (into the game's tables, not into frames: OneMoreQuest's own frames are its own to taint)
        if depth > 0 and type(value) == "table" and type(rawget(value, 0)) ~= "userdata" then
            local found, by = scanTable(value, depth - 1, seen, budget)
            if found then
                return tostring(key) .. "." .. found, by
            end
        end
    end
    return nil
end

local function scanRoot(root, path, depth)
    if type(root) ~= "table" then
        return nil
    end
    local found, by = scanTable(root, depth, scanSeen, scanBudget)
    if found then
        return path .. "." .. found, by
    end
    return nil
end

---@return string? path The first tainted value of the game's gamepad state
---@return string? taintedBy
local function findGameTaint()
    for key in pairs(scanSeen) do
        scanSeen[key] = nil
    end
    scanBudget.left = SCAN_MAX_VALUES
    local found, by =
        scanRoot(GamepadSharedUtility and GamepadSharedUtility.InputBindingManager, "InputBindingManager", 4)
    if found then
        return found, by
    end
    found, by = scanRoot(_G.SmartNavigation, "SmartNavigation", 2)
    if found then
        return found, by
    end
    found, by = scanRoot(GamepadMode and GamepadMode.FrameControlsManager, "FrameControlsManager", 2)
    if found then
        return found, by
    end
    found, by = scanRoot(_G.GamepadRadial, "GamepadRadial", 1)
    if found then
        return found, by
    end
    local map = _G.WorldMapFrame
    if map then
        for index = 1, #MAP_KEYS do
            local key = MAP_KEYS[index]
            local isSecure, taintedBy = isSecureAt(map, key)
            if not isSecure then
                return MAP_PATHS[index], taintedBy
            end
            found, by = scanRoot(map[key], MAP_PATHS[index], 2)
            if found then
                return found, by
            end
        end
    end
    return nil
end

local taintScanner
local hasFoundTaint = false

---Starts the watch (once; never where the game cannot tell what is tainted). It stops at the first taint found.
function Gamepad.watchGameTaint()
    if taintScanner or type(issecurevariable) ~= "function" then
        return
    end
    taintScanner = CreateFrame("Frame")
    taintScanner:SetShown(Gamepad.isGamepadUI() == true and not hasFoundTaint)
    local elapsedSince = 0
    taintScanner:SetScript("OnUpdate", function(scanner, elapsed)
        elapsedSince = elapsedSince + elapsed
        if elapsedSince < SCAN_SECONDS then
            return
        end
        elapsedSince = 0
        if not Gamepad.isGamepadUI() then
            scanner:Hide()
            return
        end
        local found, taintedBy = findGameTaint()
        if found then
            hasFoundTaint = true
            ns.Timing.noteError(
                "The game's gamepad state was tainted by " .. tostring(taintedBy) .. ": " .. found,
                "OneMoreQuest's last doings:\n" .. ns.getActivityText()
            )
            scanner:Hide()
        end
    end)
end

---Shows the taint watch only while the gamepad interface is on (hidden at rest on mouse and keyboard).
function Gamepad.syncTaintWatch()
    if Gamepad.isGamepadUI() then
        if not hasFoundTaint then
            Gamepad.watchGameTaint()
            if taintScanner then
                taintScanner:Show()
            end
        end
    elseif taintScanner then
        taintScanner:Hide()
    end
end
