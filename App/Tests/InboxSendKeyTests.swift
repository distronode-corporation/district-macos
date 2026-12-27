import DistrictL10n
@testable import DistrictMac
import DistrictModel
import Foundation
import XCTest

/// The idempotency key of an Inbox send, as it reaches the service.
///
/// ⛔ A SEND COSTS MONEY AND REACHES A PERSON. Each test reads the key out of the requests the
/// app's own object graph sent, so the path from the press to the wire is what is checked.
@MainActor
final class InboxSendKeyTests: XCTestCase {
    private static let send = "/messages/send"

    // MARK: - A thread's reply

    func testAReplySentAgainAfterALostAnswerKeepsItsKey() async throws {
        let transport = Self.transport([(500, "{}"), (429, "{}"), (200, ParityFixtures.sent)])
        let model = await Self.thread(ParityFixtures.container(transport))

        model.composerTextChanged("On my way.")
        for _ in 1 ... 3 {
            await model.send()
        }

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(Set(keys).count, 1, "a refusal between two tries does not end the key")
        XCTAssertEqual(keys, keys.map { $0.lowercased() })
        XCTAssertNotNil(keys.first.flatMap(UUID.init(uuidString:)))
        XCTAssertEqual(model.composerText, "")
    }

    func testChangedWordsAndWordsAfterASuccessGetNewKeys() async throws {
        let transport = Self.transport([(500, "{}"), (200, ParityFixtures.sent), (500, "{}")])
        let model = await Self.thread(ParityFixtures.container(transport))

        for text in ["OK", "OK then", "OK"] {
            model.composerTextChanged(text)
            await model.send()
        }

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(Set(keys).count, 3)
    }

    func testAnotherRecipientGetsANewKey() async throws {
        let transport = Self.transport([(500, "{}"), (500, "{}")])
        let model = await Self.thread(ParityFixtures.container(transport), targets: [
            ReplyTarget(to: "+14165550177", channel: MessageChannel.sms),
            ReplyTarget(to: "+14165550188", channel: MessageChannel.sms),
        ])

        model.composerTextChanged("On my way.")
        await model.send()
        model.selectReplyTarget(1)
        await model.send()

        XCTAssertEqual(try Set(Self.keys(transport)).count, 2)
    }

    /// ⛔ THE SAME WORDS CAN BE A NEW MESSAGE. After the box was emptied, an old key would make
    /// the service answer with the old message and send nothing.
    func testAnEmptiedBoxStartsANewMessage() async throws {
        let transport = Self.transport([(500, "{}"), (500, "{}")])
        let model = await Self.thread(ParityFixtures.container(transport))

        model.composerTextChanged("OK")
        await model.send()
        model.composerTextChanged("")
        model.composerTextChanged("OK")
        await model.send()

        XCTAssertEqual(try Set(Self.keys(transport)).count, 2)
    }

    // MARK: - The session

    /// ⛔ THE NEXT PERSON ON THIS MAC STARTS WITH NO KEYS: the service would answer their reply
    /// with the last person's message, and theirs would never go out.
    func testASignOutEndsTheKeys() async throws {
        let transport = Self.transport([(500, "{}"), (500, "{}")])
        let container = await ParityFixtures.container(transport)
        let before = await Self.thread(container)
        before.composerTextChanged("On my way.")
        await before.send()

        await Self.session(container).signOut()
        await ParityFixtures.signIn(container)
        let after = await Self.thread(container)
        after.composerTextChanged("On my way.")
        await after.send()

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(Set(keys).count, 2)
    }

    /// ⛔ AN ANSWER THAT COMES AFTER THE SIGN-OUT CHANGES NOTHING. A success would delete the
    /// conversation's saved draft with the next person's session.
    func testAnAnswerAfterASignOutIsIgnored() async {
        let transport = Self.transport([(200, ParityFixtures.sent)])
        let container = await ParityFixtures.container(transport)
        let model = await Self.thread(container)
        let gate = transport.hold(.post, Self.send)
        model.composerTextChanged("On my way.")
        let sending = Task { await model.send() }
        await waitUntil { transport.requests(to: Self.send).count == 1 }

        await Self.session(container).signOut()
        await ParityFixtures.signIn(container)
        gate.open()
        await sending.value

        XCTAssertEqual(model.composerText, "On my way.")
        XCTAssertFalse(transport.requests.contains { $0.method == .delete && $0.path.contains("drafts") })
    }

    // MARK: - A message that may have gone out

    private static let unconfirmed = #"""
    {"success":false,"code":"message_send_unconfirmed",
     "error":"This message may already have been sent. Check the conversation before you send it again."}
    """#

    /// ⛔ SENT ANYWAY ONLY WHEN A PERSON SAYS SO. The first answer asks them to look; Send pressed
    /// again asks the service once more with the same key; only then comes the question, and only
    /// its Send gets a new key. In both languages.
    func testAnUnconfirmedReplyIsSentAnewOnlyAfterTheQuestion() async throws {
        defer { L10nRuntime.locale = .en }
        let sentences: [(L10nLocale, String)] = [
            (.en, "This message may already have been sent. Check the conversation before you send it again."),
            (.frCA, "Ce message a peut-être déjà été envoyé. Vérifiez la conversation avant de l'envoyer de nouveau."),
        ]
        for (locale, sentence) in sentences {
            let transport = Self.transport([
                (409, Self.unconfirmed),
                (409, Self.unconfirmed),
                (409, Self.unconfirmed),
                (200, ParityFixtures.sent),
            ])
            let model = await Self.thread(ParityFixtures.container(transport))
            L10nRuntime.locale = locale
            model.composerTextChanged("On my way.")

            await model.send()
            XCTAssertEqual(model.current?.sendFailure?.message, sentence)
            XCTAssertNil(model.replySend.question, "the first answer asks to look")
            XCTAssertEqual(transport.requests(to: "/timeline").count, 2, "the conversation is read again")

            await model.send()
            XCTAssertNotNil(model.replySend.question)
            model.replySend.dismissQuestion()
            await model.send()
            let question = try XCTUnwrap(model.replySend.question, "Cancel keeps the key, so it asks again")
            await model.send(again: question)

            XCTAssertNil(model.replySend.question)
            XCTAssertEqual(model.composerText, "")
            let keys = try Self.keys(transport)
            XCTAssertEqual(keys.count, 4)
            XCTAssertEqual(Set(keys.prefix(3)).count, 1)
            XCTAssertNotEqual(keys[2], keys[3])
        }
    }

    /// A first try that is still being sent keeps its key and says so in both languages.
    func testAReplyStillBeingSentKeepsItsKey() async throws {
        defer { L10nRuntime.locale = .en }
        let sentences: [(L10nLocale, String)] = [
            (.en, "This message is still being sent. Check the conversation in a moment."),
            (.frCA, "Ce message est toujours en cours d'envoi. Vérifiez la conversation dans un instant."),
        ]
        for (locale, sentence) in sentences {
            let transport = Self.transport([(409, #"{"success":false,"code":"message_send_in_progress"}"#)])
            let model = await Self.thread(ParityFixtures.container(transport))
            L10nRuntime.locale = locale
            model.composerTextChanged("On my way.")
            for _ in 1 ... 3 {
                await model.send()
            }
            XCTAssertEqual(model.current?.sendFailure?.message, sentence)
            XCTAssertNil(model.replySend.question)
            XCTAssertEqual(try Set(Self.keys(transport)).count, 1)
        }
    }

    func testAnUnconfirmedNewMessageIsSentAnewOnlyAfterTheQuestion() async throws {
        let transport = Self.transport([(409, Self.unconfirmed)])
        transport.on(.get, "/contacts", 200, #"{"success":true,"contacts":[],"total":0,"limit":50,"offset":0}"#)
        let model = await ComposeModel(
            container: ParityFixtures.container(transport),
            workspaceId: "ws_1",
            role: .client
        )
        await model.prepare()
        model.query = "+14165550177"
        model.useTypedAddress()

        model.messageText = "Hello"
        _ = await model.send()
        XCTAssertNil(model.firstSend.question)
        _ = await model.send()
        let question = try XCTUnwrap(model.firstSend.question)
        model.firstSend.dismissQuestion()
        XCTAssertNil(model.firstSend.question)
        _ = await model.send(again: question)

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2])
        XCTAssertNil(model.firstSend.question, "the new send was asked about once")
    }

    func testAnUnconfirmedTemplateIsSentAnewOnlyAfterTheQuestion() async throws {
        let transport = Self.transport([(409, Self.unconfirmed)])
        let (model, reminder) = try await Self.templates(transport)

        _ = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", "Friday"])
        XCTAssertNil(model.whatsApp.send.question)
        _ = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", "Friday"])
        let question = try XCTUnwrap(model.whatsApp.send.question)
        _ = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", "Monday"], again: question)
        XCTAssertEqual(try Self.keys(transport).count, 2, "it asked about another day")
        _ = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", "Friday"], again: question)

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2])
    }

    // MARK: - A WhatsApp template

    func testATemplateSentAgainAfterALostAnswerKeepsItsKey() async throws {
        let transport = Self.transport([(500, "{}"), (500, "{}"), (500, "{}")])
        let (model, reminder) = try await Self.templates(transport)

        for day in ["Friday", "Friday", "Monday"] {
            _ = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", day])
            // The sheet closed to look at the conversation, and opened again.
            await model.loadWhatsAppTemplates()
        }

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2])
    }

    // MARK: - A WhatsApp reply's number

    /// ⛔ THE WINDOW'S ANSWER CAN COME BETWEEN TWO TRIES. The second still leaves the number to the
    /// service, as the first did: a named one would be another message to it, and go out twice.
    func testAReplySentAgainKeepsTheNumberChoiceOfItsFirstTry() async throws {
        let transport = Self.transport([(500, "{}"), (200, ParityFixtures.sent), (500, "{}")])
        transport.on(.get, "/whatsapp/window", 200, ParityFixtures.windowOpen)
        let model = await Self.thread(ParityFixtures.container(transport), targets: [Self.whatsApp])

        model.composerTextChanged("On my way.")
        await model.send()
        await model.refreshWhatsAppWindow()
        await model.send()
        XCTAssertEqual(model.composerText, "")
        model.composerTextChanged("On my way.")
        await model.send()

        let sends = transport.requests(to: Self.send).filter { $0.method == .post }
        let keys = try Self.keys(transport)
        XCTAssertEqual(sends.map { $0.json["whatsappSenderId"] == nil }, [true, true, false])
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2], "the same words after a success are a new message")
    }

    /// The service refused the number it chose, for a closed window, so nothing went out: the next
    /// try takes the number the re-read names, or it would be refused for good.
    func testAReplyRefusedForAClosedWindowTakesTheNumberTheReReadNames() async {
        let transport = Self.transport([
            (409, #"{"success":false,"code":"whatsapp_window_closed"}"#),
            (200, ParityFixtures.sent),
        ])
        transport.on(.get, "/whatsapp/window", 200, ParityFixtures.windowOpen)
        let model = await Self.thread(ParityFixtures.container(transport), targets: [Self.whatsApp])

        model.composerTextChanged("On my way.")
        await model.send()
        await model.send()

        let sends = transport.requests(to: Self.send).filter { $0.method == .post }
        XCTAssertEqual(sends.map { $0.json["whatsappSenderId"] == nil }, [true, false])
        XCTAssertEqual(model.composerText, "")
    }

    // MARK: - A new message

    func testANewMessageKeepsItsKeyUntilTheTextOrTheRecipientChanges() async throws {
        let transport = Self.transport([(500, "{}")])
        transport.on(.get, "/contacts", 200, #"{"success":true,"contacts":[],"total":0,"limit":50,"offset":0}"#)
        let container = await ParityFixtures.container(transport)
        let model = ComposeModel(container: container, workspaceId: "ws_1", role: .client)
        func compose(_ body: String, to address: String) async {
            model.query = address
            model.useTypedAddress()
            model.messageText = body
            let sent = await model.send()
            XCTAssertFalse(sent)
        }

        await model.prepare()
        await compose("Hello", to: "+14165550177")
        await compose("Hello", to: "+14165550177")
        await compose("Hello again", to: "+14165550177")
        await compose("Hello", to: "+14165550188")
        model.messageText = ""
        await compose("Hello", to: "+14165550177")

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 5)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertEqual(Set(keys).count, 4)
    }

    // MARK: - Everything else

    /// The key is this send's alone: no other request carries one.
    func testOnlyASendCarriesAKey() async {
        let transport = Self.transport([(200, ParityFixtures.sent)])
        let model = await Self.thread(ParityFixtures.container(transport))
        model.composerTextChanged("On my way.")
        await model.send()

        let others = transport.requests.filter { !($0.method == .post && $0.path.hasSuffix(Self.send)) }
        XCTAssertFalse(others.isEmpty)
        XCTAssertTrue(others.allSatisfy { $0.json["idempotencyKey"] == nil })
    }

    // MARK: - Helpers

    private static let whatsApp = ReplyTarget(to: "+14165550177", channel: MessageChannel.whatsapp)

    private static func transport(_ answers: [(Int, String)]) -> ParityTransport {
        let transport = ParityTransport()
        transport.on(.get, "/timeline", 200, ParityFixtures.timeline)
        for (status, body) in answers {
            transport.on(.post, send, status, body)
        }
        return transport
    }

    private static func thread(
        _ container: AppContainer,
        targets: [ReplyTarget] = [ReplyTarget(to: "+14165550177", channel: MessageChannel.sms)]
    ) async -> ThreadModel {
        let model = ThreadModel(
            container: container,
            workspaceId: "ws_1",
            role: .client,
            threadKey: "addr:14165550177",
            replyTargets: targets
        )
        await model.load()
        return model
    }

    /// A WhatsApp conversation whose window is closed, and its one approved template.
    private static func templates(_ transport: ParityTransport) async throws -> (ThreadModel, WhatsAppTemplate) {
        transport.on(.get, "/whatsapp/window", 200, ParityFixtures.windowClosed)
        transport.on(.get, "/whatsapp/templates", 200, ParityFixtures.templates)
        let model = await thread(ParityFixtures.container(transport), targets: [
            ReplyTarget(to: "+14165550177", channel: MessageChannel.whatsapp),
        ])
        await model.refreshWhatsAppWindow()
        await model.loadWhatsAppTemplates()
        guard case let .ready(templates) = model.whatsApp.templates else {
            throw RecordingTransport.Failure.unexpectedRequest
        }
        return try (model, XCTUnwrap(templates.first))
    }

    private static func session(_ container: AppContainer) -> SessionModel {
        SessionModel(
            container: container,
            push: PushRegistrar(container: container, system: .silent),
            selection: WorkspaceSelectionStore(defaults: ScreenSnapshotCase.scratchDefaults())
        )
    }

    private static func keys(_ transport: ParityTransport) throws -> [String] {
        try transport.requests(to: send).filter { $0.method == .post }.map {
            try XCTUnwrap($0.json["idempotencyKey"] as? String)
        }
    }
}
