# Save Disks

Experimental support for online Commander games with two to four humans, one commander
per seat, no bots and no eliminated players. Use matching builds. Try a short game first.
The feature can miss card effects even when verification succeeds.

## Save a game

1. During the active player's main phase, finish any draws, decisions and payments.
   Wait for an empty stack and priority to return to that player. Everyone must be connected.
2. The host clicks **Save & pause** in the right rail and confirms. This pauses the
   table while another Java engine loads and checks the position. Keep ForgeUI open.
3. Wait for **Save Disk written**. The host can choose **Exit to menu** to release the
   running game or **Keep playing** to continue. Everyone can close ForgeUI after the
   host returns the group to the lobby. A failed check leaves the original game running.

Each group has one manual save on the host computer. Only another successful manual
save for that group replaces it. No server is required.

## Autosave and crash recovery

Before hosting, open Settings. **Host autosave** defaults to **Every turn** and
**Keep 3**. Choose Off, Every turn, Full rotation (one turn per seated player), or
Every 5 turns. Keep 1, 3 or 5 verified recovery points. Press **Save & Return**.
Changes apply to the next match. Switching autosave off preserves existing saves.

The host tries at the first safe main-phase priority stop, then at the configured
turn interval. A pending draw, decision, nonempty stack or unsupported effect defers
capture until a later safe opportunity. Play continues through verification. One
engine checks saves at a time. During fast turns only the latest waiting autosave
is kept. A manual save can wait for a check already in progress.

Hover **Save & pause** for the most recently verified automatic turn in this session.
If the host closes unexpectedly, reconnect as below. Only completed checks are
available. The latest turns might be missing. A failed verification leaves prior
files untouched. A successful autosave rotates older automatic files for the same
group, even across matches. Use a manual disk for a position you want to keep.

## Resume

1. Host another lobby on the same computer with no bots. Each friend joins from the same
   device and user profile, using the same host address and port. Join order can change.
2. Select legal decks as usual. Wait until the original group has joined before everyone
   presses **PLAY**. Otherwise a different group can start a new game.
3. The newest disk is selected first. The host can choose a previous automatic or
   manual save by turn, active player and UTC date, then click the floppy or
   **Resume game**. The disk supplies the original decks. **New game** uses today's selections.
4. Everyone presses **Ready to resume** on the restored table. Disconnecting while
   waiting clears that player's readiness. The game stays paused until all seats are ready.

A changed host address, lost local keys, additional players, or a different device can
prevent a match. A missing resume prompt means the host did not find this group's disk.
Joining clients keep random host-specific seat keys in `user://save-disk-keys.cfg`.
The host keeps private JSON files in `save-disks/` under the service data directory
(or `client-godot/artifacts/` during local development without a data directory).
These contain hands and library order. Keep them private and never import untrusted
files. Forge's puzzle loader can run scripted abilities. The existing lobby uses plain
WebSockets. Use a trusted private connection and keep the keys confidential.

## Verification and limits

The host writes a temporary file, restores it in a fresh JVM, compares the re-export
and commander records, and atomically replaces the group file only on success.
The lobby checks seat key fingerprints before assigning new tokens. Public snapshots
carry readiness and disk status only. The restored game skips opening choices.

Known unsupported state includes scheduled phase commands, delayed triggers, extra
turns and phases, monarch, initiative and day/night. The bridge refuses these when
detected. Matching exports cannot catch data omitted from both sides, such as some
turn history, temporary changes, control effects, token details and random outcomes.
Compatibility across engine upgrades is untested.

## Checks

After `./bridge/tools/test.ps1`, run these separately from the repository root.

* `node bridge/tools/save-disk-check.mjs` tests a turn 12 board across JVMs, including
  private zones, library order, attachment links, counters, commander tax and damage.
* `node bridge/tools/live-save-check.mjs` uses loopback test flags and a temporary
  checkpoint. It checks failed writes, stale sessions, wrong seats, rejoining, and
  turn progression through the real input loop.
* `node bridge/tools/online-check.mjs --save-disk` starts an isolated library, host
  and three seats, plays a land during autosave verification, saves manually, stops
  the match and rejoins in reverse order to restore the pre-land autosave.
  No router discovery is requested.
* Godot's smoke suite includes the floppy, verification lock and ready controls in
  `ReadyScreenChecks.gd`.
