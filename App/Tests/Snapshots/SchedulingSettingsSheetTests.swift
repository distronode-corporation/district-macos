import DistrictData
@testable import DistrictMac
import DistrictModel
import SwiftUI
import XCTest

/// The scheduling settings' four write sheets: the booking page's branding, the booking
/// assistant, the caller's own profile and their email notifications, each filled from the
/// recorded read its tab hands it.
///
/// ⚠️ BRANDING, PROFILE AND NOTIFICATIONS ARE TALLER THAN THE SHEET, and their refusal and outcome
/// lines sit below its fold, so those states are drawn twice: the form as it stood when the save
/// answered (the edited field, and the values the service echoed back), and scrolled to its end
/// (`-end`), where the refusal or outcome line is.
final class SchedulingSettingsSheetTests: SchedulingSheetSnapshotCase {
    // MARK: - Branding

    func testBranding() async throws {
        try await sheetInBothLanguages("loaded") { app in
            try await AnyView(SchedulingBrandingSheet(model: Self.branding(app)) {})
        }
        // ⚠️ NOT DRAWN AT ITS END: the refusal is the privacy link's own line, mid-form, below
        // this image's fold and above the end's top edge (CI run 46275856922). The second
        // drawing is scrolled just far enough to show that line (#171).
        let refused: (SignedInApp) async throws -> AnyView = { app in
            let model = try await Self.branding(app)
            model.editPrivacyUrl("privacy page")
            await model.save()
            XCTAssertEqual(model.rejected, SchedulingSettingsWriteCopy.urlNotAbsolute)
            return AnyView(SchedulingBrandingSheet(model: model) {})
        }
        try await sheet("refused", build: refused)
        try await sheet("refused-line", scrolledTo: SchedulingSettingsWriteCopy.urlNotAbsolute, build: refused)
        try await sheetAndItsEnd("failed", rules: [Self.failing("settings.branding.patch")]) { app in
            let model = try await Self.branding(app)
            model.editBusinessName("Contract Agency Inc.")
            await model.save()
            return AnyView(SchedulingBrandingSheet(model: model) {})
        }
        let saved: [FixtureTransport.Rule] = [
            .scheduling("settings.branding.patch", .fixture("mobile/district-scheduling-branding.json")),
        ]
        try await sheetAndItsEnd("saved", rules: saved) { app in
            let model = try await Self.branding(app)
            await model.save()
            return AnyView(SchedulingBrandingSheet(model: model) {})
        }
    }

    /// The refusal line is out of view in the sheet as it opens and in view once the harness
    /// scrolls to it, so `refused-line` is the only image that shows it (#171).
    func testTheRefusedLineIsScrolledIntoView() async throws {
        let root = try await settledView(rules: ScreenRules.loaded, size: Self.sheetSize) { app in
            let model = try await Self.branding(app)
            model.editPrivacyUrl("privacy page")
            await model.save()
            return AnyView(SchedulingBrandingSheet(model: model) {})
        }
        let line = SchedulingSettingsWriteCopy.urlNotAbsolute
        let scroll = try XCTUnwrap(
            Self.allScrollViews(in: root).first { $0.documentView.flatMap { Self.frame(of: line, in: $0) } != nil },
            "nothing draws the line"
        )
        let frame = try XCTUnwrap(scroll.documentView.flatMap { Self.frame(of: line, in: $0) })
        XCTAssertFalse(Self.isInView(frame, of: scroll), "the line was in view at the top: nothing to scroll to")
        let scrolled = try XCTUnwrap(Self.scrollIntoView(reading: line, in: root))
        XCTAssertTrue(scrolled.0 === scroll)
        XCTAssertTrue(Self.isInView(frame, of: scroll), "the line was not in view after the scroll")
        XCTAssertNil(Self.scrollIntoView(reading: "no line reads this", in: root))
    }

    // MARK: - Booking assistant

    func testAutomation() async throws {
        try await sheetInBothLanguages("loaded") { app in
            try await AnyView(SchedulingAutomationSheet(model: Self.automation(app)) {})
        }
        try await sheet("edited") { app in
            let model = try await Self.automation(app)
            model.editAssistant(false)
            return AnyView(SchedulingAutomationSheet(model: model) {})
        }
        try await sheet("too-long") { app in
            let model = try await Self.automation(app)
            model.editInstructions(String(
                repeating: "a",
                count: SchedulingSettingsWriteCopy.assistantInstructionsLimit + 1
            ))
            await model.save()
            return AnyView(SchedulingAutomationSheet(model: model) {})
        }
        try await sheet("failed", rules: [Self.failing("settings.llm.patch")]) { app in
            let model = try await Self.automation(app)
            model.editAssistant(false)
            await model.save()
            return AnyView(SchedulingAutomationSheet(model: model) {})
        }
        let saved: [FixtureTransport.Rule] = [
            .scheduling("settings.llm.patch", .fixture("mobile/district-scheduling-llm.json")),
        ]
        try await sheet("saved", rules: saved) { app in
            let model = try await Self.automation(app)
            model.editInstructions("List the agreed next steps first.")
            await model.save()
            return AnyView(SchedulingAutomationSheet(model: model) {})
        }
    }

    // MARK: - Profile

    func testProfile() async throws {
        try await sheetInBothLanguages("loaded") { app in
            try await AnyView(SchedulingProfileSheet(model: Self.profile(app)) {})
        }
        try await sheetAndItsEnd("no-name") { app in
            let model = try await Self.profile(app)
            model.editName(" ")
            await model.save()
            return AnyView(SchedulingProfileSheet(model: model) {})
        }
        try await sheetAndItsEnd("failed", rules: [Self.failing("me.patch")]) { app in
            let model = try await Self.profile(app)
            model.editTimeFormat("12h")
            await model.save()
            return AnyView(SchedulingProfileSheet(model: model) {})
        }
        let saved: [FixtureTransport.Rule] = [
            .scheduling("me.patch", .fixture("mobile/district-scheduling-me.json")),
        ]
        try await sheetAndItsEnd("saved", rules: saved) { app in
            let model = try await Self.profile(app)
            await model.save()
            return AnyView(SchedulingProfileSheet(model: model) {})
        }
    }

    // MARK: - Notifications

    func testNotifications() async throws {
        try await sheetInBothLanguages("loaded") { app in
            try await AnyView(SchedulingNotificationsSheet(model: Self.notifications(app)) {})
        }
        try await sheetAndItsEnd("failed", rules: [Self.failing("me.patch")]) { app in
            let model = try await Self.notifications(app)
            model.editReschedule(true)
            await model.save()
            return AnyView(SchedulingNotificationsSheet(model: model) {})
        }
        let saved: [FixtureTransport.Rule] = [
            .scheduling("me.patch", .fixture("mobile/district-scheduling-me.json")),
        ]
        try await sheetAndItsEnd("saved", rules: saved) { app in
            let model = try await Self.notifications(app)
            await model.save()
            return AnyView(SchedulingNotificationsSheet(model: model) {})
        }
    }

    // MARK: - Models

    private static func branding(_ app: SignedInApp) async throws -> SchedulingBrandingModel {
        let admin = app.container.schedulingAdmin
        return try await SchedulingBrandingModel(
            admin: admin,
            media: app.container.schedulingAdminMedia,
            workspaceId: app.workspaceId,
            branding: admin.branding(workspaceId: app.workspaceId)
        ) { _ in }
    }

    private static func automation(_ app: SignedInApp) async throws -> SchedulingAutomationModel {
        let admin = app.container.schedulingAdmin
        return try await SchedulingAutomationModel(
            admin: admin,
            workspaceId: app.workspaceId,
            llm: admin.llmSettings(workspaceId: app.workspaceId)
        ) {}
    }

    private static func me(_ app: SignedInApp) async throws -> SchedulingMe {
        try await app.container.schedulingAdmin.me(workspaceId: app.workspaceId)
    }

    private static func profile(_ app: SignedInApp) async throws -> SchedulingProfileModel {
        try await SchedulingProfileModel(
            admin: app.container.schedulingAdmin,
            media: app.container.schedulingAdminMedia,
            workspaceId: app.workspaceId,
            me: me(app)
        ) { _ in }
    }

    private static func notifications(_ app: SignedInApp) async throws -> SchedulingNotificationsModel {
        try await SchedulingNotificationsModel(
            admin: app.container.schedulingAdmin,
            workspaceId: app.workspaceId,
            me: me(app)
        ) { _ in }
    }
}
