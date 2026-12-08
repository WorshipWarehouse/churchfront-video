// The camera engine used to be called CueATEM, back when this package also drove an ATEM
// switcher. Churchfront Screens and CueStack still build against the CueATEM module and
// product, so this target stays behind as an alias: it re-exports everything in CueCameras,
// which means `import CueATEM` keeps seeing PTZController, PTZCamera, CameraLogin and the rest.
//
// New code should `import CueCameras`. The switcher itself (ATEMClient and its types) is gone
// from this package: it was removed with the ATEM control surface.

@_exported import CueCameras
