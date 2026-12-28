import AppKit
@testable import DistrictMac
import DistrictModel
import SwiftUI
import XCTest

/// The template sheet itself, clicked and typed into: how long a form's send keeps its key.
///
/// ⛔ THROUGH THE SHEET AND NOT THE MODEL, because Back leaves a form without closing the sheet,
/// and only the sheet knows that.
@MainActor
final class WhatsAppTemplateFormTests: XCTestCase {
    private var window: NSWindow?
    private var model: ThreadModel?

    private var templatesAreShown: Bool {
        if case .ready = model?.whatsApp.templates {
            return true
        }
        return false
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
        model = nil
        try await super.tearDown()
    }

    /// The answer was lost. Send pressed again in the open form is the same message; Back, and the
    /// same template with the same values, is a new one.
    func testAFormKeepsItsKeyUntilItIsLeft() async throws {
        let transport = ParityTransport()
        transport.on(.get, "/timeline", 200, ParityFixtures.timeline)
        transport.on(.get, "/whatsapp/window", 200, ParityFixtures.windowClosed)
        transport.on(.get, "/whatsapp/templates", 200, ParityFixtures.templates)
        transport.on(.post, "/messages/send", 500, "{}")
        let model = await ThreadModel(
            container: ParityFixtures.container(transport),
            workspaceId: "ws_1",
            role: .client,
            threadKey: "addr:14165550177",
            replyTargets: [ReplyTarget(to: "+14165550177", channel: MessageChannel.whatsapp)]
        )
        await model.load()
        await model.refreshWhatsAppWindow()
        self.model = model
        let window = present(WhatsAppTemplateSheet(model: model).districtTheme())

        try await fillIn(window)
        try await send(window, transport, count: 1)
        try await send(window, transport, count: 2)
        try await goBack(window)
        try await fillIn(window)
        try await send(window, transport, count: 3)

        let sends = transport.requests(to: "/messages/send")
        XCTAssertEqual(Set(sends.map { "\($0.json["templateVariables"] ?? "")" }).count, 1, "the same values")
        let keys = sends.compactMap { $0.json["idempotencyKey"] as? String }
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2])
    }

    // MARK: - Helpers

    /// Choose the one template and type its two values.
    private func fillIn(_ window: NSWindow) async throws {
        // The list's first row, clicked where it is drawn once the templates were read.
        await waitUntil { self.templatesAreShown }
        try await Task.sleep(for: .milliseconds(300))
        try click(window, NSPoint(x: 120, y: XCTUnwrap(window.contentView).bounds.height - 90))
        await waitUntil { self.fields(in: window).count == 2 }
        for (field, value) in zip(fields(in: window), ["Ada", "Friday"]) {
            window.makeFirstResponder(field)
            try XCTUnwrap(field.currentEditor() as? NSTextView)
                .insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        window.makeFirstResponder(nil)
    }

    /// Send, by its keys: ⌘↩, which a disabled Send does not take.
    private func send(_ window: NSWindow, _ transport: ParityTransport, count: Int) async throws {
        await waitUntil { self.model?.whatsApp.sendingTemplate == false }
        try await Task.sleep(for: .milliseconds(300))
        let keys = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        ))
        XCTAssertTrue(window.performKeyEquivalent(with: keys), "Send took its keys")
        await waitUntil { transport.requests(to: "/messages/send").count == count }
        await waitUntil { self.model?.whatsApp.sendingTemplate == false }
    }

    /// Press Back, the first button from the left in the sheet's bottom row.
    ///
    /// ⚠️ TWO WAYS, BECAUSE THE SYSTEMS DIFFER: one draws it as an `NSButton`, which takes no made-up
    /// click, and a newer one draws it itself. There it is found by clicking along the row: the
    /// space before it takes no click, and the search ends once the form is gone.
    private func goBack(_ window: NSWindow) async throws {
        let buttons = views(in: window).compactMap { $0 as? NSButton }
        if let back = buttons.min(by: { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }) {
            back.performClick(nil)
        } else {
            for place in stride(from: CGFloat(20), to: 500, by: 12) where !fields(in: window).isEmpty {
                click(window, NSPoint(x: place, y: 28))
                try await Task.sleep(for: .milliseconds(150))
            }
        }
        await waitUntil { self.fields(in: window).isEmpty }
    }

    private func present(_ view: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 520, height: 460),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        self.window = window
        return window
    }

    /// ⚠️ THE RELEASE IS QUEUED BEFORE THE PRESS IS SENT: a press can wait in a loop of its own for it.
    private func click(_ window: NSWindow, _ point: NSPoint) {
        let events = [NSEvent.EventType.leftMouseDown, .leftMouseUp].compactMap { type in
            NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )
        }
        guard events.count == 2 else { return XCTFail("no mouse events") }
        NSApp.postEvent(events[1], atStart: false)
        window.sendEvent(events[0])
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

    /// The form's text fields, top to bottom.
    private func fields(in window: NSWindow) -> [NSTextField] {
        views(in: window).compactMap { $0 as? NSTextField }.filter(\.isEditable)
            .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
    }
}
