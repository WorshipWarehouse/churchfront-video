# Churchfront Video

A PTZ camera control surface for church booths, with live camera previews and auto tracking.
Part of the Churchfront App Suite (Churchfront Cues, Churchfront Screens, Churchfront Lights,
Churchfront Tracks). Native macOS 14+, SwiftUI.

There is **no video switcher in this app**. It controls the cameras and keeps its own Next and
Live, so a church with no switcher (or one Churchfront Video can't talk to) still gets the
joystick, shots, exposure, NDI previews and the built-in auto tracking.

- `Sources/CueCameras`: the shared engine. `PTZ.swift` drives Canon cameras over Canon's HTTP
  control and VISCA cameras (VISCA over IP UDP 52381, or VISCA over TCP 5678);
  `CameraLogin.swift` keeps the cameras' admin login in the Keychain. Meant to be used by
  Churchfront Screens (slide actions) and Churchfront Cues too. The package still publishes a
  `CueATEM` product and module that re-export it, so anything still building against the old
  name keeps working.
- `Sources/NDIBridge`: copied from Churchfront Screens; loads the NDI runtime at run time.
- `Sources/CueVideo`: the app.
  - One window with two views, switched in the top bar or the View menu:
    - **Operator** (⌘1, where it always opens), for the booth volunteer: Next and Live
      monitors, the source row, then exposure, saved shots, the joystick and **Take**.
      Camera controls always act on the camera on Next.
    - **Engineer** (⌘2), for whoever sets the system up, with a page each for Stage scan
      (⇧⌘S), Setup (⌘,: the source row, the cameras and their shots, tracking, the camera admin
      login) and Status (connections and the setup file).
  - Menu bar: **View** (Operate, Stage scan, Setup, Status), **Surface** (Take) and
    **Camera** (Track ⌘T, Stop All Tracking ⌘., Follow by Name, Focus ⇧⌘F). Surface and Camera
    only act from the Operator view.
- `Sources/CueVideoMCP`: the MCP server Claude uses (see below).

Build: `./build.sh` (or `./build.sh debug`) makes `Churchfront Video.app`. Inside it, the
executable is still `CueVideo` and the bundle ID is still `com.churchfront.cuevideo`, and
the Swift package, targets and folders keep their CueVideo names, so existing setups,
permissions and scripts keep working.

## Next and Live

A switcher would tell the app which camera is on air; without one, the booth says so:

- Tap a camera's tile to put it on **Next**. The joystick, exposure, saved shots and auto
  tracking act on it. Clicking a person on the Next picture starts tracking them.
- **Take** (under the joystick, or Space or Return) puts Next on **Live**. They swap, like Cut
  on a switcher, so the camera that was live is left on Next ready to be framed.
- Shift and a camera's tile or number key puts it straight on Live.
- The camera on Live is protected: the joystick, arrows, saved shots and a stage scan all leave
  it alone, and Claude's camera tools refuse it unless the call says `allow_live: true`.

This tally is Churchfront Video's own. It doesn't switch any video: set the switcher or router
on the wall to the same camera. Keys: 1 to 0 put that source-row tile on Next, Shift plus a
number puts it on Live, Space or Return takes, arrows move the camera on Next, and Q to G fire
the shot deck's tiles for the camera on Next.

## Setup file

Everything set up in the app is saved as plain JSON in
`~/Library/Application Support/CueVideo/config.json`: the source row, the cameras and each
camera's saved shots. The app picks up edits to the file within a second, so a person or Claude
can set Churchfront Video up by editing it. The camera admin login is never in this file.

A source is a tile in the operator's row (`input`, an optional `label`, and an optional `ndi`
picture). A camera joins the row when its own `input` names the same number. Setups written by
earlier versions, which called that field `atemInput`, still load.

## Claude (MCP)

`Churchfront Video.app/Contents/MacOS/cuevideo-mcp` is an MCP server with a tool for every
action in the app (status, Next/Live/Take, camera moves, exposure, shots and presets, tracking,
the stage scan, setup). It passes calls to the running app over 127.0.0.1:9911, using the key
in `~/Library/Application Support/CueVideo/control-token`. Calling a tool opens Churchfront
Video if it isn't running; listing the tools (which every Claude session does when it starts)
does not. `.mcp.json` registers it for Claude Code sessions in this folder.

**Connecting Claude on a church's Mac:** Setup > AI assistant > **Connect Claude** adds a
`churchfront-video` entry to the Claude desktop app's `claude_desktop_config.json` (everything
else in that file is kept, and a copy of it is saved first). After Claude restarts, asking it
to "help me set up Churchfront Video" works: `find_devices` finds Canon cameras (their HTTP
page) and anything on Bonjour (NDI sources, device web pages), and `update_config` saves what
the person confirms. ChatGPT's desktop app can't use local MCP servers, so this is Claude only
for now. Camera tools refuse a camera that's on Live unless the call says `allow_live: true`.

## Safeguards

- **A camera is never left moving.** If Next is taken to Live while the joystick or an arrow key is held, the camera that was moving is stopped. Quitting Churchfront Video stops every camera it is moving, tracking included. Arrow keys let go when another window or app comes to the front. A stop that is waiting for a Canon camera is kept and re-sent if the request before it fails.
- **The Live camera is left alone.** Saved shots, the shot deck's keys and a stage scan skip it, and the joystick only moves the camera on Next.
- **Keys only work in the main window.** Space, Return, the number keys and the arrows do nothing in Setup, Stage scan or Status, or while a dialog or popover is open.
- **The setup file is protected.** Every setup that loads or saves cleanly is copied to `config.last-good.json`. If `config.json` has a mistake when Churchfront Video opens, it runs on that copy and says so on the main screen. Before Churchfront Video saves over a file it couldn't read, it keeps that file as `config.unreadable-<date>.json`.
- **Claude's tools don't guess.** A part of a name is accepted only when it fits exactly one source or camera.

`swift test` runs the camera code against pretend cameras on this Mac and checks the stops go out.

## Camera speed, exposure and color matching

- **Manual speed:** a tortoise-to-hare dial under the joystick (0.25× to 2×) sets how fast the joystick, zoom and arrow keys move every camera (config `ptzSpeed`).
- **Tracking speed:** auto tracking works in real angles. It reads each camera's angle of view and position about four times a second. It drives the camera at the person's own speed plus a correction toward the framing mark, and speeds up sharply near the frame edge. It also learns how fast the camera really turns for the speed it was asked for, so zoomed-in shots, or camera modes that slow panning at tele, still keep up.
- **White balance:** a row under gain, shutter and iris. Cooler and warmer step the color temperature, and the middle picks auto, daylight, tungsten, 3200, 4300 or 5600 K, or matches another camera. Exposure shots save white balance too.
- **For Claude:**
  - `set_exposure` takes `white_balance`.
  - `match_exposure` copies gain, shutter, iris and white balance from one camera to the others, snapped to each model's values.
  - `camera_snapshots` returns a picture from each camera with color measurements (average RGB, red÷green and blue÷green cast, brightness, clipping), so cameras can be compared and matched.

## NDI previews

Tiles and the Next and Live monitors show each camera's own picture: a Canon's preview over
HTTP, or for any other camera the NDI picture set for its source in Setup (the camera's own NDI
stream, say). NDI previews use NDI's low-bandwidth preview stream, so they cost little network
or processor time. They need the NDI runtime on this Mac (NDI Tools). In the config file it's
the `ndi` field on a source, with the exact name from Setup or Claude's `list_ndi_sources`.
The monitor also takes any NDI source, such as a switcher's multiview.

## Auto tracking

**Track** (under the joystick) makes the Canon camera on Next follow the person nearest the
middle of its shot. Click a person on the Next picture to follow them instead. Churchfront
Video finds people and their body landmarks (eyes, shoulders, hips, ankles) in the camera's
preview picture with Apple's Vision framework. It works out whether the shot is **shoulders
up**, **waist up** or **full length**, and frames it the way a broadcast operator would:

- Eyes near the upper third line, with headroom to suit the shot size.
- Frame edges between joints: mid-chest, just below the waist, or a little room under the feet.
- Lead room on the side the person faces or walks toward.
- A dead zone, so the camera doesn't chase small moves, with eased starts and stops.
- Slow zooms that hold the shot size as the person comes nearer or moves away.

The Close / Waist / Full buttons under Track reframe the shot. Zooming by hand keeps tracking
going and holds the new size. Moving the joystick, recalling a shot or preset, or clicking the
badge on a monitor stops tracking. The person being followed is outlined on every picture of
that camera, and tracking carries on when the camera goes Live.

The preview runs slightly behind real time, so tracking suits someone walking the stage, not
running. Follow speed (0.5 to 2), tilt on/off and zoom-to-hold-size are in Setup and the config
file (`trackSpeed`, `trackTilt`, `trackZoom`). The framing numbers live in `ShotSize` in
`Tracker.swift`. Claude can use `start_tracking`, `set_tracking_shot` and `stop_tracking`.

### Telling people apart

Tracking keeps to one person by what they look like (clothes, build and colouring, worked out on
this Mac with Apple's Vision framework), as well as by where they were. When two people cross it
stays with the one it was following. After losing sight it waits for that person and does not
pick up whoever is nearest; the badge says "Lost them, looking" until they're back, and clicking
a person on the picture follows them instead. It is not face recognition and stores nothing
between runs. People dressed alike are harder to tell apart: then it carries on by position
while they're in sight.

## Stage scan

**Engineer → Stage scan** (⇧⌘S), for before a service with everyone in place (rehearsal or
soundcheck):

1. Each Canon camera that isn't on Live, tracking or held by another controller goes to a wide
   shot, and comes back afterwards. The wide shot is that camera's shot named **Stage** or
   **Wide** if it has one (worth making: frame the stage as tightly as covers everyone, so
   people are bigger in the picture). Otherwise it's where the camera points now, zoomed all the
   way out.
2. Churchfront Video finds the people in each wide shot and works out the shot that frames each
   one from that camera (waist up by default), from the camera's own angles and angle of view.
3. It shows a small picture of each person per camera. A letter marks its guess at the same
   person on another camera. Type a name or role under one and the others with that letter fill
   in; fix any it got wrong.
4. **Save shots and names** adds a shot per labelled person to each camera's row in the shot
   grid (replacing the last scan's; shots made by hand are kept, and marked `"auto": true` in
   the config file), and remembers each person's look. Under Track, **Follow by name** then
   follows that person wherever they are in the shot. Names last until Churchfront Video quits.

The shots are for where people stood during the scan. Claude can use `scan_stage`,
`label_stage_scan` and `start_tracking` with `person`.

## Canon cameras take one controller at a time

Only one session controls a Canon camera at a time. If another controller (another
copy of Churchfront Video or Churchfront Cues, a Companion Canon connection, an RC-IP100) keeps
claiming the same cameras, the two trade control and the joystick seems broken.
Churchfront Video shows "waiting for control" when this happens; close the other one.

## Testing without hardware

`python3 Tools/fake_cameras.py` starts three pretend VISCA cameras on UDP 52381 to 52383, then

`CUEVIDEO_FAKECAMS=127.0.0.1 CUEVIDEO_SELFTEST=1 CUEVIDEO_SNAPSHOT=<folder> "./Churchfront Video.app/Contents/MacOS/CueVideo"`

runs the booth's commands (Next, Take, the joystick, shots), prints the state after each, and
writes screenshots. `CUEVIDEO_FOLLOWTEST=1` checks that the camera controls follow Next.
Self-tests never write to the setup file.

## License

Apache License 2.0 (see `LICENSE` and `NOTICE`). The bundled Figtree font is under the SIL Open Font License 1.1 (`Resources/OFL.txt`). The Churchfront name and logo are trademarks of Churchfront LLC and aren't covered by the license. Test with your own gear before using it in a service; it's provided as is.
