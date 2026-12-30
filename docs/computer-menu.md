# Computer menu

The home computer is the Astra: one Cycles render of the cabinet seen straight on, its light and its shadows, with live parts laid over it. The deck carousel, disk insertion, boot log, table reveal, settings zoom, parked session disk and desk units work as before. (The earlier procedural Macintosh-style computer is in git history before this change.)

## How it is put together

`scripts/app/ComputerWorld.gd` builds one 3D world in the model's own coordinates:

| Part | Source |
| --- | --- |
| Cabinet, room, glow | `assets/astra/cabinet.png` on a plane far behind everything (`AstraCabinet.gdshader`). Past its edges the room continues from the photograph's own edge pixels. |
| Glass | `MenuSurface` in `assets/astra/controls.glb` (`AstraGlass.gdshader`). Transparent display pixels show a plain glow in the render's screen colors, without its line artwork; opaque ones (table, settings) replace it. |
| PLAY button, party lights | `play.png` and `lamp1..4.png`: each light rendered alone and added to the cabinet, which is rendered with them off. Pressing PLAY shrinks the key into its surround (`play_depth`). |
| Three knobs | `PowerDial`, `SelectDial`, `ActionDial` in the same file (`AstraDial.gdshader`). Hidden for now, so the photographed knobs show and do not turn; they still place the hit areas. |
| Drive | Part of the photograph. `AstraCabinet.gdshader` flickers its lamp with activity and turns it amber for FORMAT. |
| Floppy | `AstraDisk.gdshader`; anything past the back of the drive throat (`PLATE_Z`) is discarded, because the cabinet in front of it is a photograph. |

**The camera never moves.** The photograph is only correct from the render camera, so `set_view(rect)` changes just the lens (an off-center frustum), showing `rect`, in photograph pixels, across the window. Everything stays registered at every zoom level. `ComputerMenu.computer_rect()` places the computer in the window; `glass_view()` is the window-shaped rectangle on the glass that a full zoom ends on. The glass is curved, so the picture straightens from the tube's surface to exact window pixels during the zoom (`projection_blend`, `clean_view`).

`screen_point(uv)` / `screen_uv(point)` are a polynomial fit of the glass surface, used for mouse input on the console.

## Controls

- **Top knob:** screen brightness, two levels, saved in `user://menu-appearance.cfg`.
- **Lower left knob:** next deck; the wheel goes both ways. Left/Right keys do the same.
- **PLAY button:** start, and ready-up online. Dragging off cancels. Enter does the same. It is dim while it cannot be pressed, brighter under the mouse, and flares with the red lamp under the meter on online ready changes.
- **Lower right knob:** no function yet.
- Hovering a knob shows its name.
- **SETTINGS** is in the header beside Deck Editor.
- **Light switch** is in the deck editor and affects only the editor. Home is always dark.

## Screen

`DeckConsole.gd`, `MatchBootLog.gd` and `FormatLog.gd` draw in a 768x768 design space, close to the tube's real shape, with text inside `SAFE_RECT`. Dark plum text (`INK`, `DIM`, `EDGE`) sits directly on the sunset glow that `AstraGlass.gdshader` paints, a little below the render's brightness, under scan lines, darkened corners and a slow rolling band; `PANEL` gold marks highlights, and `ALERT` is gold on a plum plate. `StartupScreen.gd` uses the same palette.

## Carousel

Decks appear as sideways colored floppy disks, with a metal shutter on the left and the exact-printing deck image on an inset paper label on the right. The selected floppy is larger, raised, gently bobbing and rocking beneath the computer; neighbors sit lower and smaller with angled faces and shadows. Click a neighbor, drag horizontally, swipe on a trackpad, scroll the mouse wheel, or use Left/Right. Selection flows smoothly between disks. Libraries of four or more decks wrap around; smaller libraries stop at their ends.

Switching between Home and Deck Editor keeps the common visible disks in place as the room scrolls. Wrapped edge disks slide and fade away when entering the finite editor; newly visible home slots fade back in on return. The blank + disk follows the same transition. These temporary edge images share the existing floppy textures and are removed when the animation ends.

Right-click a floppy and choose **Pick color from card…** or **Custom color…** to open the color picker beside its card image. Hover the card to preview an exact source-image shade and hex code, click to select it, then **Apply color** to save. Closing without applying preserves the floppy's previous color. Sampling ignores the room lighting and the floppy's surface shading.

Floppy shells use a fixed retro '80s palette: golden yellow, orange, coral, pink, lavender, cobalt, teal and mint. A stable hash of the deck ID chooses the default color, so artwork loading or changing the cover never recolors the plastic. The same shell color transfers to the physical disk during insertion/ejection. Deck-editor color customization is deferred.

The face is a bake of the Astra disk model, not a drawing. `tools/render-floppy.py` renders it face-on in Blender as two layers: `floppy_base.png` (black shell and label) and `floppy_light.png` (the light a white shell and label return). `FloppyDisk.gdshader` adds base + light × color, so any shell color and card image keeps the baked shading. After a model change, run the script again and update the shader's `LABEL` rectangle if the artwork plane moved.

## Boot log and table reveal

When the floppy reaches the drive opening and starts sliding in, MatchBootLog.gd prints an uppercase FORGECHECK boot log: the actual disk name, commander, verified Main+Commander card total, rules engine, player seats/names and library shuffle. Characters and dots appear first; OK lands a short beat later. Metadata lines use the already validated disk. Rules completion follows the real match-service ready signal. Seating uses authoritative snapshot names. Forge prepares/shuffles the libraries before its initial player/hand choice, so the last OK waits for a connected, populated snapshot with an available startup interaction rather than an empty or locked socket snapshot. That choice remains for the player after the transition. If Forge instead pauses during preparation for a required warning or other modal response, the final row becomes AWAITING PLAYER INPUT and opens that interaction without claiming the shuffle has finished. Session disks use CONNECTING LIVE ENGINE / RESTORING TABLE instead of claiming to start or reshuffle the existing game.

TerminalMeter.gd draws the same 50-segment phosphor blocks for deck-check and boot progress. Estimates ease within the active stage and cannot reach 100% until all readiness gates complete. Each printed chunk and OK pulses the physical drive LED; idle waiting no longer produces unrelated continuous drive activity. A blinking block cursor follows BOOTING COMMANDER. At completion, a restrained amber screen flash and READY. ENTERING TABLE... hold for 0.65 seconds at 100% before the table reveal. The selected-deck console remains on screen while the floppy approaches; the intermediate START COMMAND ACCEPTED / INSERTING DECK screen is removed. A ComputerWorld.disk_entering signal starts the log at drive contact for both new and resumed games. Image preparation and its cancel/retry flow still occur before insertion. A table connection that cannot become ready shows an error instead of completing on a timer.

The lens then stays at its home framing while a 1.1-second phosphor scan materializes the actual live table in small tiles, resolving coarse pixels into full detail. The completed picture settles for 0.18 seconds, then the existing zoom begins. The same game scene and viewport texture carry through all stages. App integration asserts real readiness, boot completion/payoff and stationary-camera materialization before zoom; `app-match-boot-rules.png`, `app-match-boot-ready.png`, `app-session-boot-log-1280.png` and `app-board-materializing.png` capture these stages.

The preview masks opening-hand, starting-player and decision overlays so the board/grid is what materializes. Main's transition_preview changes rendering opacity only; it preserves the actual modal visibility flags, callbacks, opening-hand state and engine decisions. The overlays are restored only after the game is reparented to the full-window scene. The battlefield hand itself is withheld during startup and mulligans, including View Battlefield and pending London bottom-card choices. OpeningHand.hand_confirmed releases it only after Forge accepts the final hand; reconnecting to an established game bypasses that opening gate. Masking runs on scene readiness, snapshots and pre-draw so asynchronous prompts cannot cover the cinematic. Toast fades continue independently and expired messages are not revived. Native/headless integration verifies masked prompts during materialization, restored prompts after zoom, and the normal opening-hand flow.

The full game uses the same game scene and live adapter as before. During the zoom its input is blocked. After the zoom it is reparented out of the temporary render viewport and receives normal full-window input. Its existing starting-player/opening-hand prompts remain authoritative. No game state is restarted by the visual transition.

## Updating the model

The source (`AstraComputerModel/`: Blender file, full GLB and demo) is not part of the repository. A new cabinet render must keep the camera in `CAMERA_POSE`, the 16:9 `FRAME`, `UNIT` and the shifted lens center `PRINCIPAL` (all from the handoff's `camera.json`; also in the two Astra shaders), or those constants must change with it. `cabinet.png` needs mipmaps on and 3D recompression off in its import settings.

## Checks

- `node client-godot/tools/drive-check.mjs`: knob/slot registration, insertion, ejection and landing.
- `node client-godot/tools/zoom-check.mjs`: pixel-exact handoff at 16:10, 16:9 and ultrawide, and glass hit testing.
- `node client-godot/tools/app-check.mjs --render --menu-preview` (or `--editor-preview`, or neither for the whole flow).

## Party lights and PLAY

`cabinet.png` is rendered with the four party lights and PLAY off. Each `lamp1..4.png` holds one light and the glow it casts (including a quarter of the strip's reflection along the base), and `play.png` the lit button, cropped to `lamp_rect` and `play_rect` in `AstraCabinet.gdshader`, which adds them in linear light so all of them together equal the original render. `ComputerWorld.lamps_lit` sets how many lights are on: `ComputerMenu` passes the number of seated players (bots included), or the boot log's progress while a table loads. To rebuild them from the model, run `tools/render-computer.py` in Blender, then `tools/pack-computer.py`, and copy the printed rectangles into the shader.
