import Foundation

/// Turns `ModelRecap`'s "you could downshift" read into a one-shot notification —
/// model choice moves both the bill and the limit (see `ModelRecap`'s doc
/// comment), so this is worth surfacing proactively rather than only when the
/// user happens to open the popover.
enum ModelDownshiftSuggestion {
    /// Turns it takes before their average output says anything about the work —
    /// it once fired on two.
    static let minTurns = 20

    /// Rising-edge state so the notification fires once per "episode" of the same
    /// dominant model being downshift-worthy, not every refresh tick. Re-arms when
    /// the dominant model changes, or when it's no longer downshift-worthy (a
    /// different model took over, its turns got heavier, or a new window started).
    struct State: Equatable {
        var model = ""
        var notified = false
    }

    /// Returns true exactly once when `verdict` newly carries a downshift
    /// suggestion — mutates `state` to track the rising edge. Stricter than the
    /// advice line, which offers the switch only "if the work is light": the
    /// notification says the turns were light, so they have to be.
    static func shouldNotify(_ verdict: ModelRecap.Verdict?, state: inout State) -> Bool {
        guard let verdict, verdict.downshiftTo != nil,
              verdict.intensity == .light, verdict.requests >= minTurns else { state = State(); return false }
        if state.model != verdict.model { state = State(model: verdict.model) }
        guard !state.notified else { return false }
        state.notified = true
        return true
    }
}
