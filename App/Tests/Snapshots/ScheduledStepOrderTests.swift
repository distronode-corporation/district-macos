import AppKit
@testable import DistrictMac
import SwiftUI
import XCTest

/// The harness itself: a step a state schedules (``SchedulingSheetSnapshotCase/afterLoad(_:file:line:then:)``)
/// has run before that state is drawn (#137).
final class ScheduledStepOrderTests: SchedulingSheetSnapshotCase {
    /// A step slower than the harness's settle (which waits only for the network to go quiet)
    /// still finishes before the drawing is taken.
    func testASlowStepRunsBeforeTheDrawingIsTaken() async throws {
        let shown = Shown()
        _ = try await settledView(rules: ScreenRules.loaded, size: CGSize(width: 320, height: 120)) { _ in
            afterLoad(true) {
                // Longer than the settle and the steady drawing after it together.
                try? await Task.sleep(for: .seconds(3))
                shown.text = "after the step"
                shown.doneAt = Date()
            }
            return AnyView(ShownText(shown: shown))
        }
        let done = try XCTUnwrap(shown.doneAt, "the step never ran before the view was drawn")
        let drawnAt = try XCTUnwrap(lastDrawnAt, "nothing was drawn")
        XCTAssertLessThan(done, drawnAt, "the drawing was taken before the step finished")
    }
}

@MainActor
@Observable
private final class Shown {
    var text = "before the step"
    var doneAt: Date?
}

private struct ShownText: View {
    let shown: Shown

    var body: some View {
        Text(shown.text)
    }
}
