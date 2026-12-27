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
    private var lastStep: [String: Task<Void, Never>] = [:]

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
    /// that save became. A cancelled autosave whose request is on its way is waited for too.
    func inOrder<Value: Sendable>(
        _ conversation: String,
        _ step: @escaping @MainActor () async -> Value
    ) async -> Value {
        let before = lastStep[conversation]
        let task = Task {
            await before?.value
            return await step()
        }
        lastStep[conversation] = Task { _ = await task.value }
        return await task.value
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
