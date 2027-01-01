# OneMoreQuest's API

Other addons can work with OneMoreQuest in two ways:

- **Give it something.** Quest texts in another language, a quest narration, auction prices, drop rates, a
  waypoint arrow, your own nameplates for its quest lines to stand on, lines of your own in its tracker, buttons and icons of your own in its tracker's rows, a quest
  history, or word that your addon announces quest news or keeps the map where the player put it. Your addon
  registers an _integration_, which the player sees in OneMoreQuest's settings (Integrations) and can switch on or
  off.
- **Read it and drive it.** Read the quest log as OneMoreQuest shows it, what a creature is wanted for and where a
  quest leads; open a quest's page, put it in focus, show it on the map or put a waypoint on it; and hear when the
  focus, the quests, the tracked quests or the integrations change.

A small **bridge** addon can also connect a third addon to OneMoreQuest, without either author changing theirs.

A working example to copy from is in [`tools/examples/OneMoreQuest_Example`](../tools/examples/OneMoreQuest_Example).
OneMoreQuest's own integrations with Azeroth česky, WoWF.cz, Spoken, Auctionator, Tnny's Mob Loot, TomTom and
EllesmereUI's nameplates use this same API, exactly as your addon would: they are in
[`addons/OneMoreQuest/Integrations`](../addons/OneMoreQuest/Integrations), one file each.

Writing your integration with an AI assistant? Give it [`docs/API-agents.md`](API-agents.md): the same API as a
contract, every type and limit, the rules, the mistakes to avoid and how to check the result.

## Quick start

Five minutes to an integration the player sees:

1. **Your TOC** names OneMoreQuest as optional, so your addon works with or without it:

   ```
   ## Interface: 16001
   ## Title: My Addon
   ## OptionalDeps: OneMoreQuest

   MyAddon.lua
   ```

2. **Your file** puts a function on OneMoreQuest's waiting list. It runs once OneMoreQuest is ready, whatever order
   the addons load in, and never without OneMoreQuest:

   ```lua
   local addonName = ...

   OneMoreQuestPending = OneMoreQuestPending or {}
   table.insert(OneMoreQuestPending, function()
       local OMQ = OneMoreQuestAPI.GetInterface(1, addonName)
       local isTaken, why = OMQ.RegisterIntegration({
           id = addonName,
           label = "My Addon",
           about = "Auction prices from My Addon's scans.",
           providers = {
               prices = { getPrice = function(itemId) return MyAddonDB and MyAddonDB.prices[itemId] end },
           },
       })
       if not isTaken then
           print(addonName .. ": " .. tostring(why))
       end
   end)
   ```

3. **Log in** (or `/reload`). If OneMoreQuest refused your integration, it says why in chat, once.
4. **Look in Settings, Integrations** (`/omq settings`): your addon has a row there, with what it gives, whether it
   works now, and a switch. Switch it off and on to see OneMoreQuest let go of it and take it back.
5. **Check it from the chat line** any time:
   `/run local s=OneMoreQuestAPI.GetInterface(1).GetIntegrationState("MyAddon") print(s and s.state, s and s.problem)`.
   `active` means it is in use.

Then pick the kinds you give (below) and fill in their functions.

## Getting the interface

One line works whatever order the addons load in: put a function on OneMoreQuest's waiting list.

```lua
OneMoreQuestPending = OneMoreQuestPending or {}
table.insert(OneMoreQuestPending, function(OMQ)
    -- OMQ is version 1 of the API: register, read, listen, all from here
end)
```

OneMoreQuest calls it at login once every addon has loaded, or, when your addon loads later (on demand, by hand),
as soon as it has loaded. Nothing happens without OneMoreQuest, and nothing errors. The list also takes a descriptor
instead of a function (`table.insert(OneMoreQuestPending, integration)`), registered the same way.

When your addon loads after OneMoreQuest (`## OptionalDeps: OneMoreQuest` in your TOC), you can also ask for it
directly:

```lua
local OMQ = OneMoreQuestAPI and OneMoreQuestAPI.GetInterface(1, "MyAddon")
if not OMQ then
    return -- OneMoreQuest is not installed, or too old for version 1
end
```

Mind that OneMoreQuest itself names some addons in its `## OptionalDeps` (TnnysMobLoot, Auctionator, TomTom,
AzerothCesky, WowfCZ, Spoken, Spoken_Quests, ForeverDungeonJournal): those load before it, so
`OneMoreQuestAPI` is not there yet as their files run. For them the waiting list is the way.

`GetInterface(1, "MyAddon")` gives version 1 as a table of functions, your own copy. The name (your folder name)
is optional: with it, your listeners' errors say they are yours, and an integration you register without `by` is
by you. Call the functions with a dot, `OMQ.GetQuest(id)`: a colon is an error. A version stays as released: new functions
may be added to it (check one with `if OMQ.NewThing then`), and anything that would break a caller becomes version
2, offered beside version 1. `OMQ.GetKinds()` lists the kinds this OneMoreQuest takes, so an addon written for a
newer one can tell what an older one can use.

A bridge (below) adds `## Dependencies: OneMoreQuest, TheOtherAddon`.

## Coming from other addons

What you know from other addons, and how OneMoreQuest does it:

| You know                                          | In OneMoreQuest                                                                                                                                                                                                                                                                                                          |
| ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Auctionator's `Auctionator.API.v1` and callerID   | The same policy: `GetInterface(1, "MyAddon")` is version 1, frozen as released (functions may be added; a change that would break you is version 2, beside it). Your name says whose errors and registrations they are.                                                                                                  |
| LibDataBroker's live data objects                 | Your integration is copied as you register it: changing your table later changes nothing. When what you give changes (prices after a scan), call `OMQ.NotifyChanged()`; quest texts, nameplates and the tracker have a `start(onChange)` of their own.                                                                   |
| CallbackHandler, AceEvent, DBM, BigWigs callbacks | `OMQ.On(event, fn)` answers a handle for `OMQ.Off(handle)`. Your function gets the event's own arguments, **not the event's name first**. It is called a frame after the change, once for a burst of the same event (with the last arguments), never in the middle of OneMoreQuest's drawing.                            |
| Questie's `Questie.API.RegisterOnReady`           | A function on the waiting list is your on-ready: called once OneMoreQuest is ready, at once if it already is.                                                                                                                                                                                                            |
| `## OptionalDeps` and a direct call               | Works: `## OptionalDeps: OneMoreQuest`, then `OneMoreQuestAPI.GetInterface(1, "MyAddon")` as your files load. So does `EventUtil.ContinueOnAddOnLoaded("OneMoreQuest", fn)`. The waiting list is the one way for the addons OneMoreQuest itself loads after (its own OptionalDeps), and works for every other addon too. |
| Colour codes in your texts                        | Shown as written: escape codes (colours, textures, links) in what you give show as plain text, never run. Give plain text (labels, statuses, tracker lines); OneMoreQuest colours what it draws itself.                                                                                                                  |
| Errors in your callbacks                          | Caught where they happen and given to the game's error handler with the stack (BugSack shows your file and line), tagged with your integration's id. Five errors in a session stop your integration until the player switches it on again in Settings, Integrations.                                                     |

Two traps the game sets for everyone: `C_AddOns.IsAddOnLoaded(name)` answers two values, and its first is true while that
addon's own files are still loading (the second says it has finished); and calling with a colon, `OMQ:GetQuest(id)`,
passes the interface as the quest id. OneMoreQuest refuses the colon with an error at your line.

## Registering an integration

The simplest one, an addon giving its own prices:

```lua
OMQ.RegisterIntegration({
    id = "MyAddon",                 -- your addon's folder name
    providers = {
        prices = { getPrice = function(itemId) return MyAddonPrices[itemId] end },
    },
})
```

Everything else is optional:

```lua
OMQ.RegisterIntegration({
    id = "MyAddon",
    label = "My Addon",             -- its name as players know it (up to 48 characters); the id by default
    about = "Czech quest titles in every OneMoreQuest window.", -- what it brings (up to 300)
    isEnabledByDefault = true,      -- false: off until the player switches it on
    detect = function() return MyAddonDB end, -- whether it can work now: anything but nil and false is a yes
    getStatus = function() return "Switched off in its own settings." end, -- shown in its row
    providers = { ... },
})
```

Who is who, in three cases:

| You are                                  | `id`                          | `by`                     | `addon`                  |
| ---------------------------------------- | ----------------------------- | ------------------------ | ------------------------ |
| an addon giving its own features         | your folder name              | leave it out (your `id`) | leave it out             |
| a bridge, connecting a third addon       | `"MyBridge:TheOtherAddon"`    | your folder name         | the third addon's folder |
| OneMoreQuest's own built-in integrations | the other addon's folder name | `"OneMoreQuest"`         | the other addon's folder |

`addon` names the addon whose features an integration uses: while that addon is not enabled in the game, the
integration waits in a folder of its own in the settings, off, and comes into play by itself once the player enables
it. `by = "OneMoreQuest"` is OneMoreQuest's own alone: another addon saying so is refused.

`RegisterIntegration` answers `true`, or `false` and why:

```lua
local isTaken, why = OMQ.RegisterIntegration(integration)
if not isTaken then print("MyAddon: " .. why) end
```

It is refused for a missing `id`, an id already taken, a provider that is not a table, a function a kind requires,
or quest texts in a language OneMoreQuest does not speak. A kind this OneMoreQuest does not take is left out, and the
rest is taken (`isTaken` is `true`, and `why` says what was left out). OneMoreQuest also says each refusal once in
chat. `OMQ.GetIntegrationState(id)` tells you where yours stands any time after: `{ state, errors, problem, note }`,
`state` being `"active"`, `"off"`, `"stopped"`, `"waiting"`, `"absent"` (its `addon` not enabled), `"replaced"` or
`"refused"`.

What the player sees and controls:

- A row in Settings, Integrations, under the plate of what it gives (quest texts and narration, quest data and worth,
  map and window, nameplates and tracker, group): your addon's icon (its TOC's `## IconTexture`, else the first
  letter of `label`), its name, a badge (Built in; Its own, for an addon registering itself; Bridge, with "by" and
  the bridge's name), what it brings, what it gives, where it stands, and a switch. The page filters by state: all,
  on, off. One whose `addon` is not enabled in the game is kept apart, in a folder folded shut under the rest: off,
  with no switch.
- Its state: on; switched off; not enabled (its `addon` not loaded, and `detect` does not find it either); not in
  use now (its `addon` is loaded, but `detect` says no: your `getStatus` can say why); or stopped after errors. An
  integration that errors five times in a session is taken out of play until the player switches it on again.
- When two integrations give the same kind, the player picks which one is asked first.

**When your addon registers itself** and OneMoreQuest has its own built-in integration with your addon, register
under your folder name as above: yours takes that id, the player's switch for it included, and the built-in one
stands aside while yours is in play. Should yours be switched off, stopped or waiting, the built-in one carries on.

**When what you give changes** (your prices after a scan, your drop rates), call `OMQ.NotifyChanged()`: what
OneMoreQuest worked out from it (a kill's worth, a quest's worth) is worked out again a frame later, once however
often you call it. Quest texts, nameplates and the tracker have a `start(onChange)` of their own for this.

### What is copied and checked

OneMoreQuest copies what you register, so changing your table afterwards changes nothing. Every answer of yours is
checked against what the kind expects, and anything else counts as no answer. Texts are cut to a length (never inside
a letter) and shown as plain text: escape codes (`|c`, `|T`, `|H`) are shown as written, not run. Every call into
your functions is guarded: an error goes to the game's error handler with your integration's id and counts against
it, and the next provider answers. A yes-or-no answer is a yes for anything but `nil` and `false`.

## The kinds

OneMoreQuest asks your functions often, sometimes many times in one frame. Answer from memory and fast: no scanning
and no new tables per call.

### `prices`: auction prices

```lua
prices = {
    getPrice = function(itemId) return 1250 end, -- the lowest known auction price in copper; nil when unknown
}
```

Used for the worth of quest rewards and of drops (the setting "Use auction prices"). Several are asked in the
player's order; the first number wins. The vendor's price is always there underneath.

### `lootRates`: drop rates

```lua
lootRates = {
    -- What a creature drops, nil when you know nothing of it
    getMobLoot = function(npcId, npcName)
        return {
            drops = { [2589] = { chance = 0.35, isQuestOnly = false } }, -- itemId = chance from 0 to 1
            kills = 412,      -- optional: how many kills it is based on
            source = "mine",  -- optional: a short word for where it comes from
        }
    end,
}
```

Used for drop chances in the quest window, on nameplates and in the kill and profit numbers. OneMoreQuest keeps
each creature's answer until the integrations change.

### `waypoints`: a waypoint arrow

```lua
waypoints = {
    menuLabel = "Set a MyArrow waypoint",                  -- optional: the tracker menu's words
    set = function(uiMapId, x, y, title) return handle end, -- x and y from 0 to 1; a handle to clear it by
    clear = function(handle) end,
}
```

One arrow is used at a time: the player's pick. Without one, the game's own waypoint.

### `translation`: quest texts in another language

```lua
translation = {
    language = "cs",                                     -- required: used only while OneMoreQuest speaks it
    isOn = function() return true end,                   -- required: it translates now
    getTitle = function(questId, english, isInLog) end,  -- required: the title, or nil
    getObjective = function(questId, text, fulfilled, required, kind, objectiveCount) end, -- "Kraul Guano: 3/12"
    getObjectives = function(questId, english) end,      -- the quest's "what it asks" text
    getDescription = function(questId, english) end,     -- the quest's story
    start = function(onChange) end,                      -- called once: call onChange when your answers change
    getSettingsKey = function() return "on" end,         -- optional: your settings in a word, for an addon that
                                                         -- cannot call onChange
}
```

OneMoreQuest keeps your answers until you call `onChange` (or `getSettingsKey` answers something else), and shows
them only: the English stays in its records for matching and saving.

### `voice`: quest narration

```lua
voice = {
    language = "en",                           -- for a narration alone: the language it speaks (required then)
    isOn = function() return true end,         -- required, as are the five below
    hasRecording = function(questId) return true end,
    getState = function(questId) return "queued", 2 end, -- "idle", "playing", "paused" or "queued" and its place
    play = function(questId) end,              -- now, interrupting what plays
    queue = function(questId) end,             -- at the end of the queue
    stop = function(questId) end,              -- stop it, or take it off the queue
    start = function(onChange) end,            -- optional: call onChange when something starts, stops or queues
}
```

Given with `translation`, the narration speaks that language. The languages OneMoreQuest speaks are `"en"` and
`"cs"`: quest texts or a narration in another are refused, as they would never be asked. The quest window shows Play and Queue buttons for a
quest you have a recording of.

### `nameplates`: your own nameplates

For an addon that draws nameplates of its own in place of the game's (and hides or empties the game's unit frame,
as EllesmereUI does). OneMoreQuest shows what quests want of a creature on its nameplate: a line for each objective
under the bar or over the name, or icons beside the plate. On the game's plate those are tied to its unit frame; tell
OneMoreQuest where yours is, and they stand on your plate instead.

```lua
nameplates = {
    -- required: your plate for this unit, or nil where you leave the game's plate as it is (friendly units, say)
    getPlate = function(unit, nameplate)   -- "nameplate3", and the game's nameplate frame for it
        local plate = myPlatesByUnit[unit]
        if not plate then return nil end
        return {
            frame = plate,           -- required: the frame OneMoreQuest's parts ride on (they take its scale, and
                                     -- show while it shows)
            bar = plate.healthBar,   -- the health bar: lines start at its left edge, under it or over the name;
                                     -- without it, the frame's own edges
            name = plate.nameText,   -- the name over the bar: lines over the name keep clear of its font's height
            left = plate.raidIcon,   -- what stands outermost at the bar's left: icons on the left go past it
            right = plate.levelText, -- the same at the right
            under = plate.castBar,   -- what you show under the bar only now and then (a cast bar): while it shows,
                                     -- lines under the bar start under it; OneMoreQuest watches it come and go
        }
    end,
    start = function(redraw) end,    -- optional: called once; call redraw() when your plates were made or rebuilt
                                     -- after the game's (OneMoreQuest draws every plate again on the next frame)
}
```

Asked whenever OneMoreQuest draws a plate: when the game gives the plate its unit, once more on the next frame (your
plate may be made in the same moment), and when the quests, the target, the mouse-over creature, a raid mark or the
settings change. Never per frame. Several nameplate addons are asked in the player's order; the first that answers a
plate wins, and a plate none answers stays the game's.

What is checked:

- `frame` must be one of the game's frames that addons may use (not forbidden, able to hold others); anything else
  and the plate stays the game's.
- `bar`, `name`, `left` and `right` are kept only when each is a region (a frame, a texture, a font string) that is
  not forbidden; otherwise `bar` falls back to `frame`, `left` and `right` to `bar`, and `name` counts as none.
- Nothing you give is measured: the game lets no addon measure a nameplate's parts, yours included, so OneMoreQuest
  only anchors to them. The name's font size is the one thing asked of it.

When your plate goes to another unit, OneMoreQuest's parts leave it: they are hidden and given back to the game's
plate as the game takes the unit away.

### `tracker`: your own things in the tracker

For an addon that tracks something the player is after, such as a crafting addon with the reagents still to gather.
Its sections are drawn in OneMoreQuest's tracker under the quests, in the tracker's own look: each a heading like a
zone's (the player folds it with a click, and the fold is kept), lines under it like objectives.

```lua
tracker = {
    -- required: what you show now, a list of sections
    getSections = function()
        return {
            {
                id = "smelting",                   -- your name for it (a text or a number): given back on clicks,
                                                   -- and the player's fold is kept by it; without one, the title
                title = "Smelting: Copper Bar",    -- required: the heading
                lines = {
                    {
                        text = "Copper Ore",       -- required
                        have = 3, need = 10,       -- optional: shown "3/10 Copper Ore", done once have reaches need
                        itemId = 2770,             -- optional: its icon, and its tooltip on a hover
                        icon = 135232,             -- optional: a texture (a file id or a path) before the text;
                                                   -- without it, the item's icon
                        id = 2770,                 -- optional: a line with an id takes clicks (onClick)
                        isDone = false,            -- optional: greyed, as a line whose count is reached is
                    },
                    { text = "Visit a forge" },
                },
            },
        }
    end,
    start = function(onChange) end,      -- optional: called once; call onChange() whenever what you show changed
    onClick = function(sectionId, lineId, mouseButton) end, -- optional: a click on one of your lines that has an id,
                                                             -- or a right click on your heading (lineId nil)
}
```

OneMoreQuest asks `getSections` once when you come into play, then keeps your answer: it is asked again only after
you call `onChange`, or when the integrations in play change. Drawing the tracker again (it does every few yards
walked) asks you nothing. So call `onChange` when your counts change (your bags, your list), not on a timer. Called
from inside `getSections`, you are asked again at the next drawing. Every addon in play is drawn, in the order they registered.

What is checked:

- At most 8 sections, each of at most 20 lines; a section without a title and a line without a text are left out,
  as is anything that is not a table.
- Titles are cut to 60 characters and texts to 120, and shown as plain text: escape codes are shown as written.
- `have` and `need` are whole numbers from 0 to a million; a `need` below 1 means no count; `have` without `need` is
  ignored.
- `id` is a number or a text (cut to 64 characters). `itemId` is a whole number above 0. `icon` is a file id, or a
  path without escape codes (at most 200 characters).
- Your answer is copied: changing your tables afterwards changes nothing until you call `onChange`.

The tracker shows while it has your sections even with no quest to track; it stays folded or hidden as the player
chose (in a fight, in a dungeon).

### `trackerButtons`: your own things in the tracker's rows

For an addon that adds something to a row of the tracker: a button beside a quest's title that targets a creature
the quest wants, an icon on one of your own tracker lines (a recipe), a small text. OneMoreQuest keeps the room for
it right of the row's text and before its own marks (a quest's narration speaker, its chain mark and step), and
shortens the text to end before it, so nothing covers anything.

```lua
trackerButtons = {
    width = 16,                       -- optional: your slot's width, 8 to 48 (16 by default); as tall as the row
    -- optional: whether you want a slot on this row; without it, every quest's title row
    wants = function(row)             -- row: { kind = "quest", questId } or
        return row.kind == "quest"    --      { kind = "line", integration, section, line } (a tracker line's)
    end,
    -- required: your slots now, in view (an empty list: none)
    place = function(slots)
        for _, slot in ipairs(slots) do
            -- slot.kind, slot.questId (or slot.integration, slot.section, slot.line): the row it is on
            -- slot.frame: a frame of the row's own, for your plain UI (an icon, a text, a plain button)
            -- slot.x, slot.y, slot.width, slot.height, slot.scale: where it is on the screen (below)
        end
    end,
}
```

`wants` is asked as each row is drawn, which is often (every few yards walked): answer from memory. `place` is
called a frame after a drawing that changed your slots (moved, came, went), never in the middle of one, and again
after a fight ends. It is not called when nothing changed.

For a protected button that should follow the tracker while dragged, add an optional `move(slots)` callback. It
receives the same slot structure with live positions, only while dragging outside combat and at most 30 times a second
when positions change. Reposition existing buttons here; do not redraw rows or change which slots you request. The
regular `place(slots)` remains authoritative on release and handles row changes and combat recovery as before.

**Plain UI** goes on `slot.frame`: parent your things to it, or anchor them to it. It scrolls, hides and fades with
its row. The tracker reuses its rows for other quests, so anchor again on each `place` call, and hide what a call no
longer gives a slot for.

**A button the game protects** (targeting, casting, using an item) may not be anchored to the tracker: whatever a
protected frame is anchored to becomes protected too, and the tracker could no longer move in a fight. Make it a
child of `UIParent` and put it on the slot by its screen place, as OneMoreQuest's own quest item buttons are:

```lua
button:SetScale(slot.scale)
button:SetSize(slot.width, slot.height)
button:ClearAllPoints()
button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", slot.x, slot.y)
```

In a fight such a button cannot move or show: leave it where it is (check `InCombatLockdown()`), and `place` is
called again once the fight is over. Switched off in the settings, your integration's `place` is given an empty list
once: take your things away.

Several addons' slots stand side by side on a row, in the player's order, the first nearest OneMoreQuest's marks.

### `history`: a quest history

For an addon that keeps a record of quests handed in (a journal, a statistics addon). OneMoreQuest's chronicle reads
every history in play as one: a quest found in several is one entry, the most trusted record's, with what it lacks
filled in from the others. Yours is trusted after OneMoreQuest's own chronicle and Questie's journey, before the
game's bare list of completed quests.

```lua
history = {
    -- required: every hand-in you know of
    getCompletions = function()
        return {
            { questId = 783, turnedInAt = 1732800000, acceptedAt = 1732799000, playerLevel = 2, acceptedLevel = 1,
              duration = 1000, experience = 85, money = 0 },
            { questId = 790 },  -- known only as done: no date
        }
    end,
    getLevelUps = function() return { { level = 2, at = 1732800100 } } end, -- optional
}
```

What is checked: a record needs a `questId` (a whole number above 0); times, experience and money are whole numbers
from 0, levels from 0 to 100; anything else in a record is left out, as is anything that is not a record. At most
20,000 records. OneMoreQuest reads your history again whenever its own changes (a quest handed in) and when the
integrations change, so keep `getCompletions` an answer from memory.

### `announce`: your addon announces quest news

For an addon that tells the group in chat when an objective is done or a quest is ready to hand in, so OneMoreQuest's
own announcements keep quiet about what yours says.

```lua
announce = {
    announces = function(kind) return kind == "ready" end, -- required: "objective" or "ready"; true when you announce it
}
```

### `moments`: OneMoreQuest's window and the map

For an addon that moves or sizes the world map, or stands beside it.

```lua
moments = {
    placesMap = function() return true end,        -- you keep the map where the player put it: OneMoreQuest's window
                                                   -- then does not move it to make room
    onDockChanged = function(isDocked) end,        -- OneMoreQuest's window docked beside the map, or left it
    onLoginSettled = function() end,               -- a few seconds after login, once the screen has settled
}
```

Every function is optional. `onDockChanged` is told twice for each change: at once, and again on the next frame,
for what other addons place as the map settles. `onLoginSettled` is told once, a few seconds after login: an
integration registered after that does not hear it.

The other kinds OneMoreQuest has (quest data, the joined-up map, party progress) are not open to other addons in
version 1: their contracts are OneMoreQuest's own tables (the quest database's fields, a map's own reckoning, its
party messages).

## Reading

Every reading is a copy, yours to keep.

| Function                  | Gives                                                                                                                                                                                                                                                                    |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `GetVersion()`            | OneMoreQuest's version, `"0.17.0"`                                                                                                                                                                                                                                       |
| `GetQuest(questId)`       | A quest of the player's log: `{ questId, title, englishTitle, level, isComplete, objectives }`, each objective `{ text, englishText, kind, have, need, isDone }`; nil for a quest not in the log. `title` and `text` are as shown (translated when a translation is on). |
| `GetLogQuests()`          | The ids of the quests in the log                                                                                                                                                                                                                                         |
| `GetTrackedQuests()`      | The ids of the tracked quests                                                                                                                                                                                                                                            |
| `GetFocusedQuest()`       | The id of the quest in focus, or nil                                                                                                                                                                                                                                     |
| `GetQuestColor(questId)`  | A tracked quest's colour on the map and nameplates: `r, g, b` from 0 to 1                                                                                                                                                                                                |
| `GetCreatureWants(npcId)` | What the quests of the log want of a creature, as its nameplate shows it: `{ { kind, questId, label, have, need, chance, isDone } }`, `kind` `"kill"` or `"loot"`, `chance` from 0 to 1 where the player's spoiler choices tell it. Empty when none wants it.            |
| `GetQuestPlaces(questId)` | Where a quest of the log leads now, as the map marks it: `{ { uiMapId, x, y, isTurnIn } }`, `x` and `y` from 0 to 1, at most 100. Empty for a quest not in the log, or one whose places the spoiler choices hold back.                                                   |

## Doing

What the player could do with a click.

| Function                  | Does                                                                                                                                                                                                                                               |
| ------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `OpenQuest(questId)`      | Opens the quest's page: in the quest window beside the map (alone during a fight), on the Available tab for a quest not in the log. Answers whether it opened: not for an id that is no quest.                                                     |
| `FocusQuest(questId)`     | Puts a quest of the log in focus; `FocusQuest(nil)` lets go of it. Answers whether it did.                                                                                                                                                         |
| `ShowQuestOnMap(questId)` | Opens the map on where a quest of the log leads, without opening its page. Not during a fight with the map closed (the game opens no map for an addon then), and not where the spoiler choices hold the place back. Answers whether the map shows. |
| `SetWaypoint(questId)`    | Puts a waypoint on the quest's nearest place: on the waypoint arrow in play (TomTom), else the game's own. Answers whether it did.                                                                                                                 |

## Hearing

```lua
local handle = OMQ.On("FOCUS_CHANGED", function(questId) end) -- the event's arguments, not its name
OMQ.Off(handle)
```

| Event                  | Arguments        | When                                                                     |
| ---------------------- | ---------------- | ------------------------------------------------------------------------ |
| `FOCUS_CHANGED`        | `questId` or nil | The quest in focus changed                                               |
| `QUESTS_CHANGED`       |                  | The quest log changed: a quest taken, done or left, an objective's count |
| `TRACKED_CHANGED`      |                  | A quest was tracked or untracked, or the tracked ones changed order      |
| `INTEGRATIONS_CHANGED` |                  | An integration registered, was switched, stopped, or its addon loaded    |

Listeners are called a frame after the change, never inside OneMoreQuest's own drawing, once for a burst of the same
event, in the order they were added; one added from inside a listener hears the next telling. A listener that
errors five times is no longer called. `On` with an event OneMoreQuest does not tell, or without a function, is an
error at your line. `QUESTS_CHANGED` and `TRACKED_CHANGED` are told against the log as it was when your first
listener was added.

## Quest menus

A right click on a quest in OneMoreQuest's quest window or tracker opens the game's menu, tagged
`"MENU_ONEMOREQUEST_QUEST"`. Add your entries to it as you would to the game's own quest menus, with the game's
`Menu.ModifyMenu`; no interface is needed:

```lua
Menu.ModifyMenu("MENU_ONEMOREQUEST_QUEST", function(owner, root, contextData)
    local questId = contextData and contextData.questID -- the quest the menu is for
    if not questId then
        return
    end
    root:CreateDivider()
    root:CreateButton("My addon: show its guide", function()
        MyAddon.ShowGuide(questId)
    end)
end)
```

Read the quest from `contextData.questID`, never from `owner`: the owner is a row OneMoreQuest reuses for other
quests. Your entries come after OneMoreQuest's. With the game's gamepad interface on, OneMoreQuest draws its menus
itself and they carry no other addon's entries.

## Testing it

What each state of yours means, and what to do about it (`OMQ.GetIntegrationState(id).state`, also shown in its row
in Settings, Integrations):

| State        | Means                                                                                 | Do                                                                                                 |
| ------------ | ------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| `"active"`   | In use                                                                                | Nothing: it works                                                                                  |
| `"refused"`  | Not taken; `problem` says why (also said once in chat)                                | Fix what it names: a missing `id`, a required function, a provider that is not a table, a language |
| `"off"`      | The player switched it off, or `isEnabledByDefault = false`                           | Switch it on in Settings, Integrations                                                             |
| `"waiting"`  | Your `detect` answers no (its `addon` loaded, when it names one)                      | Your `getStatus` should say why ("Switched off in its own settings.")                              |
| `"absent"`   | Its `addon` is not enabled in the game, and `detect` does not find it                 | Enable that addon; a bridge waits for it                                                           |
| `"stopped"`  | Five errors this session                                                              | Read the errors (BugSack, or the game's error popup), fix them, switch it on again                 |
| `"replaced"` | An integration under the same id took its place (a built-in standing aside for yours) | Nothing: the one in play is the other                                                              |

`note` says what was left out while the rest was taken (a kind this OneMoreQuest does not know yet).

Ways to see your integration at work:

- **Prices and drop rates**: a quest's worth in the quest window, and the drop chances on a quest creature's
  nameplate. After a change of yours, `OMQ.NotifyChanged()` and the numbers follow a frame later.
- **Quest texts and narration**: a quest's page in the quest window (`/omq log`); narration shows Play and Queue there.
- **Nameplates**: a creature a tracked quest wants to kill or loot from, its plate in view.
- **Tracker lines and buttons**: the tracker (`/omq`).
- **Listeners**: `print` in your function, then change the focus, take a quest, untrack one.

Errors in your functions go to the game's error handler with your file and line and your integration's id
(BugSack shows them; without it, turn on the game's Lua errors: `/console scriptErrors 1`). Each counts against your
integration: `GetIntegrationState(id).errors`.

## Before you publish

- [ ] `## OptionalDeps: OneMoreQuest` in your TOC, and nothing breaks with OneMoreQuest missing or disabled.
- [ ] Registered through the waiting list, or `GetInterface(1, "YourAddon")` after OneMoreQuest has loaded.
- [ ] `id` is your folder name (a bridge: `"YourBridge:TheOtherAddon"` with `by` and `addon`).
- [ ] `label` and `about` say, in the player's words, what your addon gives.
- [ ] Every function answers from memory: no scanning, no new tables per call (OneMoreQuest asks often).
- [ ] `OMQ.NotifyChanged()` (or the kind's own `onChange`) when your data changes, not on a timer.
- [ ] Functions called with a dot (`OMQ.GetQuest(id)`), listeners take the event's arguments with no event name.
- [ ] Texts you give are plain: no colour codes or links.
- [ ] Nothing protected (a secure button) anchored to the tracker; placed on `UIParent`, and left alone in a fight.
- [ ] Its row in Settings, Integrations reads well, and switching it off takes everything of yours away.
- [ ] `GetIntegrationState` says `"active"`, with `errors` 0 after a session of play.

## A bridge

A bridge connects an addon to OneMoreQuest when neither author has done it. Two files:

```
## Interface: 16001
## Title: OneMoreQuest + Auctionator
## Dependencies: OneMoreQuest, Auctionator

Bridge.lua
```

```lua
local OMQ = OneMoreQuestAPI.GetInterface(1)
OMQ.RegisterIntegration({
    id = "OneMoreQuest_Auctionator:Auctionator",
    by = "OneMoreQuest_Auctionator",
    addon = "Auctionator",
    label = "Auctionator (bridge)",
    about = "Auction prices in quests' worth.",
    providers = {
        prices = {
            getPrice = function(itemId)
                return Auctionator.API.v1.GetAuctionPriceByItemID("OneMoreQuest_Auctionator", itemId)
            end,
        },
    },
})
```

OneMoreQuest ships its own Auctionator integration already; a bridge and a built-in for the same addon both show, and
the player keeps the one they want.
