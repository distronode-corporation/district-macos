import DistrictAuthCore
@testable import DistrictMac
import DistrictNetwork
import Foundation

/// The send and drafts routes as the service behaves: a key delivers once and is refused for other
/// bytes, and each person has one saved draft with a new revision per save.
final class FakeInboxService: HTTPTransport, @unchecked Sendable {
    static let firstPerson = "first"
    static let generated = "Thank you for your message."

    private struct Row {
        let body: String
        let revision: String
    }

    private struct Route: Hashable {
        let method: String
        let suffix: String

        init(_ method: HTTPMethod, _ suffix: String) {
            self.method = method.rawValue
            self.suffix = suffix
        }
    }

    private let lock = NSLock()
    private var messages: [(key: String, body: String)] = []
    private var rows: [String: Row] = [:]
    private var saves = 0
    private var counts: [Route: Int] = [:]
    private var lost: Set<Route> = []
    private var refused: Set<Route> = []
    private var gates: [Route: ParityGate] = [:]
    private var telling = true

    /// Every message a customer received, in order.
    var delivered: [String] {
        lock.withLock { messages.map(\.body) }
    }

    var savedBody: String? {
        savedBody(of: Self.firstPerson)
    }

    func savedBody(of person: String) -> String? {
        lock.withLock { rows[person]?.body }
    }

    /// While true, every send is answered with "may already have been sent".
    var cannotTell: Bool {
        get { lock.withLock { !telling } }
        set { lock.withLock { telling = !newValue } }
    }

    func count(_ method: HTTPMethod, _ suffix: String) -> Int {
        lock.withLock { counts[Route(method, suffix)] ?? 0 }
    }

    /// The next request does its work, and its answer never arrives.
    func lose(_ method: HTTPMethod, _ suffix: String) {
        lock.withLock { _ = lost.insert(Route(method, suffix)) }
    }

    /// The next request does nothing and says so.
    func refuse(_ method: HTTPMethod, _ suffix: String) {
        lock.withLock { _ = refused.insert(Route(method, suffix)) }
    }

    /// The next request does its work when the gate opens.
    func hold(_ method: HTTPMethod, _ suffix: String) -> ParityGate {
        let gate = ParityGate()
        lock.withLock { gates[Route(method, suffix)] = gate }
        return gate
    }

    func saveElsewhere(_ body: String, by person: String = firstPerson) {
        lock.withLock { save(body, by: person) }
    }

    func send(_ request: HTTPRequest, followRedirects: Bool) async throws -> HTTPResponse {
        _ = followRedirects
        let suffix = "/" + request.url.path.split(separator: "/").suffix(2).joined(separator: "/")
        let route = Route(request.method, suffix)
        let gate = lock.withLock {
            counts[route, default: 0] += 1
            return gates.removeValue(forKey: route)
        }
        await gate?.wait()
        let (status, answer) = lock.withLock { () -> (Int, [String: Any]) in
            if refused.remove(route) != nil {
                return (500, [:])
            }
            let answer = self.answer(route, request)
            return lost.remove(route) == nil ? answer : (500, [:])
        }
        return try HTTPResponse(
            statusCode: status,
            headers: ["Content-Type": "application/json"],
            body: JSONSerialization.data(withJSONObject: answer)
        )
    }

    private func answer(_ route: Route, _ request: HTTPRequest) -> (Int, [String: Any]) {
        let json = request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        let body = json["body"] as? String ?? ""
        let person = request.headers.first { $0.key.lowercased() == "authorization" }?
            .value.replacingOccurrences(of: "Bearer ", with: "") ?? ""
        switch (route.method, route.suffix) {
        case ("POST", "/messages/send"):
            return deliver(body, key: json["idempotencyKey"] as? String ?? "")
        case ("POST", "/messages/draft"):
            return (200, ["success": true, "draft": Self.generated])
        case ("PUT", "/messages/drafts"):
            save(body, by: person)
            return (200, ["success": true, "draft": draft(of: person)])
        case ("GET", "/messages/drafts"):
            return (200, ["success": true, "draft": draft(of: person)])
        case ("DELETE", "/messages/drafts"):
            rows[person] = nil
            return (200, ["success": true])
        case let ("GET", suffix) where suffix.hasSuffix("/timeline"):
            return (200, Self.object(ParityFixtures.timeline))
        case let ("GET", suffix) where suffix.hasSuffix("/contacts"):
            return (200, ["success": true, "contacts": [Any](), "total": 0, "limit": 50, "offset": 0])
        default:
            return (404, [:])
        }
    }

    private func deliver(_ body: String, key: String) -> (Int, [String: Any]) {
        guard telling else { return (409, ["success": false, "code": "message_send_unconfirmed"]) }
        if let first = messages.first(where: { $0.key == key }) {
            guard Array(first.body.utf8) == Array(body.utf8) else {
                return (400, ["success": false, "code": "invalid_request"])
            }
        } else {
            messages.append((key, body))
        }
        return (200, Self.object(ParityFixtures.sent))
    }

    private func save(_ body: String, by person: String) {
        saves += 1
        rows[person] = Row(body: body, revision: "2026-12-27T10:00:00.\(100 + saves)Z")
    }

    private func draft(of person: String) -> Any {
        guard let row = rows[person] else { return NSNull() }
        return [
            "threadKey": "addr:14165550177",
            "body": row.body,
            "subject": NSNull(),
            "mediaUrls": [String](),
            "updatedAt": row.revision,
        ] as [String: Any]
    }

    private static func object(_ json: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }
}

@MainActor
extension FakeInboxService {
    /// The app's own object graph on this service, signed in as ``firstPerson``.
    func container() async -> AppContainer {
        let container = AppContainer(
            baseURL: URL(string: "https://api.invalid")!,
            microphone: FakeMicrophoneAccess(status: .denied),
            transport: self,
            tokenStore: InMemoryTokenStore()
        )
        await Self.signIn(container, as: Self.firstPerson)
        return container
    }

    static func signIn(_ container: AppContainer, as person: String) async {
        let later = Int64(Date().timeIntervalSince1970 * 1000) + 3_600_000
        await container.coordinator.adopt(
            NativeTokens(
                accessToken: person,
                accessTokenExpiresAt: later,
                refreshToken: "refresh",
                refreshTokenExpiresAt: later
            ),
            deviceId: container.deviceId
        )
    }
}
