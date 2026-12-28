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

    /// True when a person wrote exactly this message, whichever number it goes out on.
    ///
    /// ⛔ COMPARED AS BYTES, NEVER AS STRINGS: Swift calls a composed and a decomposed "é" equal,
    /// and the service refuses the key of one for the other.
    func says(_ other: OutgoingMessage?) -> Bool {
        content == other?.content
    }

    /// True when `body` and `subject` are still exactly the ones of this message.
    func holds(body: String, subject: String?) -> Bool {
        Self.bytes([self.body, self.subject]) == Self.bytes([body, subject])
    }

    private var content: [Data?] {
        Self.bytes([channel, to, body, subject, templateId, String(mediaUrls.count)] + mediaUrls + variables)
    }

    private static func bytes(_ fields: [String?]) -> [Data?] {
        fields.map { $0.map { Data($0.utf8) } }
    }
}

/// A send as its first press froze it: who was signed in, what goes out, and its idempotency key.
struct SendAttempt {
    let session: Int
    let message: OutgoingMessage
    /// ⛔ LOWERCASED, as every key of this app is: `uuidString` is uppercase.
    let key = UUID().uuidString.lowercased()
    /// How often the service answered that it cannot tell whether this went out.
    var unconfirmed = 0
}

/// What one open composer (a reply box, a template form, a new message) knows about its send whose
/// answer has not come.
///
/// ⛔ A SEND COSTS MONEY AND REACHES A PERSON. When a message went out and its answer was lost,
/// Send pressed again must not send a second one: the same message goes again exactly as the
/// first time, with the same key, and the service answers with the first.
///
/// ⚠️ IN THIS COMPOSER'S MEMORY AND NOWHERE ELSE. Other words are another message, and so are the
/// same words after a send that succeeded, in an emptied box, in another window, or in a draft
/// restored in a reopened one.
struct ComposerSend {
    private(set) var attempt: SendAttempt?
    /// The attempt to ask about before it is made again although it may have gone out already.
    private(set) var question: SendAttempt?

    /// The attempt that sends `message`: the last one when it says the same, else a new one.
    ///
    /// ⛔ `asked` IS THE ONE A PERSON CONFIRMED IN THE QUESTION. It goes out with a new key, and only
    /// while it is still this composer's and `message` still says it; otherwise nil, nothing is sent.
    mutating func start(_ message: OutgoingMessage, session: Int, again asked: SendAttempt?) -> SendAttempt? {
        question = nil
        let same = attempt.flatMap { $0.session == session && $0.message.says(message) ? $0 : nil }
        if let asked {
            guard let same, same.key == asked.key else { return nil }
            attempt = SendAttempt(session: session, message: same.message)
        } else if same == nil {
            attempt = SendAttempt(session: session, message: message)
        }
        return attempt
    }

    /// `sent` failed. The question comes when the service could not tell a second time: once, and
    /// again when the same message was sent to ask. It never sends with this key, so only a
    /// person can decide to send it anyway.
    ///
    /// ⚠️ A REFUSAL KEEPS THE KEY. The service frees a key it refused, so the next try goes out as
    /// usual, and an earlier try of the same message may still be the one that went out.
    mutating func failed(_ sent: SendAttempt, _ error: ApiError, now message: OutgoingMessage?) {
        guard sent.key == attempt?.key, error.code == SendErrorCode.unconfirmed else { return }
        attempt?.unconfirmed += 1
        if let attempt, attempt.unconfirmed > 1, attempt.message.says(message) {
            question = attempt
        }
    }

    /// `sent` went out, so the next message is new, whatever it says.
    mutating func succeeded(_ sent: SendAttempt) {
        guard sent.key == attempt?.key else { return }
        end()
    }

    /// The composer was emptied, or its attempt is over.
    mutating func end() {
        attempt = nil
        question = nil
    }

    /// The composer now says `message`; a question about another one closes.
    mutating func changed(to message: OutgoingMessage?) {
        if question?.message.says(message) == false {
            question = nil
        }
    }

    mutating func dismissQuestion() {
        question = nil
    }
}

/// Which sign-in this is, so an answer that comes after a sign-out can be told from this one's.
@MainActor
final class SessionNumber {
    private(set) var value = 0

    func ended() {
        value += 1
    }

    /// What `work` answered, or nil when the session ended while it ran: then nothing of it may be
    /// shown, cleared or opened, and no further request made, in front of the next person.
    func during<Answer>(_ work: @MainActor () async -> Answer) async -> Answer? {
        let started = value
        let answer = await work()
        return started == value ? answer : nil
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
