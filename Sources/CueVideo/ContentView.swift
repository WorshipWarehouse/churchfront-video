import SwiftUI
import CueCameras

struct ContentView: View {
    @EnvironmentObject var booth: Booth

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            Rectangle().fill(T.line).frame(height: 1)
            if booth.view == .engineer {
                EngineerView()
                    .overlay(alignment: .top) { ConfigBanner() }
            } else {
                VolunteerView()
                    .overlay(alignment: .top) { ConfigBanner() }
            }
        }
        .background(T.bg)
        .foregroundStyle(T.ink)
        .tint(T.accent)
        // Windows opened by Claude through the show_window tool.
        .onReceive(NotificationCenter.default.publisher(for: .cueVideoShowWindow)) { n in
            switch n.object as? String {
            case "setup": booth.show(.setup)
            case "scan": booth.show(.scan)
            case "status": booth.show(.status)
            case "engineer": booth.view = .engineer
            default: booth.view = .operate
            }
            NSApp.windows.first { $0.title == Booth.mainWindowTitle }?.makeKeyAndOrderFront(nil)
        }
    }
}

/// The one bar across the top: the page tabs, what's Live and Next, whether the cameras are
/// answering, and small live pictures of the two buses.
struct TopBar: View {
    static let height: CGFloat = 68
    @EnvironmentObject var ptz: PTZController

    var body: some View {
        HStack(spacing: T.s3) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26).padding(.leading, 68)
                .help("Churchfront Video")
            PageTabs()
            SurfacePill()
            let down = ptz.cameras.filter { !$0.host.isEmpty && !ptz.online.contains($0.id) }
            let waiting = ptz.cameras.filter { ptz.online.contains($0.id) && !ptz.hasControl($0) }
            let problem = (down.isEmpty ? [] : ["\(down.map(\.name).joined(separator: ", ")) not answering"])
                + (waiting.isEmpty ? [] : ["\(waiting.map(\.name).joined(separator: ", ")) waiting for control"])
            if !problem.isEmpty {
                Text(problem.joined(separator: " · ")).font(.sans(12, .semibold)).foregroundStyle(T.warning).lineLimit(1)
                    .help("Canon cameras take commands from one controller at a time. A logged-in session, like the camera's own web page, outranks Churchfront Video.")
            }
            Spacer(minLength: T.s2)
            TopMonitors()
        }
        .padding(.horizontal, T.s3)
        .frame(height: TopBar.height)
        .background(T.toolbar)
    }
}

/// What's on air and what's being framed, in the top bar. There is no switcher to read these
/// from, so this is the booth's own tally: a camera goes on Next when its tile is tapped, and
/// on Live when Take is pressed.
struct SurfacePill: View {
    @EnvironmentObject var surface: Surface
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: T.s2) {
            HStack(spacing: 5) {
                Circle().fill(surface.program == nil ? T.lineStrong : T.program).frame(width: 7, height: 7)
                Text(surface.program == nil ? "Nothing live" : store.label(surface.program)).font(.sans(11, .semibold)).lineLimit(1)
            }
            Text("·").font(.sans(11)).foregroundStyle(T.inkSubtle)
            HStack(spacing: 5) {
                Circle().fill(surface.preview == nil ? T.lineStrong : T.preview).frame(width: 7, height: 7)
                Text(surface.preview == nil ? "Nothing on Next" : store.label(surface.preview)).font(.sans(11)).foregroundStyle(T.inkMuted).lineLimit(1)
            }
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: T.rSM).fill(T.surfaceSunken))
        .overlay(RoundedRectangle(cornerRadius: T.rSM).stroke(T.line))
        .help("Live is what the congregation is watching; Next is the camera the joystick, shots and exposure act on. Take swaps them.")
    }
}

/// Operate, then the other pages. Space, Return and the number keys only work on Operate.
struct PageTabs: View {
    @EnvironmentObject var booth: Booth

    var body: some View {
        // Tabs in the CueScreens manner: caps labels, the one you're on in accent with a line under it.
        HStack(spacing: T.s4) {
            tab("Operate", "slider.horizontal.3", "The booth screen: pick, frame, take (⌘1)", on: booth.view == .operate) { booth.view = .operate }
            ForEach(EngineerSection.allCases) { s in
                tab(s.title, s.icon, s.note + ". Space, Return and the number keys do nothing here, so they can't change what's live.",
                    on: booth.view == .engineer && booth.section == s) { booth.show(s) }
            }
        }
        .fixedSize()
    }

    private func tab(_ title: String, _ icon: String, _ help: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                LabelText(title, size: 11)
            }
            .foregroundStyle(on ? T.accent : T.inkMuted)
            .frame(height: TopBar.height)
            .overlay(alignment: .bottom) { Rectangle().fill(on ? T.accent : .clear).frame(height: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Small live pictures of Live and Next in the top bar, on every page but Operate, which has
/// them large.
struct TopMonitors: View {
    @EnvironmentObject var booth: Booth
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var surface: Surface

    var body: some View {
        if booth.view != .operate {
            HStack(alignment: .top, spacing: T.s2) {
                monitor(surface.program, caption: store.label(surface.program), tag: ("Live", T.program, .white),
                        help: "Live now. Click to go to Operate.") { booth.view = .operate }
                monitor(surface.preview, caption: store.label(surface.preview), tag: ("Next", T.preview, T.onAction),
                        help: "On Next. Click to go to Operate.") { booth.view = .operate }
            }
        }
    }

    private func monitor(_ input: Int?, caption: String, tag: (String, Color, Color), help: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 2) {
                ZStack(alignment: .topLeading) {
                    MiniSource(input: input)
                    if !hasPicture(input) {
                        Text(store.label(input)).font(.sans(9, .semibold)).foregroundStyle(T.inkMuted)
                            .lineLimit(1).minimumScaleFactor(0.7).padding(3).padding(.top, 14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    Tag(text: tag.0, color: tag.1, ink: tag.2).padding(2)
                }
                .frame(width: 71, height: 40)
                .clipShape(Rectangle())
                .overlay(Rectangle().stroke(tag.1, lineWidth: tag.0 == "Live" ? 2 : 1))
                Text(caption).font(.sans(10, .medium)).foregroundStyle(T.inkMuted).lineLimit(1).frame(width: 71)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func hasPicture(_ input: Int?) -> Bool {
        guard let input else { return false }
        if let cam = store.camera(on: input), CameraPicture.of(cam, store) != nil { return true }
        return store.ndi(input) != nil
    }
}

/// The picture for a source, small: the camera's own preview or its NDI feed, else nothing.
struct MiniSource: View {
    @EnvironmentObject var store: ConfigStore
    let input: Int?

    var body: some View {
        if let input, let cam = store.camera(on: input), CameraPicture.of(cam, store) != nil {
            CameraVideo(camera: cam).id(cam.id)
        } else if let n = store.ndi(input) {
            NDIVideo(source: n).id(n)
        } else {
            T.surfaceSunken
        }
    }
}

/// Tells the booth when the setup file has a mistake in it, on the main screen and not only in Setup.
struct ConfigBanner: View {
    @EnvironmentObject var store: ConfigStore
    var body: some View {
        if store.fileError != nil {
            Text("The setup file has a mistake in it, so Churchfront Video is using the last good setup. Details are in Setup (⌘,).")
                .font(.sans(13, .semibold)).foregroundStyle(T.onAction)
                .padding(.horizontal, T.s4).padding(.vertical, T.s2)
                .background(Capsule().fill(T.warning)).padding(.top, T.s3)
        }
    }
}
