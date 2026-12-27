import AppKit
import DistrictL10n
@testable import DistrictMac
import DistrictModel
import SwiftUI
import XCTest

/// The question before a message is sent although it may already have gone out, as the reply box
/// presents it.
///
/// ⚠️ NO REFERENCE IMAGE: a dialog is a window of its own, which the screen snapshots do not
/// draw. What it says is read from that window, its buttons are pressed, and its picture is
/// attached to the test's result.
@MainActor
final class ResendQuestionViewTests: XCTestCase {
    private struct Said {
        let locale: L10nLocale
        let question: String
        let again: String
        let cancel: String
    }

    private static let languages = [
        Said(
            locale: .en,
            question: "This message may already have been sent. Check the conversation before you send it again.",
            again: "Send again",
            cancel: "Cancel"
        ),
        Said(
            locale: .frCA,
            question: "Ce message a peut-être déjà été envoyé. Vérifiez la conversation avant de l'envoyer de nouveau.",
            again: "Envoyer de nouveau",
            cancel: "Annuler"
        ),
    ]

    private var window: NSWindow?

    override func tearDown() async throws {
        if let window, let sheet = window.attachedSheet {
            window.endSheet(sheet)
        }
        window?.close()
        window = nil
        L10nRuntime.locale = .en
        try await super.tearDown()
    }

    func testTheReplyBoxAsksAndItsButtonsDoWhatTheySay() async throws {
        for said in Self.languages {
            L10nRuntime.locale = said.locale
            let transport = ParityTransport()
            transport.on(.get, "/timeline", 200, ParityFixtures.timeline)
            transport.on(.post, "/messages/send", 409, #"{"success":false,"code":"message_send_unconfirmed"}"#)
            let model = await ThreadModel(
                container: ParityFixtures.container(transport),
                workspaceId: "ws_1",
                role: .client,
                threadKey: "addr:14165550177",
                replyTargets: [ReplyTarget(to: "+14165550177", channel: MessageChannel.sms)]
            )
            await model.load()
            model.composerTextChanged("On my way.")
            let window = present(model)
            await model.send()
            XCTAssertNil(window.attachedSheet, "the first answer asks nothing")
            await model.send()

            let first = try await sheet(of: window)
            XCTAssertTrue(texts(in: first).contains(said.question), "\(texts(in: first))")
            attach(first, name: "resend-question-\(said.locale)")
            try press(said.cancel, in: first)
            await waitUntil { window.attachedSheet == nil && model.sends.replyQuestion == nil }
            XCTAssertEqual(sends(transport), 2, "Cancel sends nothing")

            await model.send()
            try await press(said.again, in: sheet(of: window))
            await waitUntil { sends(transport) == 4 }
            let keys = transport.requests(to: "/messages/send").compactMap { $0.json["idempotencyKey"] as? String }
            XCTAssertEqual(Set(keys.prefix(3)).count, 1)
            XCTAssertEqual(Set(keys).count, 2, "only its Send again is a new message")
        }
    }

    // MARK: - Helpers

    private struct Composer: View {
        let model: ThreadModel

        var body: some View {
            if let content = model.current {
                ComposerBar(model: model, content: content)
            }
        }
    }

    private func present(_ model: ThreadModel) -> NSWindow {
        self.window?.close()
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 520, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Composer(model: model).districtTheme())
        window.orderFrontRegardless()
        self.window = window
        return window
    }

    private func sheet(of window: NSWindow) async throws -> NSWindow {
        await waitUntil { window.attachedSheet != nil }
        return try XCTUnwrap(window.attachedSheet)
    }

    private func sends(_ transport: ParityTransport) -> Int {
        transport.requests(to: "/messages/send").count
    }

    private func views(in window: NSWindow) -> [NSView] {
        var found: [NSView] = []
        var next = window.contentView.map { [$0] } ?? []
        while let view = next.popLast() {
            found.append(view)
            next += view.subviews
        }
        return found
    }

    private func texts(in window: NSWindow) -> [String] {
        views(in: window).compactMap { ($0 as? NSTextField)?.stringValue }
    }

    private func press(_ title: String, in window: NSWindow) throws {
        let buttons = views(in: window).compactMap { $0 as? NSButton }
        let button = try XCTUnwrap(buttons.first { $0.title == title }, "\(buttons.map(\.title))")
        button.performClick(nil)
    }

    private func attach(_ window: NSWindow, name: String) {
        guard let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(bitmap)
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
