import Foundation
import Combine

/// The two buses the booth keeps by hand.
///
/// A church with no switcher for Churchfront Video to read still needs to say which camera is
/// being framed and which one is on air: the volunteer taps a tile to put it on Next, and Take
/// moves it to Live. Tracking, the joystick, exposure and saved shots act on the camera on Next,
/// and the camera on Live is left alone so it can't be moved by accident.
///
/// A source is an input number from the setup file, the same number a camera carries. Nothing
/// is sent anywhere: this is the app's own tally, so the button on the wall or the other
/// switcher still has to be taken by the person.
final class Surface: ObservableObject {
    /// The source being framed (Next).
    @Published private(set) var preview: Int?
    /// The source that is on air now (Live).
    @Published private(set) var program: Int?

    func setPreview(_ input: Int?) {
        guard input != preview else { return }
        preview = input
    }

    /// Put a source straight on air, with nothing in between: Shift and its number key.
    func setProgram(_ input: Int?) {
        guard input != program else { return }
        program = input
    }

    /// Take Next to Live. They swap, as Cut does on a switcher, so the camera that was live is
    /// left on Next ready to be framed. With nothing live yet there is nothing to swap with, so
    /// Next stays where it is and the joystick keeps working.
    func take() {
        guard let next = preview else { return }
        preview = program ?? next
        program = next
    }

    func isLive(_ input: Int?) -> Bool { input != nil && input == program }
    func isNext(_ input: Int?) -> Bool { input != nil && input == preview }

    /// A source was taken out of the row in Setup: forget it rather than keep a stale tally.
    func forget(_ inputs: Set<Int>) {
        if let p = preview, inputs.contains(p) { preview = nil }
        if let p = program, inputs.contains(p) { program = nil }
    }
}
