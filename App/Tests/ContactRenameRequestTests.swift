@testable import DistrictMac
import DistrictModel
import XCTest

/// What a rename puts on the wire.
@MainActor
final class ContactRenameRequestTests: XCTestCase {
    /// ⛔ NOTHING THAT WAS ON SCREEN GOES BACK. The email or the notes may have been changed on
    /// the web since this contact was read, and a rename that carried them would undo that.
    func testARenameSendsTheIdTheWorkspaceAndTheNameOnly() async throws {
        let transport = ParityTransport()
        let detail = try XCTUnwrap(String(
            data: Fixtures.data("mobile/district-contact-detail.json"),
            encoding: .utf8
        ))
        transport.on(.get, "/contacts/get", 200, detail)
        transport.on(.patch, "/contacts/update", 200, #"{"success":true}"#)
        let model = await ContactDetailModel(
            container: ParityFixtures.container(transport),
            workspaceId: "ws_1",
            contactId: "contact_contract_1",
            role: .client
        )
        await model.load()
        guard case let .content(loaded) = model.state else {
            return XCTFail("contact not loaded: \(model.state)")
        }
        XCTAssertNotNil(loaded.contact.email ?? loaded.contact.phoneNumber, "the contact has more to send")

        await model.rename(to: "  Ada Lovelace  ")

        let update = try XCTUnwrap(transport.requests(to: "/contacts/update").first)
        XCTAssertEqual(update.method, .patch)
        XCTAssertEqual(update.json as? [String: String], [
            "contactId": "contact_contract_1",
            "workspaceId": "ws_1",
            "name": "Ada Lovelace",
        ])
    }
}
