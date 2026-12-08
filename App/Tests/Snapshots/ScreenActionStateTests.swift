import DistrictL10n
@testable import DistrictMac
import SwiftUI
import XCTest

/// Screens that own their model, drawn after a user action rather than in the state their first
/// read settles into (#141): each is handed a model that has already acted.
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
}
