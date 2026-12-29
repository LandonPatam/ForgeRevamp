# Computer menu

The home screen is the Astra workstation: one Cycles render of the computer, its two side monitors, their light and their shadows, with live parts laid over it. (Earlier versions, an angled red Astra and a procedural computer, are in git history.)

## How it is put together

`scripts/app/ComputerWorld.gd` builds one 3D world in the model's own coordinates. Positions on the photograph are given in its logical 2560x1440 pixels; the files are twice that size.

| Part | Source |
| --- | --- |
| Cabinet and room | `assets/astra/cabinet.png`, unlit by the screens and lamps, on a plane far behind everything (`AstraCabinet.gdshader`). Past its edges the room continues from its own edge pixels. |
| Screen light | `spill.png`: R = main, G = Party, B = Friends. `AstraLight.gdshaderinc` tints and adds it (`main_tint`, `party_tint`, `friends_tint`, `levels`). |
| Lamps | `lamp1..6.png` and `play.png`, additive plates with their own level each. |
| Main glass | `MainDisplay` in `workstation.glb` (`AstraGlass.gdshader`). Transparent display pixels show the lit glass; opaque ones (table, settings) replace it. |
| Dials, meter needle | Live meshes in the same file (`AstraDial.gdshader`). |
| Keys | PLAY, HOST, JOIN, MANAGE and INVITE are in the photograph. The cabinet shader presses, lights and dims them (`KEYS`, `move_key`), and blanks an engraving when `CabinetKey.gd` letters another caption (STOP, LEAVE, SIGN IN, CLOSE, COPIED). |
| Side pictures | Ordinary controls (`HomeTerminal.gd`) in a `SideGlass.gd` group, which bends them to the tube, adds scan lines and bloom, and follows the lens. |
| Floppy | `AstraDisk.gdshader`; anything past the slot is discarded, because the cabinet in front of it is a photograph. |

The passes add up in display-encoded values, and the Compatibility renderer writes unshaded colors out unchanged. Do not add color hints or conversions to them.

**The camera never moves.** The photograph is only correct from the render camera, so `set_view(rect)` changes just the lens (an off-center frustum), showing `rect`, in photograph pixels, across the window. `ComputerMenu.computer_rect()` places the hardware in the window, `photo_rect()` converts any part of the photograph to window coordinates, and `glass_view()` is the window-shaped rectangle on the main glass that a full zoom ends on. The picture straightens from the tube's surface to exact window pixels during the zoom (`projection_blend`, `clean_view`).

`screen_point(uv)` / `screen_uv(point)` are a polynomial fit of the main glass, used for mouse input on the console.

## Controls and lights

- **PLAY** starts the selected deck, or readies up online. It presses in, springs back on release, and dragging off cancels. Enter does the same. Its lettering is dark while the deck cannot be played.
- **HOST / JOIN** run the party; HOST becomes STOP while hosting. JOIN swaps the seats for an address field on the glass.
- **MANAGE** (SIGN IN when signed out) opens the friends menu, which comes forward off the glass, above the keys. **INVITE** copies the hosted party's address, and is dark without one. Friends online are invited from their own row.
- **SETTINGS** is in the header beside Deck Editor.
- **The dials and toggles have no function yet**, on purpose; their controls are still to be decided.
- **Six orange lamps:** fill with launch progress, run down during FORMAT, and show how much of an online table is ready. Otherwise all on.
- **Drive lamp and meter:** the drive's pilot blinks with activity (amber for FORMAT) and the needle jumps with it. The red lamp under the meter answers PLAY and online ready changes.
- **Light switch** is in the deck editor and affects only the editor. Home is always dark.

A parked game's session disk stands on the desk under the Friends monitor, with End Game beside it.

## Screen

`DeckConsole.gd`, `MatchBootLog.gd` and `FormatLog.gd` draw in a 768x768 design space, close to the tube's real shape, with text inside `SAFE_RECT`. The console shows the deck and commander, colors and average mana value, a bar mana curve, legality, the card count and the FIND> bar. Pale teal (`INK`, `DIM`) and a light `SCRIM` keep the lit glass visible behind them. The side monitors use violet.

## Carousel

Decks appear as sideways colored floppy disks, with a metal shutter on the left and the exact-printing deck image on an inset paper label on the right. The selected floppy is larger, raised, gently bobbing and rocking beneath the computer; neighbors sit lower and smaller with angled faces and shadows. Click a neighbor, drag horizontally, swipe on a trackpad, scroll the mouse wheel, or use Left/Right. Selection flows smoothly between disks. Libraries of four or more decks wrap around; smaller libraries stop at their ends.

Switching between Home and Deck Editor keeps the common visible disks in place as the room scrolls. Wrapped edge disks slide and fade away when entering the finite editor; newly visible home slots fade back in on return. The blank + disk follows the same transition. These temporary edge images share the existing floppy textures and are removed when the animation ends.

Right-click a floppy and choose **Pick color from card…** or **Custom color…** to open the color picker beside its card image. Hover the card to preview an exact source-image shade and hex code, click to select it, then **Apply color** to save. Closing without applying preserves the floppy's previous color. Sampling ignores the room lighting and the floppy's surface shading.

Floppy shells use a fixed retro '80s palette: golden yellow, orange, coral, pink, lavender, cobalt, teal and mint. A stable hash of the deck ID chooses the default color, so artwork loading or changing the cover never recolors the plastic. The same shell color transfers to the physical disk during insertion/ejection. Deck-editor color customization is deferred.

## Boot log and table reveal

When the floppy reaches the drive opening and starts sliding in, MatchBootLog.gd prints an uppercase FORGECHECK boot log: the actual disk name, commander, verified Main+Commander card total, rules engine, player seats/names and library shuffle. Characters and dots appear first; OK lands a short beat later. Metadata lines use the already validated disk. Rules completion follows the real match-service ready signal. Seating uses authoritative snapshot names. Forge prepares/shuffles the libraries before its initial player/hand choice, so the last OK waits for a connected, populated snapshot with an available startup interaction rather than an empty or locked socket snapshot. That choice remains for the player after the transition. If Forge instead pauses during preparation for a required warning or other modal response, the final row becomes AWAITING PLAYER INPUT and opens that interaction without claiming the shuffle has finished. Session disks use CONNECTING LIVE ENGINE / RESTORING TABLE instead of claiming to start or reshuffle the existing game.

TerminalMeter.gd draws the same 50-segment phosphor blocks for deck-check and boot progress. Estimates ease within the active stage and cannot reach 100% until all readiness gates complete. Each printed chunk and OK pulses the physical drive LED; idle waiting no longer produces unrelated continuous drive activity. A blinking block cursor follows BOOTING COMMANDER. At completion, a restrained teal screen flash and READY. ENTERING TABLE... hold for 0.65 seconds at 100% before the table reveal. The selected-deck console remains on screen while the floppy approaches; the intermediate START COMMAND ACCEPTED / INSERTING DECK screen is removed. A ComputerWorld.disk_entering signal starts the log at drive contact for both new and resumed games. Image preparation and its cancel/retry flow still occur before insertion. A table connection that cannot become ready shows an error instead of completing on a timer.

The lens then stays at its home framing while a 1.1-second phosphor scan materializes the actual live table in small tiles, resolving coarse pixels into full detail. The completed picture settles for 0.18 seconds, then the existing zoom begins. The same game scene and viewport texture carry through all stages. App integration asserts real readiness, boot completion/payoff and stationary-camera materialization before zoom; `app-match-boot-rules.png`, `app-match-boot-ready.png`, `app-session-boot-log-1280.png` and `app-board-materializing.png` capture these stages.

The preview masks opening-hand, starting-player and decision overlays so the board/grid is what materializes. Main's transition_preview changes rendering opacity only; it preserves the actual modal visibility flags, callbacks, opening-hand state and engine decisions. The overlays are restored only after the game is reparented to the full-window scene. The battlefield hand itself is withheld during startup and mulligans, including View Battlefield and pending London bottom-card choices. OpeningHand.hand_confirmed releases it only after Forge accepts the final hand; reconnecting to an established game bypasses that opening gate. Masking runs on scene readiness, snapshots and pre-draw so asynchronous prompts cannot cover the cinematic. Toast fades continue independently and expired messages are not revived. Native/headless integration verifies masked prompts during materialization, restored prompts after zoom, and the normal opening-hand flow.

The full game uses the same game scene and live adapter as before. During the zoom its input is blocked. After the zoom it is reparented out of the temporary render viewport and receives normal full-window input. Its existing starting-player/opening-hand prompts remain authoritative. No game state is restarted by the visual transition.

## Updating the model

The source (`AstraComputerModel/Workstation/`: Blender file, passes, full GLB and demo) is not part of the repository. A new render must keep the camera in `CAMERA_POSE`, the 16:9 frame and 66 mm lens, or those constants, `KEYS`, the glass rectangles, the lamp centers and the drive constants must change with it. The PNGs need mipmaps on and 3D recompression off in their import settings.

## Checks

- `node client-godot/tools/drive-check.mjs`: dial/slot registration, insertion, ejection and landing.
- `node client-godot/tools/zoom-check.mjs`: pixel-exact handoff at 16:10, 16:9 and ultrawide, and glass hit testing.
- `node client-godot/tools/app-check.mjs --render --menu-preview` (or `--editor-preview`, or neither for the whole flow).
