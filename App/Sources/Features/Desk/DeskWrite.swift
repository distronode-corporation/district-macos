import DistrictL10n

/// What the Desk says of a write that is neither confirmed nor refused.
enum DeskWrite {
    /// The service's own sentence for a first try that is still being saved. It refuses the next
    /// one with this code, and an answer that names no saved row means the same.
    static var stillSaving: String {
        ApiErrorText.sentence(for: "ticket_opening") ?? ApiErrorText.unknown
    }
}
