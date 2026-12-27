@testable import DistrictMac
import DistrictModel
import DistrictNetwork
import Foundation
import XCTest

/// One id per draft: which key a send carries, and which draft an answer may end.
///
/// ⛔ AGAINST A SERVICE THAT REMEMBERS, not a script: ``FakeInboxService`` delivers a key once,
/// refuses it for other bytes, and holds one saved draft per person. What a customer received is
/// what each test counts.
@MainActor
final class InboxDraftIdentityTests: XCTestCase {
    // MARK: - Two windows

    /// ⛔ THE SAME WORDS IN TWO WINDOWS ARE TWO MESSAGES. With one key for both, the second is
    /// answered with the first and cleared, and never goes out.
    func testTheSameWordsInTwoWindowsAreTwoMessages() async {
        let service = FakeInboxService()
        let container = await service.container()
        let first = await Self.thread(container)
        let second = await Self.thread(container)
        first.composerTextChanged("OK")
        second.composerTextChanged("OK")

        service.lose(.post, "/messages/send")
        await first.send()
        XCTAssertEqual(first.composerText, "OK", "its answer was lost")
        await second.send()
        XCTAssertEqual(second.composerText, "")
        XCTAssertEqual(service.delivered, ["OK", "OK"])

        await first.send()
        XCTAssertEqual(first.composerText, "")
        XCTAssertEqual(service.delivered, ["OK", "OK"], "the first is still the first")
    }

    /// ⛔ BOTH SHOW ONE DRAFT once the second has restored it, so it goes out once whichever sends.
    func testADraftOpenInTwoWindowsIsSentOnce() async {
        let service = FakeInboxService()
        let container = await service.container()
        let first = await Self.thread(container)
        first.composerTextChanged("On my way.")
        await first.flushDraft()
        service.lose(.post, "/messages/send")
        await first.send()
        let second = await Self.thread(container)
        XCTAssertEqual(second.composerText, "On my way.")

        await second.send()
        XCTAssertNil(service.savedBody)
        await first.send()

        XCTAssertEqual(service.delivered, ["On my way."])
        XCTAssertEqual(first.composerText, "")
        XCTAssertEqual(second.composerText, "")
    }

    // MARK: - The exact bytes

    /// ⛔ SWIFT CALLS BOTH SPELLINGS OF "é" EQUAL, and the service refuses a key for other bytes:
    /// Send would be refused for good.
    func testTheOtherSpellingOfAnAccentIsAnotherMessage() async {
        let composed = "Le caf\u{E9} est pr\u{EA}t."
        let decomposed = composed.decomposedStringWithCanonicalMapping
        XCTAssertEqual(composed, decomposed)
        let service = FakeInboxService()
        let model = await Self.thread(service.container())
        service.lose(.post, "/messages/send")
        model.composerTextChanged(composed)
        await model.send()
        model.composerTextChanged(decomposed)
        await model.send()

        XCTAssertEqual(model.composerText, "")
        XCTAssertEqual(service.delivered.map { Array($0.utf8) }, [Array(composed.utf8), Array(decomposed.utf8)])
    }

    // MARK: - A restored draft

    /// ⛔ THE WINDOW CLOSED, THE DRAFT CAME BACK IN ANOTHER, AND AN OLDER REPLY WENT OUT MEANWHILE.
    /// The restored draft still has its key, so it goes out once.
    func testARestoredDraftKeepsItsKeyWhenAnOlderReplyIsAnswered() async {
        let service = FakeInboxService()
        let container = await service.container()
        let older = await Self.thread(container)
        older.composerTextChanged("We are open today.")
        let gate = service.hold(.post, "/messages/send")
        let sending = Task { await older.send() }
        await waitUntil { service.count(.post, "/messages/send") == 1 }

        var closed: ThreadModel? = await Self.thread(container)
        closed?.composerTextChanged("On my way.")
        await closed?.flushDraft()
        service.lose(.post, "/messages/send")
        await closed?.send()
        closed = nil
        let restored = await Self.thread(container)
        XCTAssertEqual(restored.composerText, "On my way.")

        gate.open()
        await sending.value
        XCTAssertEqual(older.composerText, "")
        XCTAssertEqual(service.savedBody, "On my way.", "the older reply's answer leaves this draft")
        await restored.send()

        XCTAssertEqual(service.delivered.sorted(), ["On my way.", "We are open today."])
        XCTAssertEqual(restored.composerText, "")
    }

    /// The closing window is still saving when the next one opens: the restore waits for it.
    func testARestoreWaitsForTheClosingWindowsSave() async {
        let service = FakeInboxService()
        let container = await service.container()
        let closing = await Self.thread(container)
        closing.composerTextChanged("On my way.")
        service.lose(.post, "/messages/send")
        await closing.send()
        let gate = service.hold(.put, "/messages/drafts")
        let saving = Task { await closing.flushDraft() }
        await waitUntil { service.count(.put, "/messages/drafts") == 1 }

        let opening = Task { await Self.thread(container) }
        for _ in 1 ... 50 {
            await Task.yield()
        }
        gate.open()
        await saving.value
        let restored = await opening.value
        XCTAssertEqual(restored.composerText, "On my way.")
        await restored.send()

        XCTAssertEqual(service.delivered, ["On my way."])
    }

    /// A draft another device saved is another draft, even with the same words.
    func testADraftFromAnotherDeviceIsANewMessage() async {
        let service = FakeInboxService()
        let container = await service.container()
        let model = await Self.thread(container)
        model.composerTextChanged("OK")
        await model.flushDraft()
        service.lose(.post, "/messages/send")
        await model.send()
        service.saveElsewhere("OK")

        let restored = await Self.thread(container)
        await restored.send()

        XCTAssertEqual(service.delivered, ["OK", "OK"])
    }

    // MARK: - What an answer may end

    /// ⛔ THE SERVICE KEEPS ONE DRAFT PER PERSON AND THREAD. The first window's reply went out, and
    /// what is saved is the second window's.
    func testASentReplyLeavesTheDraftAnotherWindowSaved() async {
        let service = FakeInboxService()
        let container = await service.container()
        let first = await Self.thread(container)
        let second = await Self.thread(container)
        first.composerTextChanged("On my way.")
        await first.flushDraft()
        second.composerTextChanged("We close at five.")
        await second.flushDraft()

        await first.send()

        XCTAssertEqual(first.composerText, "")
        XCTAssertEqual(service.savedBody, "We close at five.")
    }

    func testAnEmptiedBoxLeavesTheDraftAnotherWindowSaved() async {
        let service = FakeInboxService()
        let container = await service.container()
        let first = await Self.thread(container)
        let second = await Self.thread(container)
        first.composerTextChanged("On my way.")
        await first.flushDraft()
        second.composerTextChanged("We close at five.")
        await second.flushDraft()

        first.composerTextChanged("")
        await first.flushDraft()

        XCTAssertEqual(service.savedBody, "We close at five.")
    }

    /// ⛔ THE RETRIED DELETE MUST NOT RUN AS THE NEXT PERSON. The first one failed while the
    /// account changed.
    func testARetriedDeleteLeavesTheNextPersonsDraft() async {
        let service = FakeInboxService()
        let container = await service.container()
        let model = await Self.thread(container)
        model.composerTextChanged("On my way.")
        await model.flushDraft()
        service.refuse(.delete, "/messages/drafts")
        let gate = service.hold(.delete, "/messages/drafts")
        let sending = Task { await model.send() }
        await waitUntil { service.count(.delete, "/messages/drafts") == 1 }

        await Self.session(container).signOut()
        await FakeInboxService.signIn(container, as: "second")
        service.saveElsewhere("The second person's reply", by: "second")
        gate.open()
        await sending.value

        XCTAssertEqual(service.count(.delete, "/messages/drafts"), 1)
        XCTAssertEqual(service.savedBody(of: "second"), "The second person's reply")
    }

    /// ⛔ NOR DOES A SAVE THAT WAS WAITING when the account changed.
    func testASaveThatWaitedIsNotMadeAsTheNextPerson() async {
        let service = FakeInboxService()
        let container = await service.container()
        let model = await Self.thread(container)
        model.composerTextChanged("On my way.")

        await Self.session(container).signOut()
        await FakeInboxService.signIn(container, as: "second")
        await model.flushDraft()

        XCTAssertNil(service.savedBody(of: "second"))
    }

    /// ⛔ WORDS THAT CAME WHILE IT WAS SENT ARE ANOTHER MESSAGE: they stay, saved, and go out.
    func testWordsThatCameWhileAReplyWasSentStay() async {
        let service = FakeInboxService()
        let model = await Self.thread(service.container())
        model.composerTextChanged("On my way.")
        let gate = service.hold(.post, "/messages/send")
        let sending = Task { await model.send() }
        await waitUntil { service.count(.post, "/messages/send") == 1 }
        model.composerTextChanged("See you at nine.")
        await model.flushDraft()
        gate.open()
        await sending.value

        XCTAssertEqual(model.composerText, "See you at nine.")
        XCTAssertEqual(service.savedBody, "See you at nine.")
        // The first message's words are free again: what is typed now is new.
        model.composerTextChanged("On my way.")
        await model.send()
        XCTAssertEqual(service.delivered, ["On my way.", "On my way."])
        XCTAssertNil(service.savedBody, "its own saved draft goes with it")
    }

    /// ⛔ THE AUTOSAVE IS ON ITS WAY WHEN THE REPLY GOES OUT. The delete waits for it; ahead of it,
    /// the save would bring back what was just sent.
    func testAReplySentWhileItsDraftIsSavedLeavesNoDraft() async {
        let service = FakeInboxService()
        let model = await Self.thread(service.container())
        model.composerTextChanged("On my way.")
        let gate = service.hold(.put, "/messages/drafts")
        model.autosaveTask?.cancel()
        let saving = Task { await model.persistDraft("On my way.") }
        model.autosaveTask = saving
        await waitUntil { service.count(.put, "/messages/drafts") == 1 }

        let sending = Task { await model.send() }
        await waitUntil { model.composerText.isEmpty }
        gate.open()
        await sending.value
        await saving.value

        XCTAssertEqual(service.delivered, ["On my way."])
        XCTAssertNil(service.savedBody)
    }

    /// A save that landed although its answer was lost is still this composer's: it goes with the
    /// reply, and would otherwise come back to be sent a second time.
    func testASaveWhoseAnswerWasLostGoesWithTheReply() async {
        let service = FakeInboxService()
        let model = await Self.thread(service.container())
        model.composerTextChanged("On my way.")
        service.lose(.put, "/messages/drafts")
        await model.flushDraft()
        XCTAssertEqual(model.draftNotice, ThreadModel.draftNotSaved)
        XCTAssertEqual(service.savedBody, "On my way.")

        await model.send()

        XCTAssertNil(service.savedBody)
        XCTAssertNil(model.draftNotice)
    }

    /// ⛔ AND IT CLAIMS NOTHING LATER: the same words from another device are a new message.
    func testALostSaveClaimsNoLaterDraft() async {
        let service = FakeInboxService()
        let container = await service.container()
        let model = await Self.thread(container)
        model.composerTextChanged("OK")
        service.lose(.put, "/messages/drafts")
        await model.flushDraft()
        await model.send()
        service.saveElsewhere("OK")

        let restored = await Self.thread(container)
        XCTAssertEqual(restored.composerText, "OK")
        await restored.send()

        XCTAssertEqual(service.delivered, ["OK", "OK"])
    }

    /// The window closed after a save whose answer was lost: its draft is known again all the same.
    func testARestoredDraftIsKnownAfterALostSave() async {
        let service = FakeInboxService()
        let container = await service.container()
        let closing = await Self.thread(container)
        closing.composerTextChanged("On my way.")
        service.lose(.post, "/messages/send")
        await closing.send()
        service.lose(.put, "/messages/drafts")
        await closing.flushDraft()

        let restored = await Self.thread(container)
        await restored.send()

        XCTAssertEqual(restored.composerText, "")
        XCTAssertEqual(service.delivered, ["On my way."])
    }

    // MARK: - The question

    /// ⛔ THE BOX CHANGED UNDER THE QUESTION, by a generated reply that arrived late. The question
    /// closes, and its answer sends nothing.
    func testTheQuestionSendsOnlyTheWordsItAskedAbout() async throws {
        let service = FakeInboxService()
        let model = await Self.thread(service.container())
        model.composerTextChanged("On my way.")
        let gate = service.hold(.post, "/messages/draft")
        let generating = Task { await model.generateDraft() }
        await waitUntil { service.count(.post, "/messages/draft") == 1 }
        service.cannotTell = true
        await model.send()
        await model.send()
        let question = try XCTUnwrap(model.sends.replyQuestion)

        gate.open()
        await generating.value
        XCTAssertEqual(model.composerText, FakeInboxService.generated)
        XCTAssertNil(model.sends.replyQuestion, "it asked about other words")
        service.cannotTell = false
        await model.send(again: question)

        XCTAssertEqual(service.delivered, [])
        XCTAssertEqual(service.count(.post, "/messages/send"), 2)
        XCTAssertEqual(model.composerText, FakeInboxService.generated)
    }

    // MARK: - A new message

    /// ⛔ THE SENTENCE SAYS TO CHECK THE CONVERSATION, and in one window that means closing the
    /// form. Its message and its key are still there when it opens again.
    func testClosingTheNewMessageKeepsItsDraftAndItsKey() async {
        let service = FakeInboxService()
        let model = await ComposeModel(container: service.container(), workspaceId: "ws_1", role: .client)
        await model.prepare()
        model.query = "ada@example.com"
        model.useTypedAddress()
        model.messageText = "Your table is booked."
        model.subject = "Friday"
        service.lose(.post, "/messages/send")
        let sent = await model.send()
        XCTAssertFalse(sent)

        await model.prepare()
        XCTAssertEqual(model.messageText, "Your table is booked.")
        XCTAssertEqual(model.subject, "Friday")
        XCTAssertEqual(model.target?.to, "ada@example.com")
        let sentAgain = await model.send()

        XCTAssertTrue(sentAgain)
        XCTAssertEqual(service.delivered, ["Your table is booked."])
        await model.prepare()
        XCTAssertEqual(model.messageText, "", "a sent message leaves a blank form")
        XCTAssertNil(model.recipient)
    }

    // MARK: - Helpers

    private static func session(_ container: AppContainer) -> SessionModel {
        SessionModel(
            container: container,
            push: PushRegistrar(container: container, system: .silent),
            selection: WorkspaceSelectionStore(defaults: ScreenSnapshotCase.scratchDefaults())
        )
    }

    /// A window on the one conversation, opened as the screen opens it.
    private static func thread(_ container: AppContainer) async -> ThreadModel {
        let model = ThreadModel(
            container: container,
            workspaceId: "ws_1",
            role: .client,
            threadKey: "addr:14165550177",
            replyTargets: [ReplyTarget(to: "+14165550177", channel: MessageChannel.sms)]
        )
        await model.open()
        return model
    }
}
