import SwiftUI
import CueCameras

/// The volunteer's screen, built around three steps: pick what's next, frame it, take it live.
/// Top half: the Next and Live monitors and the source row. Bottom half: saved shots, camera
/// control (center, under the tiles) and the take button. Everything else lives in Setup.
struct VolunteerView: View {
    @AppStorage("showExposure") private var showExposure = false
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var booth: Booth
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var ptz: PTZController

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: T.s3) {
                HStack(spacing: T.s3) {
                    BusMonitor(title: "Next", input: surface.preview, color: T.preview)
                    BusMonitor(title: "Live", input: surface.program, color: T.program)
                }
                .frame(maxHeight: .infinity)
                SourceRow()
            }
            .padding(T.s4)
            Rectangle().fill(T.line).frame(height: 1)
            // Camera control sits bottom center, right under the source tiles, so the mouse
            // travels as little as possible: pick a tile, drop straight down to frame it.
            // Left to right: exposure, saved shots, the joystick (center), then take right beside it.
            HStack(alignment: .top, spacing: T.s6) {
                VStack(alignment: .leading, spacing: T.s2) {
                    HStack(spacing: T.s2) {
                        NextCameraHeader()
                        Spacer()
                        // Exposure for the camera on Next, shown when wanted, so the shot grid
                        // gets the room the rest of the time.
                        PillButton(title: "Exposure", icon: "camera.aperture", active: showExposure) { showExposure.toggle() }
                            .help(showExposure ? "Hide exposure" : "Show gain, shutter, iris and white balance for the camera on Next")
                    }
                    HStack(alignment: .top, spacing: T.s4) {
                        if showExposure { ExposurePanel() }
                        ShotDeck().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FramePanel().fixedSize()
                TakePanel().frame(width: 250).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(T.s4)
            .frame(height: 290)
            .background(T.surface)
        }
        // The camera controls always drive whatever camera is on Next, so the Live
        // camera can't be moved by accident.
        .onAppear { ptz.follow(input: surface.preview) }
        .onChange(of: surface.preview) { _, v in ptz.follow(input: v) }
    }
}

/// A numbered step label: 1 Pick, 2 Frame, 3 Take.
struct StepLabel: View {
    let n: Int
    let text: String
    var body: some View {
        HStack(spacing: T.s2) {
            Text("\(n)").font(.sans(12, .bold)).foregroundStyle(T.onAction)
                .frame(width: 20, height: 20).background(Circle().fill(T.accent))
            Text(text).panelLabel()
        }
    }
}

/// The Next or Live picture: the camera's own preview when a Canon camera is on that bus,
/// otherwise the source's name written large.
struct BusMonitor: View {
    @EnvironmentObject var booth: Booth
    let title: String
    let input: Int?
    let color: Color
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore
    @ObservedObject var tracker = AutoTracker.shared

    var camera: PTZCamera? { camera(on: input) }

    func camera(on input: Int?) -> PTZCamera? { ptz.pictured(on: input, store) }

    /// A source's picture: the camera's own preview, its NDI picture, or its name.
    @ViewBuilder func picture(_ input: Int?, pick: Bool) -> some View {
        if let camera = camera(on: input) {
            CameraVideo(camera: camera, onPick: pick ? self.pick(camera) : nil).id(camera.id)
        } else if let n = store.ndi(input) {
            NDIVideo(source: n).id(n)
        } else {
            Text(store.label(input))
                .font(.sans(34, .bold)).foregroundStyle(T.inkMuted)
                .lineLimit(2).minimumScaleFactor(0.4).multilineTextAlignment(.center).padding(T.s6)
        }
    }

    /// Clicking a person on Next follows them. On Live, a click only switches who an
    /// already-tracking camera follows, so a stray click can't start moving the live shot.
    func pick(_ camera: PTZCamera) -> ((CGPoint) -> Void)? {
        guard title == "Next" || tracker.isTracking(camera.id) else { return nil }
        return { p in tracker.start(camera, at: p) }
    }

    var body: some View {
        ZStack {
            Color.black
            picture(input, pick: true)
        }
        // Video is shown square-cornered, the shape of the picture itself.
        .clipShape(Rectangle())
        .overlay(Rectangle().stroke(color, lineWidth: 3))
        .overlay(alignment: .topLeading) {
            Text(title.uppercased()).font(.sans(13, .bold)).tracking(1.2)
                .foregroundStyle(title == "Next" ? T.onAction : .white)
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: T.rSM).fill(color))
                .padding(T.s3)
        }
        .overlay(alignment: .topTrailing) {
            if let camera, let s = tracker.sessions[camera.id] {
                VStack(alignment: .trailing, spacing: T.s2) {
                    TrackingBadge(phase: s.phase) { tracker.stop(camera.id) }
                    // The Frame panel only reaches the camera on Next, so once a tracking
                    // camera is taken Live its follow speed is nudged from here.
                    if title == "Live" { TrackSpeedStepper(onVideo: true) }
                }
                .padding(T.s3)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if camera != nil || store.ndi(input) != nil {
                Text(store.label(input)).font(.sans(15, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .padding(T.s3)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The sources a volunteer needs, as big tiles. Tap one to put it on Next.
struct SourceRow: View {
    @EnvironmentObject var booth: Booth
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let sources = store.volunteerSources()
        // Centered, so the camera control below sits right under the tiles.
        VStack(alignment: .center, spacing: T.s2) {
            if sources.isEmpty {
                Text("No sources set up yet. Add them in Setup (⌘,).").font(.sans(13)).foregroundStyle(T.inkMuted)
                    .frame(height: 96)
            } else {
                HStack(spacing: T.s2) {
                    ForEach(sources) { s in SourceTile(source: s) }
                }
                .frame(height: 96)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct SourceTile: View {
    let source: VolunteerSource
    @ObservedObject var tracker = AutoTracker.shared
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore

    var camera: PTZCamera? { ptz.pictured(on: source.input, store) }
    var isLive: Bool { surface.isLive(source.input) }
    var isNext: Bool { surface.isNext(source.input) }

    var body: some View {
        Button {
            // Tap for Next; Shift and tap puts it on Live, as Shift and its number key does.
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { surface.setProgram(source.input) }
            else { surface.setPreview(source.input) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let camera {
                    CameraVideo(camera: camera).id(camera.id)
                } else if let n = source.ndi, !n.isEmpty {
                    NDIVideo(source: n).id(n)
                } else {
                    T.surfaceRaised
                }
                HStack(spacing: 6) {
                    Text(store.label(source.input)).font(.sans(14, .semibold)).lineLimit(1)
                    if isLive { badge("LIVE", T.program) } else if isNext { badge("NEXT", T.preview) }
                    if let camera, AutoTracker.shared.isTracking(camera.id) {
                        Image(systemName: "figure.walk").font(.system(size: 11, weight: .bold)).foregroundStyle(T.accent)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8).frame(height: 26)
                .background(Capsule().fill(Color.black.opacity(camera == nil && (source.ndi ?? "").isEmpty ? 0 : 0.6)))
                .padding(6)
            }
            .frame(maxWidth: 220, maxHeight: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(Rectangle())
            .overlay(Rectangle()
                .stroke(isLive ? T.program : (isNext ? T.preview : T.line), lineWidth: isLive || isNext ? 3 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button("Put on Next") { surface.setPreview(source.input) }
            Button("Put on Live, with nothing in between") { surface.setProgram(source.input) }
        }
        .help("Put \(store.label(source.input)) on Next. Shift and click puts it on Live.")
    }

    func badge(_ s: String, _ c: Color) -> some View {
        Text(s).font(.sans(10, .bold)).foregroundStyle(c == T.preview ? T.onAction : .white)
            .padding(.horizontal, 5).frame(height: 16)
            .background(RoundedRectangle(cornerRadius: T.rSM).fill(c))
    }
}

/// Step 2: frame the camera that's on Next.
struct FramePanel: View {
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore

    /// The camera on Next, if Next is a camera.
    var target: PTZCamera? { store.camera(on: surface.preview) }

    var body: some View {
        VStack(alignment: .leading, spacing: T.s3) {
            HStack(alignment: .center, spacing: T.s4) {
                Joystick { x, y in ptz.drive(x: x, y: y) } onEnd: { ptz.stopDrive() }
                    .frame(width: 170, height: 170)
                ZoomRocker { ptz.zoom($0) }.frame(width: 44, height: 170)
                VStack(alignment: .leading, spacing: T.s2) {
                    SmallButton("Focus") { ptz.focusOnce() }.frame(width: 140)
                    if let t = target { TrackButton(camera: t).frame(width: 140) }
                    if let t = target, !ptz.online.contains(t.id) {
                        Text("Not answering").font(.sans(11, .semibold)).foregroundStyle(T.warning)
                    } else if let t = target, !ptz.hasControl(t) {
                        Text("Waiting for control. Another controller has \(t.name), maybe its web page. Close it and this takes over.")
                            .font(.sans(11, .semibold)).foregroundStyle(T.warning).frame(width: 140, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .opacity(target == nil ? 0.35 : 1)
            .allowsHitTesting(target != nil)
            CameraSpeedDial()
            .overlay {
                if target == nil {
                    Text("Put a camera on Next to frame it")
                        .font(.sans(13, .semibold)).foregroundStyle(T.ink)
                        .padding(.horizontal, T.s3).padding(.vertical, T.s2)
                        .background(RoundedRectangle(cornerRadius: T.rMD).fill(T.surfaceRaised))
                }
            }
        }
        .onAppear { if let t = target { ptz.selected = t.id } }
        .onChange(of: target?.id) { _, id in if let id { ptz.selected = id } }
    }
}

/// How fast the joystick, zoom and arrow keys move the cameras: slow for fine framing on a
/// tight shot, fast for big moves. Shared by every camera and saved in the setup.
struct CameraSpeedDial: View {
    @EnvironmentObject var store: ConfigStore
    @State private var value = 1.0

    var body: some View {
        HStack(spacing: T.s2) {
            Image(systemName: "tortoise").font(.system(size: 11)).foregroundStyle(T.inkSubtle)
            Slider(value: $value, in: 0.25...2) { editing in
                if !editing { store.update { $0.ptzSpeed = (value * 20).rounded() / 20 } }
            }
            .controlSize(.small).frame(width: 150)
            Image(systemName: "hare").font(.system(size: 11)).foregroundStyle(T.inkSubtle)
            Text(String(format: "%.2g×", value)).font(.system(size: 11, design: .monospaced)).foregroundStyle(T.inkMuted).frame(width: 36, alignment: .leading)
            Button("Reset") { value = 1; store.update { $0.ptzSpeed = 1 } }
                .buttonStyle(.borderless).font(.sans(11)).foregroundStyle(T.inkSubtle)
                .opacity(abs(value - 1) < 0.01 ? 0 : 1)
        }
        .help("Camera speed for the joystick, zoom and arrow keys. Slow it down for fine framing on a tight shot.")
        .onAppear { value = store.config.ptzSpeed }
        .onChange(of: store.config.ptzSpeed) { _, v in value = v }
    }
}

/// Names the camera that exposure and saved shots act on: always the one on Next.
struct NextCameraHeader: View {
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let next = surface.preview
        let cam = store.camera(on: next)
        HStack(spacing: T.s2) {
            Image(systemName: cam == nil ? "video.slash" : "video.fill").font(.system(size: 13, weight: .semibold))
            Text(cam?.name ?? "No camera on Next").font(.sans(16, .bold))
            if cam != nil {
                Text("ON NEXT").font(.sans(10, .bold)).tracking(1).foregroundStyle(T.onAction)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: T.rSM).fill(T.preview))
            } else {
                Text(store.label(next)).font(.sans(13)).foregroundStyle(T.inkSubtle)
            }
        }
        .foregroundStyle(cam == nil ? T.inkMuted : T.ink)
        .padding(.horizontal, T.s3).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: T.rMD).fill(T.surfaceSunken))
        .overlay(RoundedRectangle(cornerRadius: T.rMD).stroke(cam == nil ? T.line : T.preview, lineWidth: cam == nil ? 1 : 2))
        .help("Exposure and saved shots below act on the camera that's on Next.")
    }
}

/// Bottom left: exposure for the camera on Next.
struct ExposurePanel: View {
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var ptz: PTZController
    @EnvironmentObject var store: ConfigStore

    var target: PTZCamera? { store.camera(on: surface.preview) }

    var body: some View {
        VStack(alignment: .leading, spacing: T.s3) {
            Text("Exposure").panelLabel().frame(height: 20)
            if let t = target, ptz.canSaveShots(t) {
                HStack(alignment: .top, spacing: T.s3) {
                    ExposureControls(camera: t)
                    ExposureShots(camera: t)
                }
            } else {
                Text(target == nil ? "Put a camera on Next" : "Not available for this camera")
                    .font(.sans(12)).foregroundStyle(T.inkSubtle).frame(width: 200, alignment: .leading)
            }
        }
        .frame(alignment: .leading)
    }
}

/// Exposure shots for the camera on Next, beside its exposure controls: the ones saved in
/// CueVideo and the exposure presets stored on the camera. Tap to apply, Save exposure to
/// keep the camera's exposure now (gain, shutter, iris, white balance), right-click to
/// update, rename or delete.
struct ExposureShots: View {
    let camera: PTZCamera
    @EnvironmentObject var ptz: PTZController
    @State private var saving = false
    @State private var newName = ""
    @State private var renaming: PTZShot?
    @State private var deleting: PTZShot?
    @State private var problem: String?
    @State private var lastUsed: String?

    var body: some View {
        let shots = camera.shots.filter { $0.kind == .exposure }
        let presets = (ptz.exposurePresets[camera.id] ?? []).sorted()
        VStack(alignment: .leading, spacing: 4) {
            Button { newName = ""; saving = true } label: {
                Label("Save exposure", systemImage: "plus").font(.sans(11, .bold)).foregroundStyle(T.accentStrong)
            }
            .buttonStyle(.plain)
            .help("Save \(camera.name)'s exposure now (gain, shutter, iris and white balance) as a shot")
            .popover(isPresented: $saving, arrowEdge: .top) { savePopover }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(shots) { s in
                        item(s.name, nil, used: lastUsed == "shot:\(s.id)") { ptz.go(to: s, camera: camera.id); lastUsed = "shot:\(s.id)" }
                            .contextMenu {
                                Button("Update to the camera's exposure now") {
                                    ptz.saveShot("", camera: camera.id, kind: .exposure, replacing: s.id) { if !$0 { problem = ShotDeck.noReading } }
                                }
                                Button("Rename…") { newName = s.name; renaming = s }
                                Divider()
                                Button("Delete…") { deleting = s }
                            }
                    }
                    ForEach(presets, id: \.self) { n in
                        item(ptz.presetNames(camera)[n] ?? "Preset \(n)", "ON CAMERA", used: lastUsed == "preset:\(n)") {
                            ptz.recall(n, camera: camera.id); lastUsed = "preset:\(n)"
                        }
                    }
                    if shots.isEmpty && presets.isEmpty {
                        Text("No exposure shots yet.").font(.sans(11)).foregroundStyle(T.inkSubtle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(width: 140)
        .onChange(of: camera.id) { _, _ in lastUsed = nil }
        .alert("Rename exposure shot", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Bright stage", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if let r = renaming, !name.isEmpty, let i = ptz.cameras.firstIndex(where: { $0.id == camera.id }),
                   let j = ptz.cameras[i].shots.firstIndex(where: { $0.id == r.id }) { ptz.cameras[i].shots[j].name = name }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete \(deleting?.name ?? "this shot")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let d = deleting, let i = ptz.cameras.firstIndex(where: { $0.id == camera.id }) {
                    ptz.cameras[i].shots.removeAll { $0.id == d.id }
                }
                deleting = nil
            }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    func item(_ title: String, _ subtitle: String?, used: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title).font(.sans(12, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                if let subtitle { Text(subtitle).font(.sans(8, .bold)).tracking(0.5).opacity(0.7) }
            }
            .foregroundStyle(used ? T.onAction : T.ink)
            .frame(maxWidth: .infinity).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: T.rSM).fill(used ? T.accent : T.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: T.rSM).stroke(used ? T.accent : T.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    var savePopover: some View {
        VStack(alignment: .leading, spacing: T.s3) {
            Text("Save \(camera.name)'s exposure").font(.sans(14, .bold))
            Text("Gain, shutter, iris and white balance, as the camera has them now.").font(.sans(12)).foregroundStyle(T.inkMuted)
            TextField("Bright stage", text: $newName).textFieldStyle(.roundedBorder).onSubmit(save)
            HStack {
                Spacer()
                Button("Cancel") { saving = false }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
            }
        }
        .padding(T.s4)
        .frame(width: 300)
    }

    func save() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        ptz.saveShot(name, camera: camera.id, kind: .exposure) { if !$0 { problem = ShotDeck.noReading } }
        saving = false
    }
}

/// Gain, shutter and iris for the camera on Next. Each row steps through the values the
/// camera accepts, with darker and brighter buttons rather than raw numbers to reason about.
struct ExposureControls: View {
    let camera: PTZCamera
    @EnvironmentObject var ptz: PTZController

    var body: some View {
        let e = ptz.exposure[camera.id] ?? CameraExposure()
        VStack(spacing: 6) {
            row("Gain", e.gainLabel(e.value.gain), auto: e.gainAuto, list: e.gainList, value: e.value.gain,
                brighterIsUp: true) { ptz.setExposure(PTZExposure(gain: $0), camera: camera.id) }
            row("Shutter", CameraExposure.shutterText(e.value.shutter), auto: e.shutterAuto, list: e.shutterList, value: e.value.shutter,
                brighterIsUp: false) { ptz.setExposure(PTZExposure(shutter: $0), camera: camera.id) }
            row("Iris", CameraExposure.irisText(e.value.iris), auto: e.irisAuto, list: e.irisList, value: e.value.iris,
                brighterIsUp: false) { ptz.setExposure(PTZExposure(iris: $0), camera: camera.id) }
            whiteBalance(e)
            if e.hasAutoMode {
                // One mode for all three on this camera: touching any of them takes it to
                // manual, and this hands them back.
                Button { ptz.autoExposure(camera: camera.id) } label: {
                    Text(e.allAuto ? "Auto exposure on" : "Auto exposure").font(.sans(12, .semibold))
                        .foregroundStyle(e.allAuto ? T.onAction : T.ink)
                        .frame(maxWidth: .infinity).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: T.rSM).fill(e.allAuto ? T.accent : T.surfaceRaised))
                        .overlay(RoundedRectangle(cornerRadius: T.rSM).stroke(e.allAuto ? T.accent : T.line))
                }
                .buttonStyle(PressStyle())
                .disabled(e.allAuto)
                .help("Let the camera set gain, shutter and iris itself")
            }
        }
        .frame(width: 200)
        .onAppear { ptz.refreshExposure(camera: camera.id) }
    }

    /// `brighterIsUp`: whether a bigger number makes the picture brighter (gain) or darker
    /// (shutter speed and f-number).
    func row(_ label: String, _ text: String, auto: Bool, list: [Int], value: Int?, brighterIsUp: Bool,
             set: @escaping (Int) -> Void) -> some View {
        let i = value.flatMap { v in list.firstIndex(of: v) ?? list.firstIndex { $0 >= v } }
        func step(_ brighter: Bool) {
            guard !list.isEmpty else { return }
            let up = brighter == brighterIsUp
            let j = max(0, min(list.count - 1, (i ?? 0) + (up ? 1 : -1)))
            set(list[j])
        }
        return HStack(spacing: 4) {
            Text(label).font(.sans(11, .semibold)).foregroundStyle(T.inkSubtle).frame(width: 46, alignment: .leading)
            stepButton("sun.min", "Darker") { step(false) }
            Text(auto ? "Auto" : text).font(.sans(13, .semibold)).monospacedDigit()
                .frame(maxWidth: .infinity).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: T.rSM).fill(T.surfaceSunken))
            stepButton("sun.max", "Brighter") { step(true) }
        }
        .disabled(list.isEmpty)
    }

    /// White balance: cooler (bluer) and warmer (more orange) step through the camera's
    /// color temperatures; the middle opens auto, daylight, tungsten, common temperatures,
    /// and matching another camera.
    func whiteBalance(_ e: CameraExposure) -> some View {
        let list = e.kelvinList
        let k = e.value.kelvin
        let i = k.flatMap { v in list.firstIndex(of: v) ?? list.firstIndex { $0 >= v } }
        // A higher kelvin setting makes the picture warmer.
        func step(_ warmer: Bool) {
            guard !list.isEmpty else { return }
            let j = max(0, min(list.count - 1, (i ?? list.count / 2) + (warmer ? 2 : -2)))
            ptz.setExposure(PTZExposure(wb: "kelvin", kelvin: list[j]), camera: camera.id)
        }
        let others = ptz.cameras.filter { $0.id != camera.id && ptz.exposure[$0.id]?.value.wb != nil }
        return HStack(spacing: 4) {
            Text("White").font(.sans(11, .semibold)).foregroundStyle(T.inkSubtle).frame(width: 46, alignment: .leading)
            stepButton("snowflake", "Cooler (bluer)") { step(false) }
            Menu {
                Button("Auto") { ptz.setExposure(PTZExposure(wb: "auto"), camera: camera.id) }
                Button("Daylight") { ptz.setExposure(PTZExposure(wb: "daylight"), camera: camera.id) }
                Button("Tungsten") { ptz.setExposure(PTZExposure(wb: "tungsten"), camera: camera.id) }
                Divider()
                ForEach([3200, 4300, 5600], id: \.self) { v in
                    Button("\(v) K") { ptz.setExposure(PTZExposure(wb: "kelvin", kelvin: v), camera: camera.id) }
                }
                if !others.isEmpty {
                    Divider()
                    ForEach(others) { o in
                        let x = ptz.exposure[o.id]!.value
                        Button("Match \(o.name) (\(CameraExposure.wbText(x.wb, x.kelvin)))") {
                            ptz.setExposure(x.wb == "kelvin" ? PTZExposure(wb: "kelvin", kelvin: x.kelvin) : PTZExposure(wb: x.wb), camera: camera.id)
                        }
                    }
                }
            } label: {
                Text(CameraExposure.wbText(e.value.wb, k)).font(.sans(13, .semibold)).monospacedDigit()
                    .frame(maxWidth: .infinity).frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: T.rSM).fill(T.surfaceSunken))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help("White balance. Pick auto, daylight, tungsten, a color temperature, or match another camera.")
            stepButton("flame", "Warmer (more orange)") { step(true) }
        }
        .disabled(list.isEmpty && e.value.wb == nil)
    }

    func stepButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: T.rSM).fill(T.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: T.rSM).stroke(T.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(help)
    }
}

/// Take it live, and what's on air now.
struct TakePanel: View {
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: T.s3) {
            // One way to take Next live: there is no switcher here to cut or fade.
            Button { surface.take() } label: {
                VStack(spacing: 2) {
                    Text("TAKE").font(.sans(24, .bold))
                    Text("\(store.label(surface.preview)) to Live · Space")
                        .font(.sans(11, .medium)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white).padding(.horizontal, 4)
                .frame(width: 250, height: 92)
                .background(RoundedRectangle(cornerRadius: T.rMD).fill(T.program))
                .overlay(RoundedRectangle(cornerRadius: T.rMD).stroke(Color.white.opacity(0.25)))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .disabled(surface.preview == nil)
            .help("Take Next to Live (Space). They swap, so the camera that was live is left on Next, ready to frame.")

            VStack(alignment: .leading, spacing: 6) {
                row("Live", store.label(surface.program), T.program)
                row("Next", store.label(surface.preview), T.preview)
            }
            .padding(.horizontal, T.s3).padding(.vertical, T.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: T.rMD).fill(T.surfaceSunken))
            .overlay(RoundedRectangle(cornerRadius: T.rMD).stroke(T.line))

            Text("Shift and a number key puts a camera straight on Live. Churchfront Video only keeps this tally: set your switcher to the same camera.")
                .font(.sans(10)).foregroundStyle(T.inkSubtle).fixedSize(horizontal: false, vertical: true)
        }
    }

    func row(_ which: String, _ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(which.uppercased()).font(.sans(9, .bold)).tracking(0.8).foregroundStyle(T.inkSubtle).frame(width: 30, alignment: .leading)
            Text(name).font(.sans(15, .semibold)).lineLimit(1)
        }
    }
}

/// Turns auto tracking on and off for the camera on Next. On, it follows the person nearest
/// the middle; clicking someone on the Next picture follows them instead.
struct TrackButton: View {
    let camera: PTZCamera
    @ObservedObject var tracker = AutoTracker.shared
    @ObservedObject var cast = StageCast.shared
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let s = tracker.sessions[camera.id]
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if s != nil { tracker.stop(camera.id) } else { tracker.start(camera) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "figure.walk").font(.system(size: 12, weight: .bold))
                    LabelText(s == nil ? "Track" : "Tracking", size: 11)
                }
                .foregroundStyle(s == nil ? T.ink : T.onAction)
                .frame(maxWidth: .infinity).frame(height: 30)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: T.rSM).fill(s == nil ? Color.clear : T.accent))
                .overlay(RoundedRectangle(cornerRadius: T.rSM).stroke(s == nil ? T.lineStrong : T.accent))
            }
            .buttonStyle(PressStyle())
            .disabled(CameraPicture.of(camera, store) == nil)
            .help(s == nil ? "Follow the person in the middle of the shot. Or click someone on the Next picture. Moving the joystick stops tracking."
                           : "Stop following. Moving the joystick or recalling a shot also stops it.")
            if let s {
                // The follow shot: tap to reframe. The highlighted one is what it's framing to.
                HStack(spacing: 2) {
                    ForEach(ShotSize.allCases) { z in
                        Button { tracker.setSize(camera.id, z) } label: {
                            Text(z.short).font(.sans(11, .semibold))
                                .foregroundStyle(s.size == z ? T.onAction : T.inkMuted)
                                .frame(maxWidth: .infinity).frame(height: 24)
                                .background(RoundedRectangle(cornerRadius: T.rSM).fill(s.size == z ? T.accent : T.surfaceSunken))
                        }
                        .buttonStyle(PressStyle())
                        .help("Frame \(z.name.lowercased())")
                    }
                }
                // Follow speed, right here so it can be nudged during a service.
                TrackSpeedStepper()
                HeadroomStepper(size: s.size)
                Text([TrackingBadge.words(s.phase), s.person, s.phase == .following ? s.size.name : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.sans(11, .semibold))
                    .foregroundStyle(s.phase == .following ? T.accent : T.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Or click a person on Next").font(.sans(11)).foregroundStyle(T.inkSubtle)
                // People labelled in the stage scan can be followed by name, wherever they are in the shot.
                if !cast.names.isEmpty {
                    Menu {
                        ForEach(cast.names, id: \.self) { n in Button(n) { tracker.start(camera, person: n) } }
                    } label: {
                        Text("Follow by name").font(.sans(11, .semibold))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .disabled(CameraPicture.of(camera, store) == nil)
                    .help("Follow someone labelled in the stage scan")
                }
            }
        }
    }
}

/// Follow speed for tracking cameras, a step at a time. In the Frame panel for the camera on
/// Next, and over the Live picture while the camera on Live is tracking.
struct TrackSpeedStepper: View {
    @EnvironmentObject var store: ConfigStore
    /// Over a picture: white on a dark pill, sized to itself.
    var onVideo = false

    var body: some View {
        let speed = store.config.trackSpeed
        HStack(spacing: 4) {
            Text("Speed").font(.sans(11, onVideo ? .semibold : .regular)).foregroundStyle(onVideo ? .white : T.inkMuted)
            if !onVideo { Spacer(minLength: 0) }
            button("minus", -0.25, off: speed <= 0.5)
            Text(String(format: "%.2g×", speed)).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(onVideo ? .white : T.ink).frame(width: onVideo ? 36 : 26)
            button("plus", 0.25, off: speed >= 4)
        }
        .padding(.horizontal, onVideo ? 8 : 0).frame(height: onVideo ? 28 : nil)
        .background { if onVideo { Capsule().fill(Color.black.opacity(0.6)) } }
        .help("How quickly tracking cameras follow. Raise it if the camera falls behind, lower it if it overshoots.")
    }

    func button(_ icon: String, _ step: Double, off: Bool) -> some View {
        Button {
            store.update { $0.trackSpeed = min(4, max(0.5, (($0.trackSpeed + step) * 4).rounded() / 4)) }
        } label: {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(onVideo ? .white : T.ink)
                .frame(width: onVideo ? 24 : 22, height: 20)
                .background(RoundedRectangle(cornerRadius: T.rSM).fill(onVideo ? Color.white.opacity(0.18) : T.surfaceSunken))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(off).opacity(off ? 0.4 : 1)
    }
}

/// Headroom for a follow-shot size, a step at a time: moves where the eyes sit in the frame.
/// Shown as steps from the standard ("Std", "+1", "−2"). Changes every camera framing this size.
struct HeadroomStepper: View {
    @EnvironmentObject var store: ConfigStore
    let size: ShotSize

    static let step = 0.02
    static let range = 0.1...0.45

    /// Steps above (more room) or below (less) the standard eye line.
    static func steps(eyeLine: Double, standard: Double) -> Int { Int(((eyeLine - standard) / step).rounded()) }
    static func label(_ n: Int) -> String { n == 0 ? "Std" : (n > 0 ? "+\(n)" : "\u{2212}\(-n)") }

    var body: some View {
        let eye = size.eyeLine, std = size.standard.eyeLine ?? eye
        HStack(spacing: 4) {
            Text("Headroom").font(.sans(11)).foregroundStyle(T.inkMuted).lineLimit(1).fixedSize()
            Spacer(minLength: 0)
            button("minus", -1, off: eye <= Self.range.lowerBound + 0.001)
            Text(Self.label(Self.steps(eyeLine: eye, standard: std))).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(T.ink).frame(width: 26)
            button("plus", 1, off: eye >= Self.range.upperBound - 0.001)
        }
        .help("Space above the head on the \(size.name.lowercased()) shot. Minus gives less, plus gives more.")
        .contextMenu { Button("Back to standard") { set(std) } }
    }

    func set(_ v: Double) {
        store.update { c in
            var r = c.framing[size.rawValue] ?? FramingRule()
            let std = size.standard.eyeLine ?? v
            r.eyeLine = abs(v - std) < 0.001 ? nil : v
            c.framing[size.rawValue] = r == FramingRule() ? nil : r
        }
    }

    func button(_ icon: String, _ dir: Double, off: Bool) -> some View {
        Button {
            let v = min(Self.range.upperBound, max(Self.range.lowerBound, size.eyeLine + dir * Self.step))
            set((v * 100).rounded() / 100)
        } label: {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(T.ink)
                .frame(width: 22, height: 20)
                .background(RoundedRectangle(cornerRadius: T.rSM).fill(T.surfaceSunken))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(off).opacity(off ? 0.4 : 1)
    }
}

/// Shown on a monitor whose camera is tracking, with a button to stop it.
struct TrackingBadge: View {
    let phase: AutoTracker.Phase
    let stop: () -> Void

    static func words(_ p: AutoTracker.Phase?) -> String? {
        switch p {
        case .starting: return "Looking for someone"
        case .following: return "Following"
        case .searching: return "Lost sight, holding"
        case .lost: return "Lost them, looking"
        case nil: return nil
        }
    }

    var body: some View {
        Button(action: stop) {
            HStack(spacing: 6) {
                Image(systemName: "figure.walk").font(.system(size: 11, weight: .bold))
                Text(Self.words(phase)?.uppercased() ?? "").font(.sans(11, .bold)).tracking(0.8)
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(phase == .following ? T.onAction : .black)
            .padding(.horizontal, 8).frame(height: 24)
            .background(Capsule().fill(phase == .following ? T.accent : T.warning))
        }
        .buttonStyle(PressStyle())
        .help("Stop auto tracking")
    }
}
