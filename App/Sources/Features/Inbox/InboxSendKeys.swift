import DistrictModel
import DistrictNetwork
import Foundation
import SwiftUI

/// One message, as far as it decides what goes out and to whom.
struct OutgoingMessage {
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

    /// ⛔ COMPARED AS BYTES, NEVER AS STRINGS: Swift calls a composed and a decomposed "é" equal,
    /// and the service, which compares what it received, refuses the key for the second.
    var bytes: [Data?] {
        let fields = [channel, to, body, subject, senderId, templateId, String(mediaUrls.count)]
        return (fields + mediaUrls + variables).map { $0.map { Data($0.utf8) } }
    }

    /// What a person typed of it.
    var words: [Data?] {
        [body, subject].map { $0.map { Data($0.utf8) } }
    }
}

/// One press of Send, frozen: who was signed in, which draft, what it said, and its key.
struct SendAttempt {
    let session: Int
    let draft: UUID
    let message: OutgoingMessage
    let key: String

    /// True when `message` in `draft` is exactly what was sent.
    func holds(_ message: OutgoingMessage?, in draft: UUID) -> Bool {
        self.draft == draft && self.message.bytes == message?.bytes
    }
}

/// The idempotency keys of the Inbox's sends.
///
/// ⛔ A SEND COSTS MONEY AND REACHES A PERSON. When a message went out and its answer was lost,
/// pressing Send again must not send a second one, so the same message goes with the same key
/// and the service answers with the first.
///
/// ⛔ A KEY IS FOUND THROUGH ITS DRAFT'S ID, NEVER THROUGH EQUAL WORDS. Each composer's text has
/// an id of its own from the first word; it gets a new one when it was sent or emptied. Two
/// windows with the same words are two messages.
///
/// ⚠️ A KEY STAYS AFTER ITS SEND SUCCEEDED: a second window that restored the same draft still
/// shows it, and its Send must get the first one's answer rather than send again.
///
/// ⛔ ONLY FOR THE SIGNED-IN SESSION (``sessionEnded()``). The service knows a key by its
/// workspace, so the next person here would get the last one's answer for a reply of their own.
@MainActor
final class InboxSendKeys {
    private struct Key {
        let value: String
        /// How often the service answered that it cannot tell whether this went out.
        var unconfirmed = 0
    }

    private var keys: [UUID: [[Data?]: Key]] = [:]
    let saved = SavedReplies()
    private(set) var session = 0

    /// Sending `message` from `draft`, with the key it has there or a new one.
    func attempt(_ message: OutgoingMessage, from draft: UUID) -> SendAttempt {
        let key = keys[draft]?[message.bytes] ?? Key(value: UUID().uuidString.lowercased())
        keys[draft, default: [:]][message.bytes] = key
        return SendAttempt(session: session, draft: draft, message: message, key: key.value)
    }

    /// Run `request`, which sends `attempt`, with its key.
    func send(
        _ attempt: SendAttempt,
        _ request: () async -> Result<SentMessage, ApiError>
    ) async -> Result<SentMessage, ApiError> {
        let outcome = await SendKeyTransport.$key.withValue(attempt.key, operation: request)
        guard attempt.session == session else {
            // ⛔ THE ANSWER BELONGS TO SOMEBODY WHO SIGNED OUT. A success would clear the draft
            // of whoever is signed in now.
            return .failure(.http(status: 401, message: nil))
        }
        if case let .failure(error) = outcome, error.code == SendErrorCode.unconfirmed {
            keys[attempt.draft]?[attempt.message.bytes]?.unconfirmed += 1
        }
        return outcome
    }

    /// True when the service has now said twice that it cannot tell whether `attempt` went out: once,
    /// and again when it was sent to ask. It never sends with this key, so only a person can
    /// decide to send it anyway.
    func asksBeforeSending(_ attempt: SendAttempt, after error: ApiError) -> Bool {
        guard error.code == SendErrorCode.unconfirmed else { return false }
        return (keys[attempt.draft]?[attempt.message.bytes]?.unconfirmed ?? 0) > 1
    }

    /// A person confirmed that `attempt` is to be sent although it may have gone out already.
    func startOver(_ attempt: SendAttempt) {
        keys[attempt.draft]?[attempt.message.bytes] = nil
    }

    /// The draft of a box whose words changed while `attempt` was sent: a new one, with the keys of
    /// its other tries.
    func draft(after attempt: SendAttempt) -> UUID {
        let next = UUID()
        keys[next] = keys[attempt.draft]
        keys[next]?[attempt.message.bytes] = nil
        return next
    }

    /// Nobody is signed in any more, or somebody else is about to be.
    func sessionEnded() {
        session += 1
        keys = [:]
        saved.forget()
    }
}

/// A thread's two drafts, and the send each asks about before it is made again.
struct ComposerSends {
    let keys: InboxSendKeys
    let conversation: String
    /// The session this screen was opened in.
    let session: Int
    var reply = UUID()
    var template = UUID()
    /// The saved reply this composer wrote or restored; empty when it has none.
    var saved: Set<DraftMark> = []
    var replyQuestion: SendAttempt?
    var templateQuestion: SendAttempt?

    @MainActor
    init(keys: InboxSendKeys, target: ThreadTarget) {
        self.keys = keys
        conversation = "\(target.workspaceId)\n\(target.threadKey)"
        session = keys.session
    }

    /// False once the person this screen was opened for has signed out.
    @MainActor var isCurrent: Bool {
        session == keys.session
    }
}

/// The send route's two answers for a key whose message may have gone out.
enum SendErrorCode {
    static let inProgress = "message_send_in_progress"
    static let unconfirmed = "message_send_unconfirmed"

    static func mayHaveGoneOut(_ error: ApiError) -> Bool {
        error.code == inProgress || error.code == unconfirmed
    }
}

extension FailureText {
    /// What a failed send says.
    ///
    /// ⚠️ TWO SENTENCES FROM THIS APP'S CATALOG, the website's word for word: the pinned
    /// DistrictCore does not know their codes, and in French it would name no reason at all.
    static func fromSend(_ error: ApiError) -> FailureText {
        switch error.code {
        case SendErrorCode.inProgress: FailureText(message: InboxCopy.sendInProgress, action: .retry)
        case SendErrorCode.unconfirmed: FailureText(message: InboxCopy.sendUnconfirmed, action: .none)
        default: from(error)
        }
    }
}

extension View {
    /// Asks before `attempt` is made again although it may have gone out already.
    ///
    /// ⚠️ THE ATTEMPT IS HANDED TO `send`, because the dismissal clears the question first.
    func resendQuestion(
        _ attempt: SendAttempt?,
        onDismiss: @escaping @MainActor () -> Void,
        send: @escaping @MainActor (SendAttempt) -> Void
    ) -> some View {
        confirmationDialog(
            InboxCopy.sendUnconfirmed,
            isPresented: .dialog(attempt != nil, onDismiss: onDismiss),
            titleVisibility: .visible,
            presenting: attempt
        ) { attempt in
            Button(InboxCopy.sendAgain) { send(attempt) }
            Button(InboxCopy.cancel, role: .cancel) {}
        }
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
