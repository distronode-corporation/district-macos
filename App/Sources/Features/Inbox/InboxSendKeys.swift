import DistrictModel
import DistrictNetwork
import Foundation
import SwiftUI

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

/// One composer's text, from the first word until it is sent or cleared: a thread's reply box, a
/// template sheet, a new message. ⚠️ A CLASS FOR ITS IDENTITY: two windows on one conversation
/// are two drafts.
@MainActor
final class SendDraft {
    let conversation: String

    init(_ conversation: String) {
        self.conversation = conversation
    }
}

/// The idempotency keys of Inbox sends whose answer never came.
///
/// ⛔ A SEND COSTS MONEY AND REACHES A PERSON. When a message went out and its answer was lost,
/// pressing Send again must not send a second one, so the same message goes with the same key
/// and the service answers with the first.
///
/// ⛔ THE SAME WORDS CAN ALSO BE A NEW MESSAGE, which an old key would swallow. So a key belongs
/// to a ``SendDraft`` and ends with it: on a send that succeeded, when the box is emptied, and
/// when a form opens again. ⛔ An answer ends its own key and its own draft, never those of
/// another window on the same conversation.
///
/// ⚠️ A REFUSAL KEEPS THE KEY. The service frees a key it refused, so the next try with it is
/// sent as usual, and an earlier try of the same message may still be the one that went out.
///
/// ⚠️ ON ``AppContainer`` AND NOT ON THE THREAD'S MODEL: opening another conversation drops that
/// model while the unsent text stays in the saved draft, and the next screen takes the key over.
///
/// ⛔ AND ONLY FOR THE SIGNED-IN SESSION (``sessionEnded()``). The service knows a key by its
/// workspace, so the next person here would get the last one's answer for a reply of their own.
@MainActor
final class InboxSendKeys {
    private struct Entry {
        let key: String
        /// The composer that sent it last; nil once its screen is gone.
        weak var draft: SendDraft?
        var inFlight = 0
        /// How often the service answered that it cannot tell whether this went out.
        var unconfirmed = 0
    }

    private var entries: [String: [OutgoingMessage: Entry]] = [:]
    private var session = 0

    /// Run `request`, which sends `message`, with the key this message has.
    func send(
        _ message: OutgoingMessage,
        from draft: SendDraft,
        _ request: () async -> Result<SentMessage, ApiError>
    ) async -> Result<SentMessage, ApiError> {
        let session = session
        var entry = entries[draft.conversation]?[message] ?? Entry(key: UUID().uuidString.lowercased())
        entry.draft = draft
        entry.inFlight += 1
        entries[draft.conversation, default: [:]][message] = entry

        let outcome = await SendKeyTransport.$key.withValue(entry.key, operation: request)
        guard session == self.session else {
            // ⛔ THE ANSWER BELONGS TO SOMEBODY WHO SIGNED OUT. A success would clear the draft
            // of whoever is signed in now.
            return .failure(.http(status: 401, message: nil))
        }
        finish(message, key: entry.key, from: draft, outcome)
        return outcome
    }

    private func finish(
        _ message: OutgoingMessage,
        key: String,
        from draft: SendDraft,
        _ outcome: Result<SentMessage, ApiError>
    ) {
        if var entry = entries[draft.conversation]?[message], entry.key == key {
            entry.inFlight -= 1
            switch outcome {
            case .success:
                entries[draft.conversation]?[message] = nil
            case let .failure(error):
                entry.unconfirmed += error.code == SendErrorCode.unconfirmed ? 1 : 0
                entries[draft.conversation]?[message] = entry
            }
        }
        if case .success = outcome {
            draftEnded(draft)
        }
    }

    /// What is sent from `draft` next is a new message, whatever it says.
    ///
    /// ⚠️ A SEND STILL ON ITS WAY KEEPS ITS KEY, since its answer can yet be lost. A key whose
    /// screen is gone ends too: `draft` is what took that screen's text over.
    func draftEnded(_ draft: SendDraft) {
        entries[draft.conversation] = entries[draft.conversation]?.filter { _, entry in
            entry.inFlight > 0 || (entry.draft != nil && entry.draft !== draft)
        }
    }

    /// True when the service has now said twice that it cannot tell whether `message` went out: once,
    /// and again when the same message was sent to ask. It never sends with this key, so only a
    /// person can decide to send it anyway.
    func asksBeforeSending(
        _ message: OutgoingMessage,
        from draft: SendDraft,
        after outcome: Result<SentMessage, ApiError>
    ) -> Bool {
        guard case let .failure(error) = outcome, error.code == SendErrorCode.unconfirmed else { return false }
        return (entries[draft.conversation]?[message]?.unconfirmed ?? 0) > 1
    }

    /// A person confirmed that `message` is to be sent although it may have gone out already.
    func startOver(_ message: OutgoingMessage, from draft: SendDraft) {
        guard entries[draft.conversation]?[message]?.inFlight == 0 else { return }
        entries[draft.conversation]?[message] = nil
    }

    /// Nobody is signed in any more, or somebody else is about to be.
    func sessionEnded() {
        session += 1
        entries = [:]
    }
}

/// A thread's two drafts, their keys, and the message each asks about before it is sent again.
struct ComposerSends {
    let keys: InboxSendKeys
    let reply: SendDraft
    let template: SendDraft
    var replyQuestion: OutgoingMessage?
    var templateQuestion: OutgoingMessage?

    @MainActor
    init(keys: InboxSendKeys, target: ThreadTarget) {
        self.keys = keys
        reply = SendDraft("\(target.workspaceId)\n\(target.threadKey)")
        template = SendDraft(reply.conversation + "\ntemplate")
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
    /// Asks before `message` is sent although it may have gone out already.
    ///
    /// ⚠️ THE MESSAGE IS HANDED TO `send`, because the dismissal clears the question first.
    func resendQuestion(
        _ message: OutgoingMessage?,
        onDismiss: @escaping @MainActor () -> Void,
        send: @escaping @MainActor (OutgoingMessage) -> Void
    ) -> some View {
        confirmationDialog(
            InboxCopy.sendUnconfirmed,
            isPresented: .dialog(message != nil, onDismiss: onDismiss),
            titleVisibility: .visible,
            presenting: message
        ) { message in
            Button(InboxCopy.sendAgain) { send(message) }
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
