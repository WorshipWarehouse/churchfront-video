import Foundation
import Combine
import CueCameras

/// One tile in the operator's source row: a source slot, with an optional friendlier name.
/// A camera appears on this slot when its `input` names it.
struct VolunteerSource: Codable, Hashable, Identifiable {
    var input: Int
    var label: String?
    /// An NDI source showing what this slot carries, for its tile and the Next and Live
    /// pictures, on a camera that doesn't send its own preview. Cameras with their own
    /// picture (Canon) show that instead.
    var ndi: String?
    var id: Int { input }
}

/// How a follow shot is framed. Any part left out uses the built-in standard. Measured as a
/// share of the frame: eyeLine down from the top (0.29), scale is eyes to shoulders against
/// frame height (bigger is tighter), leadRoom the offset toward where they face or walk,
/// deadX and deadY how far they can drift before the camera moves.
struct FramingRule: Codable, Hashable {
    var eyeLine: Double?
    var scale: Double?
    var leadRoom: Double?
    var deadX: Double?
    var deadY: Double?

    func merged(_ o: FramingRule?) -> FramingRule {
        guard let o else { return self }
        return FramingRule(eyeLine: o.eyeLine ?? eyeLine, scale: o.scale ?? scale, leadRoom: o.leadRoom ?? leadRoom,
                           deadX: o.deadX ?? deadX, deadY: o.deadY ?? deadY)
    }
}

/// Tracking response, for tuning while it runs. Any left out use the built-in values.
/// correction: pull toward the framing mark (1.2); latency: how far behind the preview picture
/// runs, in seconds (0.45); walkThreshold: how fast (frames a second) counts as walking (0.12);
/// zoomThreshold: how wrong the size must look before zooming, as a log ratio (0.3, about a third);
/// zoomWait: seconds it must stay wrong first (1.5).
struct TrackTuning: Codable, Hashable {
    var correction: Double?
    var latency: Double?
    var walkThreshold: Double?
    var zoomThreshold: Double?
    var zoomWait: Double?
}

/// How CueVideo is set up, kept as plain JSON so a person or Claude can read and edit it:
/// ~/Library/Application Support/CueVideo/config.json. Every field is optional when
/// written by hand.
///
///     {
///       "sources": [ { "input": 1, "label": "Cam 1" }, { "input": 2, "label": "Graphics", "ndi": "PTZOPTICS (Camera)" } ],
///       "cameras": [ { "name": "Cam 1", "host": "192.168.1.91", "proto": "canonXC", "input": 1 } ],
///       "trackSpeed": 1, "ptzSpeed": 1, "trackTilt": true, "trackZoom": true
///     }
///
/// `input` is a tile in the operator's row; a camera and a source with the same number are
/// the same picture. `ndi` names an NDI source exactly as it appears on the network (Setup
/// lists them). `proto` is canonXC (Canon HTTP), sonyUDP (VISCA over IP, UDP 52381) or
/// rawTCP (VISCA over TCP 5678).
struct CueConfig: Codable, Equatable {
    /// The operator's source row, left to right. Sources not listed stay out of their way.
    var sources: [VolunteerSource] = []
    var cameras: [PTZCamera] = []
    /// Auto tracking: how quickly cameras follow, 0.5 (gentle) to 4 (quick), and whether they tilt too.
    var trackSpeed = 1.0
    /// Overall speed of manual camera control (joystick, zoom, arrow keys), 0.25 to 2.
    var ptzSpeed = 1.0
    var trackTilt = true
    /// Auto tracking zooms to hold the shot size (shoulders, waist or full length) as people
    /// move nearer or farther. Off: zoom is left entirely to the volunteer.
    var trackZoom = true
    /// Changes to the follow-shot framing, by size: "shoulders", "waist", "full".
    var framing: [String: FramingRule] = [:]
    var trackTuning = TrackTuning()

    init() {}

    private enum Keys: String, CodingKey { case sources, cameras, trackSpeed, ptzSpeed, trackTilt, trackZoom, framing, trackTuning }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        sources = try c.decodeIfPresent([VolunteerSource].self, forKey: .sources) ?? []
        cameras = try c.decodeIfPresent([PTZCamera].self, forKey: .cameras) ?? []
        trackSpeed = min(4, max(0.5, try c.decodeIfPresent(Double.self, forKey: .trackSpeed) ?? 1))
        ptzSpeed = min(2, max(0.25, try c.decodeIfPresent(Double.self, forKey: .ptzSpeed) ?? 1))
        trackTilt = try c.decodeIfPresent(Bool.self, forKey: .trackTilt) ?? true
        trackZoom = try c.decodeIfPresent(Bool.self, forKey: .trackZoom) ?? true
        framing = try c.decodeIfPresent([String: FramingRule].self, forKey: .framing) ?? [:]
        trackTuning = try c.decodeIfPresent(TrackTuning.self, forKey: .trackTuning) ?? TrackTuning()
    }
}

/// Keeps the config file and the running app in step: edits to the file are picked up
/// within a second, and changes made in the app are written back to the file.
final class ConfigStore: ObservableObject {
    @Published private(set) var config = CueConfig()
    /// Why the file couldn't be read, if it couldn't. The app keeps running on the last good setup.
    @Published private(set) var fileError: String?
    @Published private(set) var loadedAt: Date?

    let url: URL
    /// Self-tests (any CUEVIDEO_ environment setting) bring their own cameras; they must never
    /// be written over the real setup.
    let readOnly: Bool
    private var lastModified: Date?
    /// True while config.json is on disk but couldn't be read (a typing mistake in it). The
    /// app never writes over a file in that state without setting a copy of it aside first.
    private var unreadable = false
    /// A copy of the last setup that loaded or saved cleanly, beside config.json. If
    /// config.json can't be read when CueVideo opens, it runs on this instead of on nothing.
    private var lastGoodURL: URL { url.deletingLastPathComponent().appendingPathComponent("config.last-good.json") }
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()
    private weak var booth: Booth?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appendingPathComponent("CueVideo", isDirectory: true).appendingPathComponent("config.json")
        readOnly = ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("CUEVIDEO_") }
    }

    func attach(_ booth: Booth) {
        self.booth = booth
        if let c = read() {
            config = c
        } else if fileError == nil {
            config = migrated(booth)
            write()
        } else if let data = try? Data(contentsOf: lastGoodURL), let c = try? JSONDecoder().decode(CueConfig.self, from: data) {
            // config.json has a mistake in it: open on the last setup that worked, and say so.
            config = c
        }
        apply()
        // Cameras edited in the app go back to the file.
        booth.ptz.$cameras.dropFirst().receive(on: RunLoop.main).sink { [weak self] cams in
            self?.update { $0.cameras = cams }
        }.store(in: &bag)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    /// Change the setup from the app. Writes the file and applies what changed.
    func update(_ change: (inout CueConfig) -> Void) {
        var c = config
        change(&c)
        guard c != config else { return }
        config = c
        write()
        apply()
    }

    /// The operator's row: the configured sources, or every camera until the row is set up.
    func volunteerSources() -> [VolunteerSource] {
        if !config.sources.isEmpty { return config.sources }
        return config.cameras.compactMap(\.input).map { VolunteerSource(input: $0) }
    }

    /// The NDI picture set for a source, if any.
    func ndi(_ input: Int?) -> String? {
        guard let input, let n = config.sources.first(where: { $0.input == input })?.ndi, !n.isEmpty else { return nil }
        return n
    }

    /// What a source is called: its own label, else the camera on it, else its number.
    func label(_ input: Int?) -> String {
        guard let input else { return "Nothing" }
        if let l = config.sources.first(where: { $0.input == input })?.label, !l.isEmpty { return l }
        if let cam = config.cameras.first(where: { $0.input == input }), !cam.name.isEmpty { return cam.name }
        return "Input \(input)"
    }

    /// The camera on a source slot, if there is one.
    func camera(on input: Int?) -> PTZCamera? {
        guard let input else { return nil }
        return config.cameras.first { $0.input == input && !$0.host.isEmpty }
    }

    // MARK: Private

    private func apply() {
        guard let b = booth else { return }
        b.ptz.manualSpeed = config.ptzSpeed
        if b.ptz.cameras != config.cameras { b.ptz.cameras = config.cameras }
        // Next and Live only mean something for sources that are still in the row.
        let sources = volunteerSources().map(\.input)
        let known = Set(sources)
        var gone = Set<Int>()
        if let p = b.surface.preview, !known.contains(p) { gone.insert(p) }
        if let p = b.surface.program, !known.contains(p) { gone.insert(p) }
        if !gone.isEmpty { b.surface.forget(gone) }
        // Opening the app on nothing would leave the joystick and tracking with no camera.
        if b.surface.preview == nil, let first = sources.first { b.surface.setPreview(first) }
    }

    private func poll() {
        let mod = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard mod != lastModified else { return }
        if let c = read(), c != config {
            config = c
            apply()
        }
    }

    private func read() -> CueConfig? {
        lastModified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            let c = try JSONDecoder().decode(CueConfig.self, from: data)
            fileError = nil
            unreadable = false
            loadedAt = Date()
            keepLastGood(c, data)
            return c
        } catch {
            fileError = Self.explain(error)
            unreadable = true
            return nil
        }
    }

    private func write() {
        guard !readOnly else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? enc.encode(config) else { return }
        if let old = try? Data(contentsOf: url), old == data { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            if unreadable {
                // The file on disk has a mistake in it and may hold work that isn't in the
                // app. Keep it under another name before saving over it; if that fails,
                // leave it alone.
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = "yyyyMMdd-HHmmss"
                let aside = url.deletingLastPathComponent().appendingPathComponent("config.unreadable-\(f.string(from: Date())).json")
                try FileManager.default.copyItem(at: url, to: aside)
                unreadable = false
            }
            try data.write(to: url, options: .atomic)
            lastModified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            fileError = nil
            keepLastGood(config, data)
        } catch {
            fileError = "Couldn't save the setup: \(error.localizedDescription)"
        }
    }

    /// Remembers a setup that loaded or saved cleanly (never an empty one, and never during self-tests).
    private func keepLastGood(_ c: CueConfig, _ data: Data) {
        guard !readOnly, c != CueConfig() else { return }
        if let old = try? Data(contentsOf: lastGoodURL), old == data { return }
        try? data.write(to: lastGoodURL, options: .atomic)
    }

    /// First run with a config file: carry over the cameras earlier versions kept in the app's preferences.
    private func migrated(_ b: Booth) -> CueConfig {
        var c = CueConfig()
        c.cameras = b.ptz.cameras
        return c
    }

    private static func explain(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return error.localizedDescription }
        func path(_ p: [CodingKey]) -> String { p.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined() }
        switch e {
        case .dataCorrupted(let ctx): return "Not valid JSON: \(ctx.underlyingError?.localizedDescription ?? ctx.debugDescription)"
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx): return "Wrong value at \(path(ctx.codingPath)): \(ctx.debugDescription)"
        case .keyNotFound(let k, let ctx): return "Missing \(k.stringValue) at \(path(ctx.codingPath))"
        @unknown default: return error.localizedDescription
        }
    }
}
