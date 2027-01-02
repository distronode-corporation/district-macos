import Foundation

/// Whether this Mac is in a position to answer at all.
///
/// ⛔ THREE STATES, NOT A `Bool`, BECAUSE AN ANSWER FROM THE NOTIFICATION OF A CLOSED
/// APP ARRIVES BEFORE THE SESSION GATE HAS RESOLVED. ``unknown`` is the ordinary
/// state for the first moments of that launch: the ring stands, and the answer is
/// only refused once the gate says there is nothing to answer WITH. A `Bool`
/// defaulting to false would end that ring before anyone could reach it.
///
/// ⛔ ``AuthPhase/unavailable(_:)`` IS ``unknown``, NOT ``unusable``. That phase means "we could
/// not check" (a locked Keychain, a throttled refresh, no network yet), and the session is
/// intact. It also lasts: nothing asks again until somebody presses Try again. Taken for "no
/// session", it would end the ring an Answer in Notification Center opened the app for, the
/// call it had just answered, and every later one. The answer asks for the session itself, and
/// says so when it cannot be had.
enum IncomingCallSession: Equatable {
    case unknown
    case usable
    case unusable
}
