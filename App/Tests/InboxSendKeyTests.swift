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
        let transport = Self.transport([
            (500, "{}"),
            (200, ParityFixtures.sent),
            (500, "{}"),
        ])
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

    /// ⛔ OPENING ANOTHER CONVERSATION DROPS THE THREAD'S MODEL, and the saved draft brings the
    /// text back in a new one. It is still the same message.
    func testTheKeyOutlivesTheScreen() async throws {
        let transport = Self.transport([(500, "{}"), (500, "{}")])
        let container = await ParityFixtures.container(transport)

        for _ in 1 ... 2 {
            let model = await Self.thread(container)
            model.composerTextChanged("On my way.")
            await model.send()
        }

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(Set(keys).count, 1)
    }

    /// The service cannot tell whether the message went out and asks the writer to look. A send
    /// after that is a decision, so it is a new message; where the screen could not say it, the
    /// key stays and nothing goes out twice.
    func testAnUnconfirmedSendEndsTheKeyOnlyWhenTheScreenSaysSo() async throws {
        let unconfirmed = #"""
        {"success":false,"code":"message_send_unconfirmed",
         "error":"This message may already have been sent. Check the conversation before you send it again."}
        """#
        defer { L10nRuntime.locale = .en }
        for (locale, expected) in [(L10nLocale.en, 2), (.frCA, 1)] {
            let transport = Self.transport([(409, unconfirmed), (500, "{}")])
            let model = await Self.thread(ParityFixtures.container(transport))
            L10nRuntime.locale = locale
            model.composerTextChanged("On my way.")
            await model.send()
            await model.send()
            let keys = try Self.keys(transport)
            XCTAssertEqual(keys.count, 2)
            XCTAssertEqual(Set(keys).count, expected, "\(locale)")
        }
    }

    // MARK: - A WhatsApp template

    func testATemplateSentAgainAfterALostAnswerKeepsItsKey() async throws {
        let transport = Self.transport([(500, "{}"), (500, "{}"), (500, "{}")])
        transport.on(.get, "/whatsapp/window", 200, ParityFixtures.windowClosed)
        transport.on(.get, "/whatsapp/templates", 200, ParityFixtures.templates)
        let model = await Self.thread(ParityFixtures.container(transport), targets: [
            ReplyTarget(to: "+14165550177", channel: MessageChannel.whatsapp),
        ])
        await model.refreshWhatsAppWindow()
        await model.loadWhatsAppTemplates()
        guard case let .ready(templates) = model.whatsApp.templates, let reminder = templates.first else {
            return XCTFail("no template")
        }

        for day in ["Friday", "Friday", "Monday"] {
            _ = await model.sendWhatsAppTemplate(reminder, variables: ["Ada", day])
        }

        let keys = try Self.keys(transport)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2])
    }

    // MARK: - A new message

    func testANewMessageKeepsItsKeyUntilTheTextTheRecipientOrTheFormChanges() async throws {
        let transport = Self.transport([(500, "{}")])
        transport.on(.get, "/contacts", 200, #"{"success":true,"contacts":[],"total":0,"limit":50,"offset":0}"#)
        let container = await ParityFixtures.container(transport)
        let model = ComposeModel(container: container, workspaceId: "ws_1", role: .client)
        func compose(_ body: String, to address: String) async {
            model.query = address
            model.useTypedAddress()
            let sent = await model.send(body: body, subject: "")
            XCTAssertFalse(sent)
        }

        await model.prepare()
        await compose("Hello", to: "+14165550177")
        await compose("Hello", to: "+14165550177")
        await compose("Hello again", to: "+14165550177")
        await compose("Hello", to: "+14165550188")
        await model.prepare()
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

    private static func keys(_ transport: ParityTransport) throws -> [String] {
        try transport.requests(to: send).filter { $0.method == .post }.map {
            try XCTUnwrap($0.json["idempotencyKey"] as? String)
        }
    }
}
