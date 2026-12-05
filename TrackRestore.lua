-- TrackRestore - puts your minimap tracking back after you die.
--
-- Dying clears the tracking types that come from a spell: Find Herbs, Find
-- Minerals, Track Beasts and so on. The NPC trackers (Flight Master, Innkeeper,
-- Repair, Mailbox...) are left alone, and that difference is also how we tell
-- the two groups apart: C_Minimap.GetTrackingInfo returns a spellID for the
-- first group and nil for the second. So "has a spellID" is the whole filter.
-- There is no list of spells to keep up to date, and anything a future
-- character can track is covered automatically.
--
-- The addon never decides what you ought to be tracking. It remembers what you
-- had switched on while you were alive, and switches exactly that back on when
-- you get up. Turn Find Minerals off and it stays off.
--
-- Forever only. A Classic client has no C_Minimap table and no spellID field in
-- the tracking info, so it would need the spell names from GetSpellInfo(2383)
-- (Find Herbs), 2580 (Find Minerals) and 1494 (Track Beasts) instead.

local VERSION = C_AddOns and C_AddOns.GetAddOnMetadata
    and C_AddOns.GetAddOnMetadata("TrackRestore", "Version")
    or (GetAddOnMetadata and GetAddOnMetadata("TrackRestore", "Version")) or "?"
local SETTLE = 1            -- seconds to wait before believing a tracking change
local TRIES  = { 0.5, 2, 5 }  -- when to re-apply, after coming back alive

-- SavedVariablesPerCharacter. Not guaranteed to exist while this file is being
-- read, so every use starts by making sure it is there.
local function DB()
    TrackRestoreDB = TrackRestoreDB or {}
    return TrackRestoreDB
end

-- /tkr debug turns this on and off; it is saved per character.
local function Debug(...)
    if TrackRestoreDB and TrackRestoreDB.debug then
        print("|cff00ff88TrackRestore|r", ...)
    end
end

-- Every tracking type that comes from a spell, keyed by spell ID.
-- Keyed by spell rather than by index because the indexes shift when a
-- profession is learned or dropped, and the memory has to outlive that.
local function SpellTracking()
    local found = {}
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(index)
        if info and info.spellID then
            found[info.spellID] = { index = index, active = info.active, name = info.name }
        end
    end
    return found
end

-- Between dying and the last restore attempt the memory is frozen. Nothing
-- that happens to tracking in that window is something the player chose, and
-- the clear does not always land while the player still counts as dead: when
-- another player resurrects you on the spot, it can arrive just after you are
-- back on your feet. Recording it then would overwrite the memory with
-- "nothing" a moment before the restore went looking for it.
local recovering = false

-- Record what is switched on - but only while alive and not recovering. Dying
-- clears tracking and fires the very same event, so recording at that moment
-- would wipe the memory we are about to need. The short delay exists because
-- the clear can arrive a moment before the player counts as dead.
local pending
local function Remember()
    pending = nil
    if UnitIsDeadOrGhost("player") then
        recovering = true               -- also covers logging in as a corpse
        Debug("tracking changed while dead - ignored")
        return
    end
    if recovering then
        Debug("tracking changed while getting up - ignored")
        return
    end
    local on = {}
    for spellID, tracking in pairs(SpellTracking()) do
        if tracking.active then on[#on + 1] = spellID end
    end
    table.sort(on)                      -- so the saved file is stable between logins
    DB().tracking = on
    Debug("remembered:", #on > 0 and table.concat(on, ", ") or "nothing")
end

local function RememberSoon()
    if pending then return end          -- several changes at once get one record
    pending = true
    C_Timer.After(SETTLE, Remember)
end

-- Switch back on whatever was remembered. Nothing is ever switched off: leaving
-- something on that the player turned on by hand is the lesser annoyance.
local function Restore()
    local wanted = DB().tracking
    if not wanted or #wanted == 0 then return end
    local available = SpellTracking()
    for _, spellID in ipairs(wanted) do
        local tracking = available[spellID]
        if tracking and not tracking.active then
            C_Minimap.SetTracking(tracking.index, true)
            Debug("switched", tracking.name, "back on")
        end
    end
end

-- Several attempts because the tracking list is not always populated, or not
-- yet cleared, the instant the player is back on their feet. The last attempt
-- that finds the player alive ends the recovery, and from then on changes are
-- the player's own again. PLAYER_ALIVE also fires when you release, while you
-- are still a ghost, so every attempt re-checks.
local attempt = 0
local function RestoreSoon(event)
    attempt = attempt + 1
    local mine = attempt
    Debug(event, "- restoring in", table.concat(TRIES, "s, ") .. "s")
    for i, delay in ipairs(TRIES) do
        C_Timer.After(delay, function()
            if UnitIsDeadOrGhost("player") then return end
            Restore()
            if i == #TRIES and mine == attempt and recovering then
                recovering = false
                Debug("back on your feet - remembering changes again")
                RememberSoon()
            end
        end)
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
frame:RegisterEvent("PLAYER_DEAD")             -- freeze the memory
frame:RegisterEvent("PLAYER_UNGHOST")          -- resurrected after releasing
frame:RegisterEvent("PLAYER_ALIVE")            -- resurrected on the spot, or released
frame:RegisterEvent("RESURRECT_REQUEST")       -- someone is casting a resurrection
frame:RegisterEvent("PLAYER_ENTERING_WORLD")   -- a loading screen can clear it too

frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_DEAD" or event == "RESURRECT_REQUEST" then
        recovering = true
        Debug(event, "- memory frozen")
        return
    end
    if event == "PLAYER_LOGIN" then
        if UnitIsDeadOrGhost("player") then recovering = true end
        RememberSoon()
        return
    end
    if event == "MINIMAP_UPDATE_TRACKING" then
        -- While getting up, a change to tracking is the game clearing it,
        -- so put it back instead of remembering it.
        -- This also ends the recovery if no "alive" event ever arrived.
        if recovering and not UnitIsDeadOrGhost("player") then
            RestoreSoon(event)
        else
            RememberSoon()
        end
        return
    end
    RestoreSoon(event)
end)

SLASH_TRACKRESTORE1 = "/trackrestore"
SLASH_TRACKRESTORE2 = "/tkr"
SlashCmdList.TRACKRESTORE = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")

    if msg == "now" then
        Restore()
        print("|cff00ff88TrackRestore|r restored what was remembered.")
        return
    end

    if msg == "debug" then
        DB().debug = not DB().debug or nil
        print("|cff00ff88TrackRestore|r debug messages " .. (DB().debug and "on" or "off") .. ".")
        return
    end

    if msg == "forget" then
        DB().tracking = nil
        print("|cff00ff88TrackRestore|r forgot what was remembered.")
        return
    end

    print("|cff00ff88TrackRestore|r " .. VERSION .. " - tracking types that come from a spell:")
    local any = false
    for spellID, tracking in pairs(SpellTracking()) do
        any = true
        print(("   %s (%d) %s"):format(tracking.name, spellID,
              tracking.active and "|cff00ff00on|r" or "|cff888888off|r"))
    end
    if not any then
        print("   none - this character has no tracking spells")
    end

    local wanted = DB().tracking
    print(("   remembered: %s"):format(
          wanted and #wanted > 0 and table.concat(wanted, ", ") or "nothing"))
    print("   /tkr now = restore straight away, /tkr forget = clear the memory,")
    print("   /tkr debug = show what it does as it happens")
end
