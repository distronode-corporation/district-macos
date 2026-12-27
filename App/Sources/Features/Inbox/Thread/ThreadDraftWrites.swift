import DistrictData
import DistrictModel
import Foundation

/// The composer draft's writes: the debounced save, the blank-box delete and the
/// post-send delete, and what is said when one does not land.
///
/// ⚠️ A SIBLING FILE BECAUSE `ThreadModel.swift` IS AT THE 500-LINE `file_length`
/// CEILING `swiftlint --strict` ENFORCES, the reason `ThreadDraftFlush.swift` and
/// `ThreadDraftRestore.swift` exist. App is one module; nothing else calls these.
extension ThreadModel {
    /// The debounce's body.
    ///
    /// ⚠️ THE ATTACHMENTS AND THE SUBJECT ARE READ AT FIRE TIME, NOT AT EDIT TIME:
    /// an image attached, or a subject typed, during the debounce belongs on the
    /// draft the timer is about to write.
    ///
    /// ⛔ A BLANK BOX SENDS DELETE, NEVER A PUT WITH AN EMPTY BODY. The route answers
    /// 400 `empty_body` to the latter, deliberately, because a blank draft is the
    /// ABSENCE of one rather than an empty one, and a stored blank row would make
    /// the Inbox badge count a thread with nothing to restore. The two writes share
    /// one rate-limit bucket, so getting this wrong also burns a slot to be refused.
    ///
    /// ⚠️ INTERNAL RATHER THAN `private` FOR ``flushDraft()``; see ``autosaveTask``.
    func persistDraft(_ text: String) async {
        guard !Self.isBlank(text) else {
            await deleteDraft()
            return
        }
        let draft = sends.reply
        let subject = outgoingSubject
        // ⛔ WITH THE HELD IMAGES: a text-only channel must not erase them from the draft;
        // nor a save while the thread is re-read or could not be (``ThreadModel/composerMedia``,
        // which every content change keeps equal to what is shown).
        let mediaUrls = composerMedia.all
        await sends.keys.saved.inOrder(sends.conversation) {
            // ⛔ NEVER INTO THE DRAFTS OF WHOEVER SIGNED IN SINCE.
            guard sends.isCurrent else { return }
            // ⚠️ THE REQUEST IS A TASK OF ITS OWN: a send that succeeds cancels the autosave, and a
            // save on its way must still hear its revision, or the delete after it would not
            // know the row.
            let result = await Task {
                await inbox.saveDraft(
                    workspaceId: target.workspaceId,
                    threadKey: target.threadKey,
                    body: text,
                    subject: subject,
                    mediaUrls: mediaUrls
                )
            }.value
            guard sends.isCurrent else { return }
            let mark: DraftMark
            if case let .success(row?) = result {
                mark = .revision(row.updatedAt)
                sends.saved = []
                draftNotice = nil
            } else {
                // ⚠️ IT MAY HAVE LANDED ALL THE SAME.
                mark = .unanswered(body: text, subject: subject, mediaUrls: mediaUrls)
                draftNotice = Self.draftNotSaved
            }
            sends.saved.insert(mark)
            sends.keys.saved.note(draft, savedAs: mark, in: sends.conversation)
        }
    }

    /// Delete the saved draft this composer wrote or restored.
    ///
    /// ⛔ ONLY THAT ONE. The service keeps one draft per person and thread, so another window or
    /// device may have saved a newer one since, and a reply nobody here has seen may be stored.
    /// ⛔ AND ONLY FOR THE PERSON WHO WROTE IT: after a sign-out the same request would delete the
    /// next one's.
    ///
    /// ⚠️ READ AND COMPARED FIRST, BECAUSE THE ROUTE DELETES WITHOUT ASKING WHICH. A save from
    /// another device between the two requests is still lost; only the service can close that.
    ///
    /// - Returns: false when it may still be there.
    @discardableResult
    func deleteDraft(retrying: Bool = false) async -> Bool {
        await sends.keys.saved.inOrder(sends.conversation) {
            let gone = await deleteSavedRow()
            guard retrying, !gone else { return gone }
            return await deleteSavedRow()
        }
    }

    private func deleteSavedRow() async -> Bool {
        guard sends.isCurrent, !sends.saved.isEmpty else { return true }
        let stored = await inbox.draft(workspaceId: target.workspaceId, threadKey: target.threadKey)
        guard sends.isCurrent else { return true }
        if case let .success(row) = stored {
            _ = sends.keys.saved.draft(of: row, in: sends.conversation)
            let isOurs = row.map { !sends.saved.isDisjoint(with: DraftMark.of($0)) } ?? false
            guard isOurs else {
                sends.saved = []
                draftNotice = nil
                return true
            }
            if case .success = await inbox.deleteDraft(workspaceId: target.workspaceId, threadKey: target.threadKey) {
                sends.saved = []
                draftNotice = nil
                return true
            }
        }
        draftNotice = Self.draftNotSaved
        return false
    }

    /// ⛔ THE PENDING AUTOSAVE IS CANCELLED FIRST. Without this a debounce armed by
    /// the last keystroke fires AFTER the delete and re-creates the draft that was
    /// just sent, which is the duplicate-reply bug in slow motion.
    ///
    /// ⚠️ AND THE SERVER DRAFT IS DELETED, NOT LEFT TO EXPIRE. A draft that survives
    /// its own send is a message the operator sends twice on their next device.
    ///
    /// ⛔ ONLY WHILE THE BOX STILL HOLDS WHAT WAS SENT. Words that came meanwhile are another
    /// message, and so is the draft saved with them.
    func finishSend(_ attempt: SendAttempt) async {
        guard attempt.draft == sends.reply, outgoingMessage?.words == attempt.message.words else {
            if attempt.draft == sends.reply {
                sends.reply = sends.keys.draft(after: attempt)
            }
            await load()
            return
        }
        autosaveTask?.cancel()
        autosaveTask = nil
        adoptDraft("")
        sends.reply = UUID()
        // ⚠️ AND THE SUBJECT WITH IT, so the next reply on this thread re-derives
        // its own `Re:` from the message that has just been added rather than
        // inheriting the one that went out.
        adoptSubject("")
        // ⛔ RETRIED ONCE, THEN NAMED. See ``draftNotice``.
        if await !deleteDraft(retrying: true) {
            draftNotice = Self.sentDraftSurvived
        }
        guard sends.isCurrent else { return }
        let sent = attempt.message.mediaUrls
        // ⛔ ONLY WHAT WENT OUT IS CLEARED (max review, #99 and #95): held images stay, as their
        // sentence says, and so does one that landed mid-send. With no body they are not
        // stored (a blank draft is a DELETE); the next keystroke's autosave writes them back.
        let held = composerMedia.held
        composerMedia = ComposerMedia(
            attachments: composerMedia.attachments.filter { !sent.contains($0) },
            held: held,
            note: held.isEmpty ? nil : composerMedia.note
        )
        await load()
        seedSubjectIfNeeded()
    }

    static var draftNotSaved: String {
        InboxCopy.draftNotSavedWill
    }

    static var sentDraftSurvived: String {
        InboxCopy.sentSavedDraftCould
    }
}
