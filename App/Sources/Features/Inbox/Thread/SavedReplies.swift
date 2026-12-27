import DistrictModel
import Foundation

/// Which draft each saved reply holds, on this Mac and for the signed-in session.
///
/// ⛔ THE SERVICE'S ROW HAS NO ROOM FOR A DRAFT'S ID, and a reply restored in another window must
/// keep the key of a send whose answer was lost (``InboxSendKeys``). The row's revision says
/// whether it is still the one this Mac saved.
@MainActor
final class SavedReplies {
    private var drafts: [String: [DraftMark: UUID]] = [:]
    /// The conversations with a step running, and the steps waiting for it.
    private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]

    /// ⚠️ A KNOWN REVISION SETTLES EVERY SAVE THAT WENT UNANSWERED: this row is what they became.
    func note(_ draft: UUID, savedAs mark: DraftMark, in conversation: String) {
        if case .revision = mark {
            settle(conversation)
        }
        drafts[conversation, default: [:]][mark] = draft
    }

    /// The draft `row` holds, or nil when this Mac did not save it in this session.
    ///
    /// ⛔ AN UNANSWERED SAVE IS ASKED ABOUT ONCE. Kept longer, its words would claim a later
    /// draft that another device saved with the same ones, and that one would not be sent.
    func draft(of row: MessageDraft?, in conversation: String) -> UUID? {
        let found = row.flatMap { row in
            DraftMark.of(row).lazy.compactMap { self.drafts[conversation]?[$0] }.first
        }
        settle(conversation)
        if let row, let found {
            note(found, savedAs: .revision(row.updatedAt), in: conversation)
        }
        return found
    }

    private func settle(_ conversation: String) {
        drafts[conversation] = drafts[conversation]?.filter { mark, _ in
            if case .revision = mark {
                return true
            }
            return false
        }
    }

    /// Run `step` after every earlier one on this conversation's saved reply.
    ///
    /// ⚠️ A WINDOW THAT CLOSES IS STILL SAVING while the next one restores, which must find what
    /// that save became. With nothing to wait for, it runs at once.
    func inOrder<Value>(_ conversation: String, _ step: () async -> Value) async -> Value {
        if waiting[conversation] == nil {
            waiting[conversation] = []
        } else {
            await withCheckedContinuation { waiting[conversation]?.append($0) }
        }
        let value = await step()
        if waiting[conversation]?.isEmpty == false {
            waiting[conversation]?.removeFirst().resume()
        } else {
            waiting[conversation] = nil
        }
        return value
    }

    func forget() {
        drafts = [:]
    }
}

/// How a saved reply is recognised again.
enum DraftMark: Hashable {
    /// The service's `updatedAt` of the row.
    case revision(String)
    /// A save whose answer never came, so its revision is not known: exactly what it said.
    case unanswered([Data?])

    static func unanswered(body: String, subject: String?, mediaUrls: [String]) -> DraftMark {
        .unanswered(([body, subject] + mediaUrls).map { $0.map { Data($0.utf8) } })
    }

    /// What `row` is recognised by.
    static func of(_ row: MessageDraft) -> [DraftMark] {
        [.revision(row.updatedAt), .unanswered(body: row.body, subject: row.subject, mediaUrls: row.mediaUrls)]
    }
}
