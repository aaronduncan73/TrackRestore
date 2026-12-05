# TrackRestore

Puts your minimap tracking back after you die, on WoW Forever.

Dying clears the tracking types that come from a spell — Find Herbs, Find Minerals, Track Beasts
and the like. The NPC trackers (Flight Master, Innkeeper, Repair, Mailbox …) survive. TrackRestore
remembers what you had switched on while you were alive and switches exactly that back on when you
get up.

It never decides what you ought to be tracking. If you turn Find Minerals off, it stays off; the
addon only ever restores your own last choice, and it never switches anything off.

## How it tells the two groups apart

`C_Minimap.GetTrackingInfo` returns a `spellID` for the spell-driven trackers and `nil` for the NPC
and point-of-interest ones. That single field is the whole filter, so there is no list of spell IDs
to maintain and any tracking spell a future character learns is covered automatically.

The memory is keyed by spell ID rather than by list position, because the positions shift when a
profession is learned or dropped.

## Commands

| Command | What it does |
|---|---|
| `/tkr` or `/trackrestore` | lists this character's tracking spells, which are on, and what is remembered |
| `/tkr now` | restore immediately |
| `/tkr forget` | clear the memory |
| `/tkr debug` | toggle chat messages for every remember, freeze and restore (saved per character) |

## Notes

- Settings are per character (`TrackRestoreDB`, `SavedVariablesPerCharacter`).
- Recording is delayed a second and skipped while dead, because dying clears tracking and fires the
  same event the addon listens to — recording at that moment would wipe the memory it is about to
  need.
- The memory is frozen from the moment you die (or someone starts resurrecting you) until the last
  restore attempt. When another player resurrects you on the spot, the game can clear tracking just
  *after* you are alive again; without the freeze that clear was recorded as your choice and the
  restore found nothing to put back. A tracking change during that window is answered with another
  restore instead.
- Restoring is attempted at 0.5, 2 and 5 seconds after you are alive again, because the tracking
  list is not always populated the instant you get up.
- Tracking is also restored after a loading screen, which can clear it too.

## Other clients

Forever only (`## Interface: 16001`). A Classic client has no `C_Minimap` table and no `spellID`
field in the tracking info, so it would need the localised spell names from `GetSpellInfo(2383)`
(Find Herbs), `2580` (Find Minerals) and `1494` (Track Beasts) instead.
