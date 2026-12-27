import Foundation

/// The idempotency keys of writes that have not succeeded yet: a Desk ticket or reply.
///
/// ⚠️ An Inbox send has its own, ``InboxSendKeys``: its text outlives its screen.
///
/// ⛔ ONE KEY PER CONTENT, HOWEVER MANY ATTEMPTS. When a write reaches the service and its
/// answer is lost, only the same key lets the service see the next attempt as the same write.
/// Every failed content keeps its own key, so going back to an earlier text is still a retry.
/// ⛔ CHANGED CONTENT GETS A NEW KEY, and so does the next write after a success: a key kept
/// for them would make the service drop a different write as a repeat.
struct RetryKey<Content: Hashable> {
    private var pending: [Content: String] = [:]

    /// The key to send `content` with: the one its earlier attempts used, or a new one.
    ///
    /// ⛔ LOWERCASED, as the support form's key is: `uuidString` is uppercase.
    mutating func key(for content: Content) -> String {
        if let key = pending[content] {
            return key
        }
        let key = UUID().uuidString.lowercased()
        pending[content] = key
        return key
    }

    /// `content` was written, so the next write is new even when it says the same.
    ///
    /// ⛔ THIS CONTENT ONLY. Another one that failed may have been written too, and still
    /// needs its key.
    mutating func succeeded(_ content: Content) {
        pending[content] = nil
    }

    /// The draft is over (its form was closed, its box emptied), so whatever is written next is
    /// new, except for `content`: a write still on its way, whose answer can yet be lost.
    mutating func draftEnded(sending content: Content?) {
        pending = pending.filter { $0.key == content }
    }
}
