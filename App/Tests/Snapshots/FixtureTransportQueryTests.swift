@testable import DistrictMac
import DistrictNetwork
import XCTest

/// Two reads of one path that differ by their query are answered apart (#147): one thread's
/// draft (`messages/drafts?threadKey=...`) and the workspace's draft list (`messages/drafts`).
final class FixtureTransportQueryTests: XCTestCase {
    private static let base = "https://api.invalid/api/district/messages/drafts?workspaceId=ws_1"

    private let transport = FixtureTransport(rules: [
        .get("/api/district/messages/drafts", query: ["threadKey": "contact:one"], .json(#"{"which":"draft"}"#)),
        .get("/api/district/messages/drafts", .json(#"{"which":"list"}"#)),
    ])

    private func which(_ url: String) async throws -> String? {
        let request = try HTTPRequest(method: .get, url: XCTUnwrap(URL(string: url)), headers: [:], body: nil)
        let response = try await transport.send(request, followRedirects: false)
        let object = try JSONSerialization.jsonObject(with: XCTUnwrap(response.body)) as? [String: Any]
        return object?["which"] as? String
    }

    func testTheThreadKeyPicksTheDraftAndItsAbsenceTheList() async throws {
        let draft = try await which(Self.base + "&threadKey=contact:one")
        let list = try await which(Self.base)
        XCTAssertEqual(draft, "draft")
        XCTAssertEqual(list, "list")
    }

    /// ⚠️ A QUERY RULE NEEDS THE VALUE, NOT ONLY THE NAME: another thread's draft is not this one.
    func testAnotherThreadsKeyIsNotThisRule() async throws {
        let other = try await which(Self.base + "&threadKey=contact:two")
        XCTAssertEqual(other, "list")
    }
}
