# Computer menu

The home screen is one console: a Cycles render of the Inset model seen straight on, its light and its shadows, in front of a rendered room of server racks. Four live screens are laid over it: Party (left), the main monitor, Friends (right) and the deck selector (below). (Earlier computers, with floppies and side panels, are in git history.)

## How it is put together

`scripts/app/ComputerWorld.gd` builds one 3D world in the model's own coordinates:

| Part | Source |
| --- | --- |
| Cabinet, room, glow | `assets/astra/cabinet.png` on a plane far behind everything (`AstraCabinet.gdshader`). Past its edges the room continues from the photograph's own edge pixels. |
| Room | `room.png`, wider than the console so ultrawide windows are filled. |
| Screens | Four tubes in `screens.glb`. The main one uses `AstraGlass.gdshader`: transparent display pixels show the glow and rings, opaque ones (startup, settings, table) replace them. The others use `ConsoleGlass.gdshader`; the deck tube adds the haze over the cards. |
| PLAY, party lights, charge bar, keys | `play.png`, `lamp1..4.png`, `heart.png`, `keys_*.png` + `legends_*.png`, `signal.png` (friends light bar): each light rendered alone and added to the cabinet, which is rendered with them off. Pressing a key shrinks it into its surround. `CabinetKey.gd` holds the hit areas and lettering. |
| Meters | The mana needle and the deck waveform are drawn live over the photographed housings. |

**The camera never moves.** The photograph is only correct from the render camera, so `set_view(rect)` changes just the lens (an off-center frustum), showing `rect`, in photograph pixels, across the window. Everything stays registered at every zoom level. `ComputerMenu.computer_rect()` places the computer in the window; `glass_view()` is the window-shaped rectangle on the glass that a full zoom ends on. The glass is curved, so the picture straightens from the tube's surface to exact window pixels during the zoom (`projection_blend`, `clean_view`).

`screen_point(uv)` / `screen_uv(point)` are a polynomial fit of the glass surface, used for mouse input on the console.

## Controls

- **PLAY:** start, and ready-up online. Dragging off cancels. Enter does the same. It is dim while it cannot be pressed.
- **EDIT:** opens the selected deck in the editor. **ALL / CUSTOM / PRECONS** filter, the arrows browse.
- **HOST, JOIN, MANAGE FRIENDS / SIGN IN:** online lobby and friends. JOIN and SIGN IN move the view closer to their monitor; Escape steps back.
- **Your own seat in Party** opens Settings. Other seats add, remove or (right-click) configure bots.
- **Small switch left of the mana meter:** deck-art colors on or off, remembered in `user://menu-appearance.cfg`.
- **Knobs and the other switches** are decorative.
- **Mana meter:** average mana value, 1 to 5. **Waveform:** the mana curve. **Friends light bar:** one segment per online friend, up to eight. **Party lights:** one per seated player.
- **Light switch** is in the deck editor and affects only the editor. Home is always dark.

## Main monitor

`DeckConsole.gd`, `MatchBootLog.gd` and `FormatLog.gd` draw in a 768x768 design space, close to the tube's real shape, with text inside `SAFE_RECT`. Dark plum text (`INK`, `DIM`, `EDGE`) sits on the glow; `PANEL` gold marks highlights, and `ALERT` is gold on a plum plate. The lettering is `PixelFont.gd`. There are no CRT effects. `StartupScreen.gd` uses the same style, in a column that fits the tube.

Pictures as wide as the window are cropped at the sides on the tube and widen during the zoom (`fitted` in `AstraGlass.gdshader`), so nothing is squashed.

## Deck colors

`ArtPalette.gd` reads the illustration part of the selected card and picks two colors that are really in it: the main monitor and PLAY take the first, everything else the second. Dull art uses its own grays and browns. `ConsoleTheme.gdshaderinc` recolors the rendered light in place, so the metal follows. The change waits until browsing stops, then spreads along the rings. The last colors are saved for the next startup screen.

## Deck selector and editor

Decks appear as whole, rounded commander cards framed in the deck's color. Click a neighbor, drag, swipe, scroll, or use Left/Right. Libraries of four or more decks wrap around; smaller ones stop at their ends. Right-click a deck and choose **Pick color from card…** or **Custom color…** to change its frame.

EDIT scrolls the console away while the selected card travels to its place in the row of covers at the top (`ComputerMenu._carry_card`); returning reverses it. The editor always opens on the deck selected at home.

## PLAY charge

`ComputerWorld.set_surge` starts it. The other decks fade, the chosen card stays still, and every screen, key and light outside the main computer dims steadily while the bar fills with the real loading. It adds no waiting. Returning home or a failed launch brings the lights back.

## Boot log and table reveal

As the charge starts, MatchBootLog.gd prints an uppercase FORGECHECK boot log: the actual deck name, commander, verified Main+Commander card total, rules engine, player seats/names and library shuffle. Characters and dots appear first; OK lands a short beat later. Metadata lines use the already validated disk. Rules completion follows the real match-service ready signal. Seating uses authoritative snapshot names. Forge prepares/shuffles the libraries before its initial player/hand choice, so the last OK waits for a connected, populated snapshot with an available startup interaction rather than an empty or locked socket snapshot. That choice remains for the player after the transition. If Forge instead pauses during preparation for a required warning or other modal response, the final row becomes AWAITING PLAYER INPUT and opens that interaction without claiming the shuffle has finished. Paused games use CONNECTING LIVE ENGINE / RESTORING TABLE instead of claiming to start or reshuffle the existing game.

TerminalMeter.gd draws the same 50-segment phosphor blocks for deck-check and boot progress. Estimates ease within the active stage and cannot reach 100% until all readiness gates complete. A blinking block cursor follows BOOTING COMMANDER. At completion, a restrained amber screen flash and READY. ENTERING TABLE... hold for 0.65 seconds at 100% before the table reveal. A table connection that cannot become ready shows an error instead of completing on a timer.

The lens then stays at its home framing while a 1.1-second phosphor scan materializes the actual live table in small tiles, resolving coarse pixels into full detail. The completed picture settles for 0.18 seconds, then the existing zoom begins. The same game scene and viewport texture carry through all stages. App integration asserts real readiness, boot completion/payoff and stationary-camera materialization before zoom; `app-match-boot-rules.png`, `app-match-boot-ready.png`, `app-session-boot-log-1280.png` and `app-board-materializing.png` capture these stages.

The preview masks opening-hand, starting-player and decision overlays so the board/grid is what materializes. Main's transition_preview changes rendering opacity only; it preserves the actual modal visibility flags, callbacks, opening-hand state and engine decisions. The overlays are restored only after the game is reparented to the full-window scene. The battlefield hand itself is withheld during startup and mulligans, including View Battlefield and pending London bottom-card choices. OpeningHand.hand_confirmed releases it only after Forge accepts the final hand; reconnecting to an established game bypasses that opening gate. Masking runs on scene readiness, snapshots and pre-draw so asynchronous prompts cannot cover the cinematic. Toast fades continue independently and expired messages are not revived. Native/headless integration verifies masked prompts during materialization, restored prompts after zoom, and the normal opening-hand flow.

The full game uses the same game scene and live adapter as before. During the zoom its input is blocked. After the zoom it is reparented out of the temporary render viewport and receives normal full-window input. Its existing starting-player/opening-hand prompts remain authoritative. No game state is restarted by the visual transition.

## Updating the model

The source (`AstraComputerModel/Inset/Terminal-76-Inset.blend`) is not part of the repository. In Blender, `tools/console-parts.py` adds the EDIT key and friends light bar if a model lacks them, `tools/render-computer.py` renders the layers and `tools/pack-computer.py` packs them and prints the rectangles for `AstraCabinet.gdshader`. A new render must keep the camera, or the pose, frame and lens constants in `ComputerWorld.gd` and the shaders must change with it.

## Checks

- `node client-godot/tools/drive-check.mjs`: screen registration, the launch and the return home.
- `node client-godot/tools/zoom-check.mjs`: pixel-exact handoff at 16:10, 16:9 and ultrawide, and glass hit testing.
- `node client-godot/tools/app-check.mjs --render --menu-preview` (or `--editor-preview`, or neither for the whole flow).
