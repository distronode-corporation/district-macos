@testable import DistrictMac
import DistrictNetwork
import XCTest

/// A `.sequence` reply answers each matching request in turn, its last reply repeating (#140).
final class FixtureTransportSequenceTests: XCTestCase {
    func testEachRequestTakesTheNextReplyAndTheLastRepeats() async throws {
        let transport = FixtureTransport(rules: [
            .get("/api/district/workspace/config", .sequence([.json(#"{"turn":1}"#), .status(500)])),
        ])
        let request = try HTTPRequest(
            method: .get,
            url: XCTUnwrap(URL(string: "https://api.invalid/api/district/workspace/config")),
            headers: [:],
            body: nil
        )
        var statuses: [Int] = []
        for _ in 0 ..< 3 {
            try await statuses.append(transport.send(request, followRedirects: false).statusCode)
        }
        XCTAssertEqual(statuses, [200, 500, 500])
    }

    func testAPlainReplyIsItsOwnEveryTurn() {
        guard case .status(404) = FixtureTransport.reply(.status(404), turn: 7) else {
            return XCTFail("a plain reply changed with the turn")
        }
    }
}
