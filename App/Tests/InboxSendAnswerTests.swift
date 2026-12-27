@testable import DistrictMac
import DistrictModel
import DistrictNetwork
import Foundation
import XCTest

/// What an answer may end, and what the question may send.
///
/// ⛔ AGAINST A SERVICE THAT REMEMBERS, not a script: ``FakeInboxService`` delivers a key once,
/// refuses it for other bytes, and holds one saved draft per person. What a customer received is
/// what each test counts.
@MainActor
final class InboxSendAnswerTests: XCTestCase {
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
        let question = try XCTUnwrap(model.replySend.question)

        gate.open()
        await generating.value
        XCTAssertEqual(model.composerText, FakeInboxService.generated)
        XCTAssertNil(model.replySend.question, "it asked about other words")
        service.cannotTell = false
        await model.send(again: question)

        XCTAssertEqual(service.delivered, [])
        XCTAssertEqual(service.count(.post, "/messages/send"), 2)
        XCTAssertEqual(model.composerText, FakeInboxService.generated)
    }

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

    /// ⛔ THE MESSAGE IT ASKED ABOUT IS OVER: the box was emptied, and the same words are new.
    func testAnOldQuestionSendsNothingInAnEmptiedBox() async throws {
        let service = FakeInboxService()
        let model = await Self.thread(service.container())
        model.composerTextChanged("OK")
        service.cannotTell = true
        await model.send()
        await model.send()
        let question = try XCTUnwrap(model.replySend.question)
        service.cannotTell = false

        model.composerTextChanged("")
        XCTAssertNil(model.replySend.question)
        model.composerTextChanged("OK")
        await model.send(again: question)
        XCTAssertEqual(service.delivered, [])
        await model.send()
        XCTAssertEqual(service.delivered, ["OK"])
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
