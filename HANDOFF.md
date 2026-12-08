# Handoff (2026-12-08)

Churchfront Video no longer controls a video switcher. The ATEM engine, the switcher pages and
every switcher-only feature have been removed, and the app now keeps its own Next and Live so
the camera side (PTZ, NDI, exposure, shots, auto tracking, stage scan) works on its own.

## What changed

- **Removed:** `Sources/CueATEM/ATEM.swift` (the ATEM protocol engine), the Full switcher page,
  the Routing page and its volunteer route buttons, key buttons and DSKs, aux outputs, macros,
  stream and record, transitions (Cut/Fade/Fade to Black), M/Es and tally from the switcher,
  and the switcher's address, model and command log.
- **Engine renamed, old name kept:** `Sources/CueATEM` is now `Sources/CueCameras` (PTZ and the
  camera login only), with product and test target `CueCameras` / `CueCamerasTests`. The package
  still ships a `CueATEM` product whose target is one line, `@_exported import CueCameras`, so
  Churchfront Screens and CueStack keep resolving the product and `import CueATEM` keeps seeing
  `PTZController`, `PTZCamera`, `CameraLogin` and the rest. `PTZCamera.atemInput` and
  `PTZController.follow(atemInput:)` are kept as deprecated aliases for `input` and
  `follow(input:)`.
- **Next and Live are local** (`Sources/CueVideo/Surface.swift`): a tile puts a camera on Next,
  Take swaps Next and Live, Shift and a tile (or number key) puts one straight on Live. It is
  the app's own tally; it switches no video.
- **The source row drives everything.** A source is an `input` number with an optional label and
  NDI picture; a camera joins it through its own `input`. `PTZCamera.atemInput` is now
  `PTZCamera.input`, and a config file written with `atemInput` still loads.
- **Claude's tools:** set_next, set_live and take replace the switcher tools; the camera,
  tracking, shot, stage scan, NDI and setup tools are unchanged. `find_devices` no longer probes
  for a switcher.
- **Self-tests** no longer need a switcher: `CUEVIDEO_SELFTEST=1` with
  `CUEVIDEO_FAKECAMS=127.0.0.1` and `Tools/fake_cameras.py` runs the booth's commands and
  snapshots the window.

## Built and checked

- The old app was tested against a real ATEM 2 M/E Constellation HD and three Canon cameras
  (see the git history). Everything on the camera side is unchanged: Canon HTTP control, VISCA
  over IP and TCP, exposure, white balance, shots, auto tracking, stage scan, NDI previews.
- Not compiled here: the change was made on a Linux machine with no Swift toolchain, so
  `swift build` and `swift test` still need a run on a Mac.

## First run on a Mac

1. `./build.sh debug`.
2. Open the app. It opens on Operator; with no cameras set up the source row is empty.
3. Setup (⌘,) > Cameras: add each camera (Canon over HTTP, or VISCA by IP and port).
4. Setup > Sources: add each camera to the row and give it a name. Keys 1 to 0 pick them.
5. Tap a tile, frame it with the joystick, and press Take to mark it Live. Set the switcher on
   the wall to the same camera: Churchfront Video only keeps the tally.
6. Try Track under the joystick, then Setup > Tracking to tune the follow speed.

## Next after this

- Compile and run the tests on a Mac (`swift build`, `swift test`).
- Churchfront Screens and CueStack still compile against the camera side through the `CueATEM`
  alias. They will **not** compile if they use the switcher itself: `ATEMClient`, `ATEMState`,
  `ATEMInput` and the rest of `ATEM.swift` are gone from this package. Pin them to `b9be456`
  (the last commit with the switcher) until that code moves into those repos or a package of
  its own.
