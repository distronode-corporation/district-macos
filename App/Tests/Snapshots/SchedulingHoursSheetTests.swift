import DistrictData
@testable import DistrictMac
import SwiftUI
import XCTest

/// The working-hours screen's two write sheets: the week editor and the days-off list, each
/// reading its own copy of the recorded rules and overrides when it opens.
///
/// ⚠️ THE ADD-A-DAY-OFF FORM IS NOT DRAWN: it is a sheet the days-off sheet presents over
/// itself, private to it, which a window drawn in-process does not show.
///
/// ⚠️ THE WEEK'S FAILED SAVE IS DRAWN SCROLLED TO ITS END: its line sits under all seven days,
/// below the sheet's fold, and a failed save reads the rules again, so the form above it is the
/// loaded week and only the line tells the two apart (#134).
final class SchedulingHoursSheetTests: SchedulingSheetSnapshotCase {
    /// ⚠️ THE OPERATOR'S DAY, PINNED before the two recorded overrides (24 and 25 September
    /// 2026), so both are upcoming on every run.
    private static let today = "2026-09-20"

    // MARK: - Week

    func testWeek() async throws {
        try await sheetInBothLanguages("loaded") { app in
            AnyView(SchedulingAvailabilityRulesSheet(model: Self.rules(app)))
        }
        // An end before its start on the recorded workspace-wide day (Wednesday; the Monday rule
        // belongs to one event type, which this editor leaves out), drawn under that range.
        try await sheet("end-before-start") { app in
            let model = Self.rules(app)
            afterLoad(!model.stored.isEmpty) {
                if let row = model.week.firstIndex(where: { !$0.isEmpty }), let range = model.week[row].first {
                    model.setEnd("08:00", for: range.id, inRow: row)
                }
            }
            return AnyView(SchedulingAvailabilityRulesSheet(model: model))
        }
        try await sheet("load-failed", rules: [Self.failing("availability.rules.list")]) { app in
            AnyView(SchedulingAvailabilityRulesSheet(model: Self.rules(app)))
        }
        // The recorded workspace-wide Wednesday (10:30 to 15:00) moved to end at 16:00, so the
        // save is one patch, which fails.
        let patchFails = [Self.failing("availability.rules.patch")]
        try await sheet("save-failed-end", rules: patchFails, scrolledToEnd: true) { app in
            let model = Self.rules(app)
            afterLoad(!model.stored.isEmpty) {
                if let row = model.week.firstIndex(where: { !$0.isEmpty }), let range = model.week[row].first {
                    model.setEnd("16:00", for: range.id, inRow: row)
                    await model.save()
                }
            }
            return AnyView(SchedulingAvailabilityRulesSheet(model: model))
        }
    }

    // MARK: - Days off

    func testDaysOff() async throws {
        try await sheetInBothLanguages("loaded") { app in
            AnyView(SchedulingAvailabilityOverridesSheet(model: Self.overrides(app, today: Self.today)))
        }
        // A day after both recorded overrides: nothing upcoming is left to list.
        try await sheet("none-upcoming") { app in
            AnyView(SchedulingAvailabilityOverridesSheet(model: Self.overrides(app, today: "2026-10-01")))
        }
        try await sheet("delete-failed", rules: [Self.failing("availability.overrides.delete")]) { app in
            let model = Self.overrides(app, today: Self.today)
            await model.load()
            let single = try XCTUnwrap(model.rows.first { $0.kind == .single })
            model.beginDelete(single)
            await model.delete()
            return AnyView(SchedulingAvailabilityOverridesSheet(model: model))
        }
        try await sheet("load-failed", rules: [Self.failing("availability.overrides.list")]) { app in
            AnyView(SchedulingAvailabilityOverridesSheet(model: Self.overrides(app, today: Self.today)))
        }
    }

    /// The add form the days-off list presents, drawn on its own (#133): a day off as "Add"
    /// opens it, with a first and a last day, and custom hours, one date and a window.
    func testDayOffForm() async throws {
        try await sheetInBothLanguages("day-off") { app in
            let model = Self.overrides(app, today: Self.today)
            model.beginAdd()
            return AnyView(SchedulingAvailabilityOverridesSheet(model: model, addFormOnly: true))
        }
        try await sheet("custom-hours") { app in
            let model = Self.overrides(app, today: Self.today)
            model.beginAdd()
            model.updateAdding { form in
                form.reason = "custom_hours"
                form.date = "2026-09-30"
            }
            return AnyView(SchedulingAvailabilityOverridesSheet(model: model, addFormOnly: true))
        }
    }

    // MARK: - Models

    private static func rules(_ app: SignedInApp) -> SchedulingAvailabilityRulesModel {
        SchedulingAvailabilityRulesModel(admin: app.container.schedulingAdmin, workspaceId: app.workspaceId) { _ in }
    }

    private static func overrides(_ app: SignedInApp, today: String) -> SchedulingAvailabilityOverridesModel {
        SchedulingAvailabilityOverridesModel(
            admin: app.container.schedulingAdmin,
            workspaceId: app.workspaceId,
            today: today
        ) { _ in }
    }
}
