import DistrictModel
import DistrictNetwork
import Foundation

/// One message, as far as it decides what goes out and to whom.
struct OutgoingMessage: Hashable {
    let channel: String
    let to: String
    let body: String
    var subject: String?
    var mediaUrls: [String] = []
    /// The WhatsApp number the reply goes out on, when the window read named one.
    var senderId: String?
    /// A WhatsApp template's id, with the values it is sent with.
    var templateId: String?
    var variables: [String] = []
}

/// The idempotency keys of Inbox sends whose answer never came.
///
/// ⛔ A SEND COSTS MONEY AND REACHES A PERSON. When a message went out and its answer was lost,
/// pressing Send again must not send a second one, so the same message goes with the same key
/// and the service answers with the first.
///
/// ⛔ THE SAME WORDS CAN ALSO BE A NEW MESSAGE, which an old key would swallow. So the keys
/// belong to one draft, and all of them end with it: on a send that succeeded, when the box is
/// emptied, and when a form opens again.
///
/// ⚠️ A REFUSAL KEEPS THE KEY. The service frees a key it refused, so the next try with it is
/// sent as usual, and an earlier try of the same message may still be the one that went out.
///
/// ⚠️ ONE PER PROCESS, ON ``AppContainer``, AND NOT ON THE THREAD'S MODEL: opening another
/// conversation drops that model while the unsent text stays in the saved draft.
@MainActor
final class InboxSendKeys {
    private var keys: [String: RetryKey<OutgoingMessage>] = [:]
    private var sending: [String: OutgoingMessage] = [:]

    /// Run `request`, which sends `message`, with the key this message has in `draft`.
    func send(
        _ message: OutgoingMessage,
        draft: String,
        _ request: () async -> Result<SentMessage, ApiError>
    ) async -> Result<SentMessage, ApiError> {
        let key = keys[draft, default: RetryKey()].key(for: message)
        sending[draft] = message
        let outcome = await SendKeyTransport.$key.withValue(key, operation: request)
        if sending[draft] == message {
            sending[draft] = nil
        }
        switch outcome {
        case .success:
            keys[draft]?.succeeded(message)
            draftEnded(draft)
        case let .failure(error) where Self.asksToLookFirst(error):
            keys[draft]?.succeeded(message)
        case .failure:
            break
        }
        return outcome
    }

    /// What is sent from `draft` next is a new message, whatever it says.
    func draftEnded(_ draft: String) {
        keys[draft]?.draftEnded(sending: sending[draft])
    }

    /// The service cannot tell whether the message went out, never sends with this key again,
    /// and asks the writer to look at the conversation first.
    ///
    /// ⛔ ONLY WHEN THE SCREEN SAYS SO. This core has no French sentence for the code, so in
    /// French the key stays and the same words are refused rather than sent without a warning.
    private static func asksToLookFirst(_ error: ApiError) -> Bool {
        error.code == "message_send_unconfirmed" && error.localizedMessage != nil
    }
}

/// Puts the idempotency key of an Inbox send into its request.
///
/// ⚠️ HERE BECAUSE DistrictCore's SEND REQUESTS TAKE NO KEY and only the core can build one.
/// Once they do, the key is an argument and this goes.
struct SendKeyTransport: HTTPTransport {
    /// The key of the send this task is making.
    @TaskLocal static var key: String?

    let base: any HTTPTransport

    func send(_ request: HTTPRequest, followRedirects: Bool) async throws -> HTTPResponse {
        try await base.send(Self.keyed(request), followRedirects: followRedirects)
    }

    private static func keyed(_ request: HTTPRequest) -> HTTPRequest {
        guard let key, request.method == .post, request.url.path.hasSuffix("/messages/send"),
              case var .object(fields) = JSONWire.decode(request.body) else { return request }
        fields["idempotencyKey"] = .string(key)
        guard let body = try? JSONWire.encode(.object(fields)) else { return request }
        return HTTPRequest(method: request.method, url: request.url, headers: request.headers, body: body)
    }
}
