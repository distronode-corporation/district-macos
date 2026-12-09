import DistrictNetwork
import Foundation

/// A transport that answers the app from the service's recorded responses (`contracts/`), by
/// method and path, for the screen snapshot tests.
///
/// ⚠️ A REQUEST NO RULE ANSWERS GETS A 404 ENVELOPE AND IS RECORDED, and ``ScreenSnapshotCase``
/// prints every one after a screen settles, so a screen drawn half empty because a route was
/// never mapped says which route in the log instead of looking like a real empty state.
///
/// ⚠️ IT COUNTS REQUESTS IN FLIGHT, which is what ``ScreenSnapshotCase`` waits on before it
/// takes the picture: a screen whose reads have all answered and stayed quiet has drawn what
/// it is going to draw.
final class FixtureTransport: HTTPTransport, @unchecked Sendable {
    /// What a matched request is answered with.
    enum Reply: Sendable {
        /// A file under `contracts/`, e.g. `mobile/district-calls.json`, sent as it is.
        case fixture(String)
        /// A fixture's JSON object, changed by `edit` before it is sent.
        case edited(String, @Sendable (inout [String: Any]) -> Void)
        /// A literal JSON body.
        case json(String)
        /// A file under `contracts/` sent with `status`, for a refusal the service records as a
        /// body and classifies by its status (the dial's do-not-call is a 403).
        case recorded(String, status: Int)
        /// A status with the service's error envelope and its generic code for that class of
        /// status (`server_error` for a 5xx, `invalid_request` for a 4xx, both codes from
        /// `contracts/i18n/api-errors.json`).
        case status(Int)
        /// A status with the service's error envelope carrying one specific code from
        /// `contracts/i18n/api-errors.json`, for a screen that answers a code in its own words.
        case refusal(Int, code: String)
        /// One recording for an English request and another for a French one, chosen by the
        /// request's `Accept-Language`, where the service records both.
        case localized(en: String, fr: String)
        /// A fixture with its rows taken out: every list of objects in it, at the top or one
        /// level down (`data.items`), made empty, and every `total` and `count` made 0. The
        /// service's own answer for a tenant with nothing in it yet, where it records none.
        /// Other scalars keep their recorded values, so a route whose answer is mostly scalars
        /// is answered with the service's own new-workspace recording instead (`ScreenRules.empty`).
        case emptied(String)
        /// One reply per request the rule matches, in order, the last one repeating: a read
        /// that answers before a write and fails after it, for a model's "saved, but this
        /// screen could not refresh" state (#140). Nested sequences are not supported.
        indirect case sequence([Reply])
    }

    /// ⚠️ THE PATTERN IS KEPT AS TEXT AND COMPILED PER MATCH: a compiled `Regex` is not
    /// `Sendable`, and the rule tables are shared static values.
    struct Rule: Sendable {
        let method: HTTPMethod?
        let pattern: String
        /// The `op` a JSON body must carry, for the scheduling admin proxy, which sends every
        /// read and write to one path and names the operation in the body.
        var op: String?
        /// Query items the request must carry, each with this value (others may be present too),
        /// for two reads of one path told apart by their query (#147).
        var query: [String: String] = [:]
        let reply: Reply
    }

    private let lock = NSLock()
    private let rules: [Rule]
    private var inFlight = 0
    private var lastActivity = Date()
    private var unanswered: [String] = []
    private var sent: [String] = []
    /// How many requests each rule (by its index in ``rules``) has answered, for `.sequence`.
    private var answered: [Int: Int] = [:]

    /// - Parameter rules: tried in order, first match wins, so a specific path goes before a
    ///   general one.
    init(rules: [Rule]) {
        self.rules = rules
    }

    /// Every `METHOD path` no rule matched, in the order they were sent.
    var unansweredRequests: [String] {
        lock.withLock { unanswered }
    }

    /// Every `METHOD path` sent, in order.
    var sentRequests: [String] {
        lock.withLock { sent }
    }

    /// True when nothing is in flight and nothing has been sent or answered for `quiet`.
    func isIdle(for quiet: TimeInterval) -> Bool {
        lock.withLock { inFlight == 0 && Date().timeIntervalSince(lastActivity) >= quiet }
    }

    func send(_ request: HTTPRequest, followRedirects _: Bool) async throws -> HTTPResponse {
        let path = request.url.path
        let op = Self.op(of: request)
        let line = "\(request.method.rawValue) \(path)" + (op.map { " op=\($0)" } ?? "")
        lock.withLock {
            inFlight += 1
            lastActivity = Date()
            sent.append(line)
        }
        defer {
            lock.withLock {
                inFlight -= 1
                lastActivity = Date()
            }
        }
        guard let index = rules.firstIndex(where: { rule in
            (rule.method == nil || rule.method == request.method)
                && (rule.op == nil || rule.op == op)
                && Self.carries(rule.query, in: request.url)
                && path.wholeMatch(of: Self.compile(rule.pattern)) != nil
        }) else {
            lock.withLock { unanswered.append(line) }
            return Self.envelope(404, code: "not_found")
        }
        let turn: Int = lock.withLock {
            defer { answered[index, default: 0] += 1 }
            return answered[index, default: 0]
        }
        return try Self.response(Self.reply(rules[index].reply, turn: turn), french: Self.isFrench(request))
    }

    fileprivate static func compile(_ pattern: String) -> Regex<AnyRegexOutput> {
        // A pattern is a literal in a test file, so a typo is a programming error.
        do {
            return try Regex(pattern)
        } catch {
            preconditionFailure("not a regular expression: \(pattern) (\(error))")
        }
    }

    /// True when the URL's query has every item in `wanted`, each with that value.
    ///
    /// ⚠️ A RULE MATCHES ON THE PATH, AND ON THE QUERY ONLY WHEN IT NAMES ONE: one thread's
    /// draft and the workspace's draft list are both `GET /api/district/messages/drafts`, told
    /// apart by `threadKey` alone.
    private static func carries(_ wanted: [String: String], in url: URL) -> Bool {
        guard !wanted.isEmpty else { return true }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return wanted.allSatisfy { name, value in
            items.contains { $0.name == name && $0.value == value }
        }
    }

    private static func op(of request: HTTPRequest) -> String? {
        guard let body = request.body,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else { return nil }
        return object["op"] as? String
    }

    private static func isFrench(_ request: HTTPRequest) -> Bool {
        let language = request.headers.first { $0.key.caseInsensitiveCompare("Accept-Language") == .orderedSame }?.value
        return language?.lowercased().hasPrefix("fr") == true
    }

    /// The reply for a rule's `turn`th match (0 first): a sequence's entry, its last one
    /// repeating, or the reply itself.
    static func reply(_ reply: Reply, turn: Int) -> Reply {
        guard case let .sequence(replies) = reply, let last = replies.last else { return reply }
        return turn < replies.count ? replies[turn] : last
    }

    private static func response(_ reply: Reply, french: Bool) throws -> HTTPResponse {
        switch reply {
        case .sequence:
            // `reply(_:turn:)` resolves a sequence first; one inside another is not supported.
            preconditionFailure("a .sequence inside a .sequence")
        case let .localized(en, fr):
            return try ok(Fixtures.data(french ? fr : en))
        case let .emptied(name):
            let value = try JSONSerialization.jsonObject(with: Fixtures.data(name))
            return try ok(JSONSerialization.data(withJSONObject: emptied(value, depth: 0), options: [.sortedKeys]))
        case let .fixture(name):
            return try ok(Fixtures.data(name))
        case let .recorded(name, status):
            return try HTTPResponse(
                statusCode: status,
                headers: ["Content-Type": "application/json"],
                body: Fixtures.data(name)
            )
        case let .edited(name, edit):
            var object = try Fixtures.object(name)
            edit(&object)
            return try ok(JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
        case let .json(body):
            return ok(Data(body.utf8))
        case let .status(code):
            return envelope(code, code: code >= 500 ? "server_error" : "invalid_request")
        case let .refusal(status, code):
            return envelope(status, code: code)
        }
    }

    private static func emptied(_ value: Any, depth: Int) -> Any {
        if let rows = value as? [Any], rows.first is [String: Any] || rows.isEmpty {
            return [Any]()
        }
        guard depth < 2, var object = value as? [String: Any] else { return value }
        for (key, field) in object {
            if key == "total" || key == "count", field is NSNumber {
                object[key] = 0
            } else {
                object[key] = emptied(field, depth: depth + 1)
            }
        }
        return object
    }

    private static func ok(_ body: Data) -> HTTPResponse {
        HTTPResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: body)
    }

    private static func envelope(_ status: Int, code: String) -> HTTPResponse {
        HTTPResponse(
            statusCode: status,
            headers: ["Content-Type": "application/json"],
            // The service's shape: `error` and `code` both present (DeleteAccountModelTests'
            // envelope); the screens that word a code themselves read `code`.
            body: Data(#"{"success":false,"error":"\#(code)","code":"\#(code)"}"#.utf8)
        )
    }
}

extension FixtureTransport.Rule {
    /// A rule for a path matched whole by `pattern`, a regular expression (`[^/]+` for an id).
    static func get(_ pattern: String, _ reply: FixtureTransport.Reply) -> Self {
        Self(method: .get, pattern: pattern, op: nil, reply: reply)
    }

    /// A GET of `pattern` whose query carries every item in `query`, each with that value.
    static func get(_ pattern: String, query: [String: String], _ reply: FixtureTransport.Reply) -> Self {
        Self(method: .get, pattern: pattern, op: nil, query: query, reply: reply)
    }

    static func any(_ pattern: String, _ reply: FixtureTransport.Reply) -> Self {
        Self(method: nil, pattern: pattern, op: nil, reply: reply)
    }

    /// The scheduling admin proxy's `op`, answered with `reply`.
    static func scheduling(_ op: String, _ reply: FixtureTransport.Reply) -> Self {
        Self(method: .post, pattern: "/api/district/scheduling/admin", op: op, reply: reply)
    }
}

/// The contract fixtures, read from the test bundle (`contracts/` is a folder resource).
///
/// ⛔ FROM THE BUNDLE, NOT THE SOURCE TREE: the test host runs in the App Sandbox.
enum Fixtures {
    enum Missing: Error {
        case fixture(String)
    }

    static func url(_ name: String) throws -> URL {
        let root = Bundle(for: FixtureTransport.self).resourceURL?.appendingPathComponent("contracts")
        guard let file = root?.appendingPathComponent(name), FileManager.default.fileExists(atPath: file.path) else {
            throw Missing.fixture(name)
        }
        return file
    }

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: url(name))
    }

    static func object(_ name: String) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data(name)) as? [String: Any] else {
            throw Missing.fixture(name)
        }
        return object
    }
}
