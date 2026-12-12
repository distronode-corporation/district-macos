import DistrictL10n
@testable import DistrictMac
import SwiftUI
import XCTest

/// Screens that own their model, drawn after a user action rather than in the state their first
/// read settles into (#141): each is handed a model that has already acted.
///
/// ⚠️ CONTACT DETAIL, MESSAGING AND KNOWLEDGE READ IN THEIR OWN `.task` AND RETIRE THEIR NOTICES
/// THERE, so a model that acted before the view appeared would be put back by that read. Their
/// action runs once the view's read has answered (``ScreenSnapshotCase/afterLoad(_:file:line:then:)``),
/// as a click would, and is awaited before the drawing.
final class ScreenActionStateTests: ScreenSnapshotCase {
    private static let size = MarketplaceTabScreenTests.size

    // MARK: - Devices

    /// A revoke of another device the service refused: the rows stay, with the sentence why.
    func testDevicesRevokeRefused() async throws {
        let refused: [FixtureTransport.Rule] = [
            FixtureTransport.Rule(method: .post, pattern: "/api/auth/native/.*", reply: .status(500)),
        ]
        for locale in [L10nLocale.en, .frCA] {
            try await assertView(
                MarketplaceTabScreenTests.named("revoke-refused", locale),
                rules: refused + ScreenRules.loaded,
                locale: locale,
                size: Self.size
            ) { app in
                try await Self.devicesAfterRevoke(app, of: "device-contract-android-1")
            }
        }
    }

    /// A revoke the service answered with `revoked: 0`: the notice that nothing was ended.
    func testDevicesNothingRevoked() async throws {
        let none: [FixtureTransport.Rule] = [
            FixtureTransport.Rule(
                method: .post,
                pattern: "/api/auth/native/.*",
                reply: .json(#"{"success":true,"revoked":0}"#)
            ),
        ]
        try await assertView("nothing-revoked-en", rules: none + ScreenRules.loaded, size: Self.size) { app in
            try await Self.devicesAfterRevoke(app, of: "device-contract-ios-2")
        }
    }

    private static func devicesAfterRevoke(_ app: SignedInApp, of deviceId: String) async throws -> AnyView {
        let model = DevicesModel(container: app.container)
        await model.load()
        guard case .ready = model.list else {
            XCTFail("the recorded devices did not load: \(model.list)")
            return AnyView(EmptyView())
        }
        let signedOut = await model.revoke(deviceId: deviceId)
        XCTAssertFalse(signedOut, "another device's revoke never signs this one out")
        return AnyView(DevicesView(model: model, session: app.session).districtTheme())
    }

    // MARK: - Workflows

    /// Switching a workflow off, refused: the switch goes back and the sentence says why.
    func testWorkflowToggleRefused() async throws {
        let refused: [FixtureTransport.Rule] = [
            FixtureTransport.Rule(method: .patch, pattern: "/api/district/workflows", reply: .status(500)),
        ]
        for locale in [L10nLocale.en, .frCA] {
            try await assertView(
                MarketplaceTabScreenTests.named("toggle-refused", locale),
                rules: refused + ScreenRules.loaded,
                locale: locale,
                size: Self.size
            ) { app in
                let model = WorkflowsModel(container: app.container, workspaceId: app.workspaceId, role: .agency)
                await model.loadWorkflows()
                await model.setActive(workflowId: "wf_contract_active", active: false)
                XCTAssertNotNil(model.toggleFailure, "the refused toggle left no failure")
                return AnyView(WorkflowsView(model: model).districtTheme())
            }
        }
    }

    // MARK: - Contact detail

    /// A rename the service refused: the contact stays on screen, with the sentence why.
    func testContactRenameRefused() async throws {
        let refused = Self.writes("/api/district/contacts/update", .status(500))
        for locale in [L10nLocale.en, .frCA] {
            try await assertView(
                MarketplaceTabScreenTests.named("rename-refused", locale),
                rules: refused + ScreenRules.loaded,
                locale: locale,
                size: Self.size,
                scrolledToRefusal: true
            ) { app in
                let contactId = "contact_contract_1"
                let model = ContactDetailModel(
                    container: app.container,
                    workspaceId: app.workspaceId,
                    contactId: contactId,
                    role: .agency
                )
                afterLoad(Self.isContent(model.state)) {
                    await model.rename(to: "Ada Lovelace")
                    guard case let .content(loaded) = model.state else {
                        return XCTFail("the contact left the screen: \(model.state)")
                    }
                    XCTAssertNotNil(loaded.mutationFailure, "the refused rename left no failure")
                }
                return AnyView(ContactDetailView(
                    model: model,
                    container: app.container,
                    workspaceId: app.workspaceId,
                    role: .agency,
                    contactId: contactId
                ).districtTheme())
            }
        }
    }

    private static func isContent(_ state: ContactDetailState) -> Bool {
        if case .content = state {
            return true
        }
        return false
    }

    // MARK: - Messaging

    /// Making another account the default, refused: the list stays, with the sentence why.
    func testMessagingSetDefaultRefused() async throws {
        let refused = Self.writes(".*messaging.*", .status(500))
        for locale in [L10nLocale.en, .frCA] {
            try await assertView(
                MarketplaceTabScreenTests.named("default-refused", locale),
                rules: refused + ScreenRules.loaded,
                locale: locale,
                size: Self.size
            ) { app in
                messaging(app) { model in
                    await model.setDefault(accountId: "acct-twilio")
                    guard case .failed = model.defaultSave else {
                        return XCTFail("the refused default left \(model.defaultSave)")
                    }
                }
            }
        }
    }

    /// The default saved, but the list's read back failed: saved, with a re-read offered and no
    /// re-save (#140's state, drawn).
    func testMessagingSavedButStale() async throws {
        let rules: [FixtureTransport.Rule] = [
            .get(
                "/api/district/workspace/messaging",
                .sequence([.fixture("mobile/district-messaging.json"), .status(500)])
            ),
        ] + Self.writes(".*messaging.*", .fixture("mobile/district-messaging-set-default.json"))
            + ScreenRules.loaded
        try await assertView("saved-but-stale-en", rules: rules, size: Self.size) { app in
            messaging(app) { model in
                await model.setDefault(accountId: "acct-twilio")
                guard case .savedButStale = model.defaultSave else {
                    return XCTFail("the default saved with a failed read back left \(model.defaultSave)")
                }
            }
        }
    }

    /// The messaging screen, `action` run on its model once the screen's own read has answered.
    /// ⚠️ `acct-twilio`, NOT THE RECORDED DEFAULT (`acct-telnyx`), whose Make default button the
    /// screen disables: the state is one a click can reach.
    private func messaging(
        _ app: SignedInApp,
        then action: @escaping @MainActor (MessagingModel) async -> Void
    ) -> AnyView {
        let model = MessagingModel(container: app.container, workspaceId: app.workspaceId, role: .agency)
        afterLoad(Self.isReady(model.load)) { await action(model) }
        return AnyView(MessagingView(model: model).districtTheme())
    }

    private static func isReady(_ load: MessagingLoadState) -> Bool {
        if case .ready = load {
            return true
        }
        return false
    }

    // MARK: - Knowledge

    /// A document the service refused to add: the form keeps what was typed, with the sentence why.
    func testKnowledgeAddRefused() async throws {
        let refused = Self.writes("/api/district/workspace/knowledge", .status(500))
        for locale in [L10nLocale.en, .frCA] {
            try await assertView(
                MarketplaceTabScreenTests.named("add-refused", locale),
                rules: refused + ScreenRules.loaded,
                locale: locale,
                size: Self.size,
                scrolledToRefusal: true
            ) { app in
                let model = KnowledgeModel(container: app.container, workspaceId: app.workspaceId, role: .agency)
                afterLoad(Self.isReady(model.list)) {
                    model.editTitle("Holiday hours")
                    model.editContent("Closed on the 25th.")
                    await model.addDocument()
                    guard case .failed = model.addSave else {
                        return XCTFail("the refused add left \(model.addSave)")
                    }
                }
                return AnyView(KnowledgeView(model: model).districtTheme())
            }
        }
    }

    private static func isReady(_ list: KnowledgeListState) -> Bool {
        if case .ready = list {
            return true
        }
        return false
    }
}
