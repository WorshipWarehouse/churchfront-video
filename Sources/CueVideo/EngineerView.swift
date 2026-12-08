import SwiftUI
import CueCameras

/// What the main window shows: Operate, the booth volunteer's screen (Next and Live on top,
/// shots, camera control and the take button below), or one of the other pages. Take and the
/// camera keys only work on Operate.
enum AppView: String {
    case operate, engineer
}

/// The pages after Operate, as tabs in the top bar.
enum EngineerSection: String, CaseIterable, Identifiable {
    case scan, setup, status
    var id: String { rawValue }

    var title: String {
        switch self {
        case .scan: return "Stage scan"
        case .setup: return "Setup"
        case .status: return "Status"
        }
    }
    var note: String {
        switch self {
        case .scan: return "People, labels, shots"
        case .setup: return "Sources and cameras"
        case .status: return "Connections and setup"
        }
    }
    var icon: String {
        switch self {
        case .scan: return "person.2.crop.square.stack"
        case .setup: return "gearshape"
        case .status: return "waveform.path.ecg"
        }
    }
}

/// A page other than Operate: stage scan, setup or status. The tabs that choose it, and
/// what's on air, are in the bar across the top of the window.
struct EngineerView: View {
    @EnvironmentObject var booth: Booth

    var body: some View {
        page.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(T.bg)
    }

    @ViewBuilder private var page: some View {
        switch booth.section {
        case .scan: StageScanWindow()
        case .setup: SetupTab()
        case .status: StatusTab()
        }
    }
}
