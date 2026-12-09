@testable import DistrictMac
import XCTest

/// The harness's report of requests no rule answered reaches a file the `app` job prints into
/// its log, not only the hosted app's standard output, which `xcodebuild` never captured (#132).
@MainActor
final class UnansweredLogTests: XCTestCase {
    func testEveryReportIsAppendedToTheLogBesideTheImages() throws {
        let log = ScreenSnapshotCase.unansweredLog
        XCTAssertEqual(log.deletingLastPathComponent().lastPathComponent, "DistrictSnapshots")
        let first = "UnansweredLogTests.\(UUID().uuidString)"
        let second = "UnansweredLogTests.\(UUID().uuidString)"

        ScreenSnapshotCase.reportUnanswered(["GET /api/district/one"], in: first)
        ScreenSnapshotCase.reportUnanswered(["GET /api/district/two", "POST /api/district/three"], in: second)

        let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
        // ⚠️ APPENDED, NEVER REPLACED: the file collects the whole run, other suites' lines included.
        XCTAssertTrue(lines.contains("SNAPSHOT-UNANSWERED \(first): GET /api/district/one"), "\(lines)")
        XCTAssertTrue(
            lines.contains("SNAPSHOT-UNANSWERED \(second): GET /api/district/two, POST /api/district/three"),
            "\(lines)"
        )
    }
}
