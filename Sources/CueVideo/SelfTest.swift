import AppKit
import CueCameras

/// CUEVIDEO_SELFTEST=1 with CUEVIDEO_FAKECAMS pointed at Tools/fake_cameras.py: runs the
/// booth's own commands (Next, Live, Take and the cameras), prints the state after each,
/// writes window snapshots to CUEVIDEO_SNAPSHOT (a folder), and quits. Never writes to the
/// setup file, and never needs a switcher.
enum SelfTest {
    /// CUEVIDEO_PTZTEST=ip,ip: adds those Canon cameras (not saved), then on each one waits for it,
    /// prints its model and presets, and nudges pan, tilt and zoom through the app's own controls.
    /// Record positions before and put them back after (Tools/canon_position.py).
    static func ptzTest(_ list: String) {
        let ptz = Booth.shared.ptz
        func log(_ s: String) { print("PTZ", s); fflush(stdout) }
        var cams: [PTZCamera] = []
        for ip in list.split(separator: ",") {
            var c = PTZCamera(); c.name = String(ip); c.host = String(ip); c.proto = .canonXC; c.port = 80
            cams.append(c)
        }
        ptz.cameras = cams
        let moves: [(String, Double, () -> Void)] = [
            ("pan right", 0.4, { ptz.drive(x: 0.4, y: 0) }), ("stop", 0.5, { ptz.stopDrive() }),
            ("pan left", 0.4, { ptz.drive(x: -0.4, y: 0) }), ("stop", 0.5, { ptz.stopDrive() }),
            ("tilt up", 0.4, { ptz.drive(x: 0, y: 0.4) }), ("stop", 0.5, { ptz.stopDrive() }),
            ("tilt down", 0.4, { ptz.drive(x: 0, y: -0.4) }), ("stop", 0.5, { ptz.stopDrive() }),
            ("zoom in", 0.4, { ptz.zoom(0.5) }), ("zoom stop", 0.5, { ptz.zoom(0) }),
            ("zoom out", 0.4, { ptz.zoom(-0.5) }), ("zoom stop", 0.5, { ptz.zoom(0) }),
        ]
        func camera(_ i: Int) {
            guard i < cams.count else { log("done"); ptz.cameras = []; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }; return }
            let c = cams[i]
            ptz.selected = c.id
            var waited = 0.0
            func ready() {
                if ptz.online.contains(c.id) && ptz.models[c.id] != nil {
                    log("\(c.host): \(ptz.models[c.id]!), presets \(ptz.presetNames(c).keys.sorted().map { "\($0)=\(ptz.presetNames(c)[$0]!)" })")
                    move(0)
                } else if waited > 8 {
                    log("\(c.host): no answer"); camera(i + 1)
                } else { waited += 0.25; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: ready) }
            }
            func move(_ m: Int) {
                guard m < moves.count else {
                    if let first = ptz.presetNames(c).keys.sorted().first {
                        log("\(c.host): recall preset \(first)"); ptz.recall(first)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { camera(i + 1) }
                    } else { camera(i + 1) }
                    return
                }
                moves[m].2()
                DispatchQueue.main.asyncAfter(deadline: .now() + moves[m].1) { log("\(c.host): \(moves[m].0) sent"); move(m + 1) }
            }
            ready()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { camera(0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { log("timed out"); exit(1) }
    }

    /// CUEVIDEO_FOLLOWTEST=1: puts each camera's source on Next (never Live), checks the camera
    /// controls followed it, then puts the first one back.
    static func followTest() {
        let booth = Booth.shared, surface = booth.surface, ptz = booth.ptz
        func log(_ s: String) { print("FOLLOW", s); fflush(stdout) }
        let cams = ptz.cameras.filter { $0.input != nil }
        guard !cams.isEmpty else { log("no cameras on a source"); exit(1) }
        let first = surface.preview
        var fails = 0
        func step(_ i: Int) {
            guard i < cams.count else {
                surface.setPreview(first)
                log("\(cams.count - fails) of \(cams.count) passed")
                exit(fails == 0 ? 0 : 1)
            }
            let c = cams[i]
            surface.setPreview(c.input)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                let ok = ptz.selected == c.id
                if !ok { fails += 1 }
                log("\(ok ? "PASS" : "FAIL") Next on \(booth.store.label(surface.preview)) selects \(ptz.current?.name ?? "none") (want \(c.name))")
                step(i + 1)
            }
        }
        step(0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { log("timed out"); exit(1) }
    }

    static func run() {
        let booth = Booth.shared
        let surface = booth.surface
        let ptz = booth.ptz
        let out = ProcessInfo.processInfo.environment["CUEVIDEO_SNAPSHOT"]
        func log(_ s: String) { print("SELFTEST", s); fflush(stdout) }
        func summary() -> String {
            "live=\(booth.store.label(surface.program)) next=\(booth.store.label(surface.preview)) selected=\(ptz.current?.name ?? "-") online=\(ptz.online.count)"
        }
        func snap(_ name: String) {
            guard let out, let v = NSApp.windows.first(where: { $0.isVisible })?.contentView,
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
            log("snapshot \(name).png")
        }
        let steps: [(String, Double, () -> Void)] = [
            ("start", 0, {}),
            ("next 1", 0.5, { surface.setPreview(1) }),
            ("take", 0.6, { surface.take() }),
            ("next 2", 0.5, { surface.setPreview(2) }),
            ("straight to live", 0.5, { surface.setProgram(2) }),
            ("next 1 again", 0.5, { surface.setPreview(1) }),
            ("shot deck key", 0.4, { if let c = booth.cameraOnNext { ShotDeckState.shared.press(slot: 0, camera: c, ptz) } }),
            ("ptz drive", 0.3, { ptz.drive(x: 0.5, y: 0.5) }),
            ("ptz stop", 0.3, { ptz.stopDrive() }),
            ("ptz zoom in", 0.3, { ptz.zoom(1) }),
            ("ptz zoom stop", 0.3, { ptz.zoom(0) }),
            ("ptz recall 2", 0.3, { ptz.recall(2) }),
            ("ptz store 3", 0.3, { ptz.store(3) }),
            ("follow next", 0.5, { ptz.follow(input: surface.preview) }),
        ]
        func step(_ i: Int) {
            guard i < steps.count else {
                log("selected camera: \(ptz.current?.name ?? "none")")
                snap("full-after")
                log("done")
                exit(0)
            }
            let (name, delay, action) = steps[i]
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.3, delay)) {
                log("\(name): \(summary())")
                if name == "take" { snap("take") }
                step(i + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            log("cameras: \(ptz.cameras.map { "\($0.name)=\($0.input.map(String.init) ?? "-")" }.joined(separator: ", "))")
            snap("full")
            step(0)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { log("timed out"); exit(1) }
    }
}
