# OneMoreQuest API: the contract, for AI coding agents

This file is for an AI agent (or a human who wants the bare contract) writing a World of Warcraft addon that works
with OneMoreQuest. It states every rule, type and limit as a contract. The explanations, the player's side and longer
examples are in [`API.md`](API.md); where the two differ, the code wins: `addons/OneMoreQuest/Core/PublicAPI.lua`
(the interface), `Core/Integrations.lua` (the registry) and each kind's `defineKind` (its rules).

## The environment

- Game: **WoW: Forever**, client 1.60.1, `## Interface: 16001`. Lua **5.1** (no `goto`, no integer division, no
  `table.unpack`: use `unpack`).
- Use the `C_` namespaces (`C_Item.GetItemInfo`, `C_QuestLog.*`, `C_AddOns.*`). Older clients' globals such as
  `GetItemInfo` do not exist on Forever: code behind `if GetItemInfo then` silently never runs.
- No new globals besides your saved variables and frames the game needs by name. Share through your addon's
  namespace (`local addonName, ns = ...`).
- OneMoreQuest's folder name is `OneMoreQuest`. The API's only global is `OneMoreQuestAPI`; the waiting list is the
  global `OneMoreQuestPending`, which your addon may create.

## Rules (MUST / MUST NOT)

1. MUST list `## OptionalDeps: OneMoreQuest` (or `## Dependencies: OneMoreQuest, TheOtherAddon` for a bridge) and
   MUST work, without errors, when OneMoreQuest is missing.
2. MUST get the interface through the waiting list (below). `OneMoreQuestAPI.GetInterface(1, "YourAddon")` called
   directly works only after OneMoreQuest has loaded.
3. MUST call interface functions with a **dot**: `OMQ.GetQuest(id)`. A colon is an error.
4. Listeners MUST take the event's arguments only: `function(questId)`, never `function(event, questId)`.
5. Functions OneMoreQuest asks for an answer MUST answer from memory and fast: no bag or auction scans, no new
   tables per call, no `C_Timer`, no printing. OneMoreQuest may call them many times in one frame. They are
   `getPrice`, `getMobLoot`, `getPlate`, `getSections`, `wants`, `getCompletions`, `announces`, `placesMap`,
   `detect`, `getStatus` and the `translation` and `voice` getters. Returning the same table every time is fine
   (`getSections` may return one table you change in place): OneMoreQuest copies what it is given. Actions the
   player or OneMoreQuest starts (`onClick`, `place`, `set`, `clear`, `play`, `queue`, `stop`, `start`,
   `onDockChanged`, listeners) may do their work, print included.
6. MUST NOT expect later changes to a registered table to count: it is copied at registration. Call
   `OMQ.NotifyChanged()` (or the kind's own `onChange`) when your data changes.
7. MUST give plain text: escape codes (`|c`, `|T`, `|H`) are shown literally.
8. MUST NOT anchor a protected frame (a secure action button) to anything of OneMoreQuest's. Parent it to `UIParent`
   and place it by screen position (see `trackerButtons`); MUST NOT move or show it while `InCombatLockdown()`.
9. MUST NOT set `by = "OneMoreQuest"`: refused.
10. MUST NOT rely on anything not in this file (OneMoreQuest's own tables, its saved variables, its frames). The
    frames it hands you are the exception: `slot.frame` (trackerButtons) is yours to parent to and anchor to. Version 1
    stays as released; new functions may be added (test with `if OMQ.NewThing then`).

## Getting the interface

```lua
-- MyAddon.lua. TOC: ## Interface: 16001 / ## OptionalDeps: OneMoreQuest / MyAddon.lua
local addonName = ...

OneMoreQuestPending = OneMoreQuestPending or {}
table.insert(OneMoreQuestPending, function()
    -- Called once: at login after every addon has loaded, or at once if this addon loads later. Never without
    -- OneMoreQuest. Errors here go to the game's error handler.
    local OMQ = OneMoreQuestAPI.GetInterface(1, addonName) -- named: errors and registrations are attributed to you
    local isTaken, why = OMQ.RegisterIntegration({
        id = addonName,
        label = "My Addon",
        about = "What it gives, in the player's words.",
        providers = {
            prices = {
                getPrice = function(itemId)
                    return MyAddonDB and MyAddonDB.prices[itemId] -- copper, or nil
                end,
            },
        },
    })
    if not isTaken then
        print(addonName .. ": " .. tostring(why))
    end
end)
```

- The function is also given an unnamed interface as its first argument; prefer `GetInterface(1, addonName)` so
  errors name your addon.
- The waiting list also takes a descriptor table instead of a function: `table.insert(OneMoreQuestPending, descriptor)`.
- `GetInterface(version, caller)`: `version` must be `1` (anything else answers nil); `caller`, when given, must be a
  non-empty string (your folder name), or it is an error.
- `C_AddOns.IsAddOnLoaded(name)` answers two values; the first is true while that addon's files are still loading.

## The interface (version 1)

| Function                          | Arguments              | Returns                                                                                                                                                     |
| --------------------------------- | ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `RegisterIntegration(descriptor)` | the descriptor (below) | `true[, note]` or `false, reason`                                                                                                                           |
| `GetIntegrationState(id)`         | id string              | `{ state, errors, problem, note }` or nil for an id never seen                                                                                              |
| `GetKinds()`                      |                        | sorted list of kind names this OneMoreQuest takes                                                                                                           |
| `NotifyChanged()`                 |                        | nil; what was worked out from your data is redone a frame later, once per frame                                                                             |
| `GetVersion()`                    |                        | `"0.17.0"` style string                                                                                                                                     |
| `GetQuest(questId)`               | number                 | `{ questId, title, englishTitle, level, isComplete, objectives }` or nil (not in the log); each objective `{ text, englishText, kind, have, need, isDone }` |
| `GetLogQuests()`                  |                        | list of quest ids                                                                                                                                           |
| `GetTrackedQuests()`              |                        | list of quest ids                                                                                                                                           |
| `GetFocusedQuest()`               |                        | quest id or nil                                                                                                                                             |
| `GetQuestColor(questId)`          | number                 | `r, g, b` (0 to 1)                                                                                                                                          |
| `GetCreatureWants(npcId)`         | number                 | list of `{ kind = "kill"\|"loot", questId, label, have, need, chance, isDone }`; empty when none                                                            |
| `GetQuestPlaces(questId)`         | number                 | list of `{ uiMapId, x, y, isTurnIn }` (x, y from 0 to 1), at most 100; empty when unknown or held back                                                      |
| `OpenQuest(questId)`              | number                 | boolean: opened                                                                                                                                             |
| `FocusQuest(questId)`             | number or nil          | boolean: done (nil lets go of the focus)                                                                                                                    |
| `ShowQuestOnMap(questId)`         | number                 | boolean: the map shows it                                                                                                                                   |
| `SetWaypoint(questId)`            | number                 | boolean: set                                                                                                                                                |
| `On(event, fn)`                   | event name, function   | a handle; an unknown event or a missing function is an error at your line                                                                                   |
| `Off(handle)`                     | handle                 | nil                                                                                                                                                         |

Every value read is a copy, yours to keep.

### Events

| Event                  | Arguments        | When                                                              |
| ---------------------- | ---------------- | ----------------------------------------------------------------- |
| `FOCUS_CHANGED`        | `questId` or nil | the quest in focus changed                                        |
| `QUESTS_CHANGED`       | none             | a quest taken, done or left, or an objective's count              |
| `TRACKED_CHANGED`      | none             | a quest tracked or untracked, or their order                      |
| `INTEGRATIONS_CHANGED` | none             | an integration registered, switched, stopped, or its addon loaded |

Listeners run one frame after the change, once per burst of the same event (last arguments), never inside
OneMoreQuest's drawing. A listener erroring five times is dropped. `On` works at any time, with or without an
integration, and is not stopped by the player's switches: `Off(handle)` ends it. `FOCUS_CHANGED`'s quest is one of
the log's, so `GetQuest` answers it (check for nil all the same: the log may change before your listener runs). An
event fires only on a change: putting in focus the quest already in focus tells nothing (accepting a quest may focus
it, as the game does).

### Quest menus

OneMoreQuest's quest menus (a right click on a quest in its quest window or tracker) are the game's menus, tagged
`"MENU_ONEMOREQUEST_QUEST"` with context data `{ questID = number }`. Add entries with
`Menu.ModifyMenu("MENU_ONEMOREQUEST_QUEST", function(owner, root, contextData) ... end)`; no interface or integration
is needed. MUST read the quest from `contextData.questID`; MUST NOT read it from `owner` (a pooled row) or keep
`contextData` (a new table each menu). Entries come after OneMoreQuest's. Not called with the gamepad interface on
(OneMoreQuest draws those menus itself).

## The descriptor

| Field                | Type     | Required | Rule                                                                                      |
| -------------------- | -------- | -------- | ----------------------------------------------------------------------------------------- |
| `id`                 | string   | yes      | your folder name; up to 64 characters; unique. A bridge: `"YourBridge:TheOtherAddon"`     |
| `providers`          | table    | yes      | `{ [kindName] = provider table }`; at least one kind this OneMoreQuest takes              |
| `label`              | string   | no       | up to 48 characters; defaults to `id`                                                     |
| `about`              | string   | no       | up to 300 characters: what it brings                                                      |
| `by`                 | string   | no       | the registering addon's folder name; defaults to the `caller` name, else `id`             |
| `addon`              | string   | no       | the addon whose features it uses: while that addon is not enabled the state is `"absent"` |
| `isEnabledByDefault` | boolean  | no       | `false`: off until the player switches it on                                              |
| `detect`             | function | no       | `() -> truthy` when it can work now; asked often, keep it cheap                           |
| `getStatus`          | function | no       | `() -> string` up to 200 characters, shown in its row                                     |

Registering under the id of one of OneMoreQuest's built-ins (your own folder name, when OneMoreQuest has a built-in for
your addon) takes that id; the built-in stands aside while yours is `"active"`.

Refusals (`false, reason`): not a table; no `id`; id taken; `by = "OneMoreQuest"`; no providers; a provider not a
table; a required function or value missing; a `translation` or `voice` in a language other than `"en"` or `"cs"`.
Unknown kinds are left out and the rest taken (`true, note`).

### States (`GetIntegrationState(id).state`)

`"active"` in use; `"off"` switched off by the player or `isEnabledByDefault = false`; `"waiting"` `detect` answers
no; `"absent"` its `addon` is not enabled and `detect` does not find it; `"stopped"` five errors this session (the
player switches it on again); `"replaced"` an integration under the same id is in play instead; `"refused"` not taken
(`problem` says why).

## The kinds

Every function is called guarded: an error is reported with your id, counts against you, and the next provider is
asked. Answers are type-checked; anything else counts as no answer. Booleans: anything but `nil` and `false` is true.

| Kind             | Policy                                        | Required                                                                                                                                                                                                  | Optional                                                                                                                                                                               |
| ---------------- | --------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `prices`         | chain (the player's order; first number wins) | `getPrice(itemId) -> copper or nil`                                                                                                                                                                       |                                                                                                                                                                                        |
| `lootRates`      | chain                                         | `getMobLoot(npcId, npcName) -> { drops = { [itemId] = { chance = 0..1, isQuestOnly } }, kills, source } or nil`                                                                                           |                                                                                                                                                                                        |
| `waypoints`      | pick (one in use)                             | `set(uiMapId, x, y, title) -> handle`, `clear(handle)`                                                                                                                                                    | `menuLabel` string                                                                                                                                                                     |
| `translation`    | chain                                         | `language` (`"en"` or `"cs"`), `isOn()`, `getTitle(questId, english, isInLog)`                                                                                                                            | `getObjective(questId, text, fulfilled, required, kind, objectiveCount)`, `getObjectives(questId, english)`, `getDescription(questId, english)`, `start(onChange)`, `getSettingsKey()` |
| `voice`          | chain                                         | `isOn()`, `hasRecording(questId)`, `getState(questId) -> "idle"\|"playing"\|"paused"\|"queued"[, place]`, `play(questId)`, `queue(questId)`, `stop(questId)`; `language` when given without `translation` | `start(onChange)`                                                                                                                                                                      |
| `nameplates`     | chain (first plate answered wins)             | `getPlate(unit, nameplate) -> { frame, bar, name, left, right, under } or nil`                                                                                                                            | `start(redraw)`                                                                                                                                                                        |
| `tracker`        | merge (all drawn)                             | `getSections() -> list of sections`                                                                                                                                                                       | `start(onChange)`, `onClick(sectionId, lineId, mouseButton)`                                                                                                                           |
| `trackerButtons` | merge                                         | `place(slots)`                                                                                                                                                                                            | `width` 8 to 48 (default 16), `wants(row) -> boolean`                                                                                                                                  |
| `history`        | merge                                         | `getCompletions() -> list of records`                                                                                                                                                                     | `getLevelUps() -> { { level, at } }`                                                                                                                                                   |
| `announce`       | notify                                        | `announces(kind) -> boolean` for `"objective"` or `"ready"`                                                                                                                                               |                                                                                                                                                                                        |
| `moments`        | notify                                        |                                                                                                                                                                                                           | `placesMap() -> boolean`, `onDockChanged(isDocked)`, `onLoginSettled()`                                                                                                                |

Other kinds (`questData`, `mapView`, `partySync`) are not open to other addons.

### Limits and shapes

- **translation** answers: title up to 200 characters, objective 400, objectives 4,000, description 8,000. Cached
  until `onChange` is called or `getSettingsKey()` answers differently.
- **nameplates**: `frame` must be a frame addons may use (not forbidden); `bar`, `name`, `left`, `right`, `under` must be
  regions, else ignored. `under` (a cast bar): while it is shown, lines under the bar start under it; its OnShow and
  OnHide are hooked once to draw that plate again. Never measured: only anchored to. Asked when a plate gets its unit, the next frame, and when
  quests, target, mouse-over, raid marks or settings change. Call `redraw()` when your plates are rebuilt.
- **tracker** sections: at most 8, each `{ id (string or number), title (required, up to 60), lines }`; at most 20
  lines, each `{ text (required, up to 120), have, need (whole numbers 0 to 1,000,000; need < 1 means no count),
  itemId, icon (file id or path up to 200), id (string up to 64, or number; makes the line clickable), isDone }`.
  `getSections` is asked once and again only after `onChange()` (or `OMQ.NotifyChanged()`), or when integrations
  change. `start(onChange)` is called once, when your integration comes into play (before the first drawing that
  asks `getSections`); `onChange` takes no arguments and may be called any time. `onClick(sectionId, lineId,
  mouseButton)` gets back your own `id` values as you gave them (a section without an `id` is known by its
  `title`); `lineId` is nil for a right click on the heading; `mouseButton` is `"LeftButton"` or `"RightButton"`.
  A line without `need` shows no count; `isDone` is worked out (`have >= need`) unless you set it `true` yourself.
  `itemId` shows the item's icon before the text (when no `icon` is given) and its tooltip on a hover.
- **trackerButtons**: `wants(row)` gets `{ kind = "quest", questId }` (a quest's title row; its objectives get
  none) or `{ kind = "line", integration, section, line }` (a line of a `tracker` integration's) and is asked on
  every drawing (often). `place(slots)` is called a frame after the slots changed and after a fight; each slot
  `{ kind, questId | integration, section, line, frame, x, y, width, height, scale }`, `kind` as its row's.
  `slot.frame` is a frame of exactly your slot's size (`width` wide, the row's height), on the row after its text
  and before OneMoreQuest's own marks. Plain UI: parent it to `slot.frame` or anchor it there (`SetAllPoints` or
  `CENTER`), re-anchor on each call (rows are reused for other quests), hide what no slot is given for. Protected
  button: child of `UIParent`, then `SetScale(slot.scale)`, `SetSize(slot.width, slot.height)`, `SetPoint("TOPLEFT",
  UIParent, "BOTTOMLEFT", slot.x, slot.y)`, outside combat only. Switched off by the player, OneMoreQuest calls
  `place({})` once: take your things away. Optional `move(slots)`: same slot shape with live coordinates, only
  for changed positions while dragging outside combat, capped at 30 Hz. Update existing placements only; regular
  `place` remains authoritative after release.
- **history** records: `{ questId (required, whole number > 0), turnedInAt, acceptedAt, playerLevel, acceptedLevel,
  duration, experience, money }`; times, experience and money whole numbers from 0, levels 0 to 100; at most 20,000.
- **lootRates**: each creature's answer is kept until the integrations change or you call `NotifyChanged()`.

## Common mistakes

| Mistake                                                        | Effect                                           | Instead                                          |
| -------------------------------------------------------------- | ------------------------------------------------ | ------------------------------------------------ |
| `OMQ:GetQuest(id)`                                             | error at your line                               | `OMQ.GetQuest(id)`                               |
| `OMQ.On("FOCUS_CHANGED", function(event, questId) ...)`        | `event` holds the quest id                       | `function(questId)`                              |
| Calling `OneMoreQuestAPI` as your file loads                   | nil when you load before OneMoreQuest            | the waiting list                                 |
| `if GetItemInfo then`                                          | never runs on Forever                            | `C_Item.GetItemInfo`                             |
| Changing your provider table after registering                 | ignored                                          | `OMQ.NotifyChanged()` or `onChange()`            |
| Building tables or scanning in `getPrice`, `wants`, `getPlate` | stutter                                          | precompute; answer from a table                  |
| `"\|cff00ff00Ready\|r"` in a tracker line                      | shown literally                                  | plain text; OneMoreQuest colours                 |
| A `SecureActionButtonTemplate` parented to `slot.frame`        | the tracker becomes protected; errors in a fight | parent to `UIParent`, place by `slot.x`/`slot.y` |
| `language = "de"`                                              | refused                                          | only `"en"` and `"cs"`                           |
| Calling `onChange()` on a timer                                | needless redraws                                 | call it when your data changed                   |

## Checking the result

1. `luacheck` or your linter: no globals but your saved variables, `OneMoreQuestPending` and your named frames.
2. In the game, after `/reload`: no message from OneMoreQuest in chat about your integration (a refusal is said
   there once).
3. `/run local s=OneMoreQuestAPI.GetInterface(1).GetIntegrationState("MyAddon") print(s and s.state, s and s.problem)`
   prints `active nil`.
4. `/omq settings`, Integrations: your row shows your `label`, `about` and a green state. Switch it off: your things
   leave (tracker lines, buttons, plates); on: they return.
5. Exercise what you give (see "Testing it" in [`API.md`](API.md)), then check `GetIntegrationState(id).errors` is 0.
6. Disable OneMoreQuest and `/reload`: your addon loads and works without errors.

A complete working addon to start from: [`tools/examples/OneMoreQuest_Example`](../tools/examples/OneMoreQuest_Example)
(a `prices` provider and a `FOCUS_CHANGED` listener). OneMoreQuest's own integrations, one file each, are real
examples of every kind: [`addons/OneMoreQuest/Integrations`](../addons/OneMoreQuest/Integrations).
