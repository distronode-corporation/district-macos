@testable import DistrictMac
import DistrictModel
import DistrictNetwork
import Foundation
import XCTest

/// A sign-out while a send, or a read after it, is still on its way.
///
/// ⛔ WHAT ANSWERS LATER BELONGS TO SOMEBODY WHO LEFT. It shows, clears and opens nothing, and no
/// further request is made: that one would run as the next person.
@MainActor
final class InboxSignOutTests: XCTestCase {
    private static let send = "/messages/send"
    private static let unconfirmed = #"{"success":false,"code":"message_send_unconfirmed"}"#
    private static let metaOpen = #"{"success":true,"window":{"state":"open","until":"2026-08-16T14:25:00.000Z"}}"#

    // MARK: - A reply

    func testAReplyAnsweredAfterASignOutChangesNothing() async {
        let transport = Self.transport()
        let container = await ParityFixtures.container(transport)
        let model = await Self.thread(container, MessageChannel.sms)
        model.composerTextChanged("On my way.")

        await signOut(container, transport, during: .post, Self.send) { await model.send() }

        XCTAssertEqual(model.composerText, "On my way.")
        XCTAssertFalse(transport.requests.contains { $0.method == .delete })
    }

    func testADraftDeletedDuringASignOutReadsNothingAfterwards() async {
        let transport = Self.transport()
        let container = await ParityFixtures.container(transport)
        let model = await Self.thread(container, MessageChannel.sms)
        model.composerTextChanged("On my way.")

        await signOut(container, transport, during: .delete, "/drafts") { await model.send() }

        XCTAssertEqual(transport.requests(to: "/timeline").count, 1, "only the one that opened it")
        XCTAssertNil(model.draftNotice)
    }

    func testAConversationReReadDuringASignOutShowsNothingAndReadsNoWindow() async {
        let transport = Self.transport()
        let container = await ParityFixtures.container(transport)
        let model = await Self.thread(container, MessageChannel.messenger)
        model.composerTextChanged("On my way.")

        await signOut(container, transport, during: .get, "/timeline") { await model.send() }

        XCTAssertNil(model.current)
        XCTAssertTrue(transport.requests(to: Self.send).filter { $0.method == .get }.isEmpty)
    }

    func testAFailedReplysReReadDuringASignOutShowsNothing() async throws {
        let transport = Self.transport(409, Self.unconfirmed)
        let container = await ParityFixtures.container(transport)
        let model = await Self.thread(container, MessageChannel.sms)
        var content = try XCTUnwrap(model.current)
        content.events = []
        model.setContent(content)
        model.composerTextChanged("On my way.")

        await signOut(container, transport, during: .get, "/timeline") { await model.send() }

        XCTAssertEqual(model.current?.events.count, 0)
    }

    // MARK: - A template

    func testATemplatesReReadDuringASignOutReadsNoWindow() async throws {
        let transport = Self.transport()
        transport.on(.get, "/whatsapp/window", 200, ParityFixtures.windowClosed)
        transport.on(.get, "/whatsapp/templates", 200, ParityFixtures.templates)
        let container = await ParityFixtures.container(transport)
        let model = await Self.thread(container, MessageChannel.whatsapp)
        await model.refreshWhatsAppWindow()
        await model.loadWhatsAppTemplates()
        guard case let .ready(templates) = model.whatsApp.templates else { return XCTFail("no templates") }
        let reminder = try XCTUnwrap(templates.first)
        var sent = true

        await signOut(container, transport, during: .get, "/timeline") {
            sent = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", "Friday"])
        }

        XCTAssertFalse(sent, "the sheet does nothing with it")
        XCTAssertEqual(transport.requests(to: "/whatsapp/window").count, 1)
    }

    // MARK: - A new message

    /// ⛔ THE LOOK-UP OF THE NEW CONVERSATION: its answer would open it for the next person.
    func testANewMessagesLookUpDuringASignOutOpensNothing() async {
        let transport = Self.transport()
        let container = await ParityFixtures.container(transport)
        let model = ComposeModel(container: container, workspaceId: "ws_1", role: .client)
        model.query = "+14165550177"
        model.useTypedAddress()
        model.messageText = "Your table is booked."
        var sent = true

        await signOut(container, transport, during: .get, "/messages/msg_2") { sent = await model.send() }

        XCTAssertFalse(sent, "the sheet opens nothing and refreshes nothing")
        XCTAssertNil(model.landing)
        XCTAssertEqual(model.messageText, "Your table is booked.")
    }

    // MARK: - Helpers

    /// Run `work`, and sign out and in again while its next request on `suffix` waits.
    private func signOut(
        _ container: AppContainer,
        _ transport: ParityTransport,
        during method: HTTPMethod,
        _ suffix: String,
        _ work: @escaping @MainActor () async -> Void
    ) async {
        let before = transport.requests(to: suffix).filter { $0.method == method }.count
        let gate = transport.hold(method, suffix)
        let working = Task { await work() }
        await waitUntil { transport.requests(to: suffix).filter { $0.method == method }.count > before }
        await SessionModel(
            container: container,
            push: PushRegistrar(container: container, system: .silent),
            selection: WorkspaceSelectionStore(defaults: ScreenSnapshotCase.scratchDefaults())
        ).signOut()
        await ParityFixtures.signIn(container)
        gate.open()
        await working.value
    }

    private static func transport(_ status: Int = 200, _ answer: String = ParityFixtures.sent) -> ParityTransport {
        let transport = ParityTransport()
        transport.on(.get, "/timeline", 200, ParityFixtures.timeline)
        transport.on(.post, send, status, answer)
        transport.on(.get, send, 200, metaOpen)
        transport.on(.delete, "/drafts", 200, #"{"success":true}"#)
        return transport
    }

    private static func thread(_ container: AppContainer, _ channel: String) async -> ThreadModel {
        let model = ThreadModel(
            container: container,
            workspaceId: "ws_1",
            role: .client,
            threadKey: "addr:14165550177",
            replyTargets: [ReplyTarget(to: "+14165550177", channel: channel)]
        )
        await model.load()
        return model
    }
}
