import DistrictModel
import Foundation

/// The channel choice, and the one place in this client where a channel is DERIVED
/// from the shape of an address.
///
/// ⛔ THIS IS THE EXCEPTION ``ReplyTarget`` EXISTS TO FORBID EVERYWHERE ELSE, AND IT
/// IS CORRECT HERE FOR ONE REASON: THERE IS NO SERVER ANSWER TO CARRY. Every other
/// producer of a ``ReplyTarget`` reads `canSms`/`canEmail` off a row the server
/// computed, ``ConversationSummary/replyTargets`` from `conversations`,
/// ``ResolvedThread/replyTarget`` from `messages/{id}`, because a thread that exists
/// has a server-decided answer about how it can be reached. An address the operator
/// has just typed has NO THREAD, no `Contact` row of its own necessarily, and
/// therefore no such answer: there is nothing to ask and nothing to carry. The
/// alternative is not "ask the server", it is "refuse to let anyone start a
/// conversation", which is the gap this sheet closes.
///
/// ⛔ SO THE DERIVATION IS CONFINED TO ``ComposeRecipient/typed(_:)`` AND MUST STAY
/// THERE. A picked contact takes its choices from the CRM's own columns
/// (``Contact/phoneNumber``, ``Contact/email``) rather than from an `@` test, because
/// for that recipient a stored answer DOES exist and a derivation beside it would be a
/// second, disagreeing decision about the same value. ⛔ And nothing here may be
/// copied into the thread screen, the search path or the notification path: all three
/// have a server answer, and ignoring it produces a known bug (a reply box deciding
/// that a customer who had only ever emailed cannot be texted).
///
/// ⚠️ THE SERVER'S OWN FALLBACK IS THE SAME TEST, WHICH IS WHY IT IS THE RIGHT ONE.
/// `messages/{id}` picks the reply channel from the stored `type` first and falls back
/// to email when the counterpart is an email address and SMS otherwise, and the
/// server's address normaliser decides that on an `@`. Matching it means a typed address and
/// the thread it creates agree about the channel from the first message onwards.
extension ComposeModel {
    /// Every channel the armed recipient can be reached on, best first.
    ///
    /// ⛔ ORDERED SMS-FIRST FOR A CONTACT WITH BOTH, WHICH IS THE OPPOSITE ORDERING
    /// PROBLEM FROM A REPLY AND THEREFORE A DIFFERENT ANSWER. `replyTargets` prefers
    /// the channel the customer has already used, because answering an email by text
    /// is a surprise; here there is no history to follow, and the ordering falls back
    /// to the same SMS-first default `replyTargets` uses when `channels` is empty.
    /// ⚠️ Both choices are drawn, so nothing is hidden behind the default.
    ///
    /// ⚠️ A CONTACT WITH NEITHER ADDRESS PRODUCES AN EMPTY LIST AND CANNOT BE SENT TO.
    /// The CRM is email-first and admits phone-less rows, so a row with no email and no
    /// number is legal; ``canSendNow`` refuses rather than the sheet offering a Send
    /// whose request has no `to`.
    var channelChoices: [ReplyTarget] {
        // ⚠️ UNWRAPPED FIRST RATHER THAN SWITCHED OVER THE OPTIONAL. Matching an enum's
        // cases directly against an `Optional` of it works for simple cases and reads
        // ambiguously with associated values; one `guard` costs a line and cannot be
        // misread.
        guard let recipient else { return [] }
        switch recipient {
        case let .contact(contact):
            return Self.choices(for: contact)
        case let .typed(address):
            return [ReplyTarget(to: address, channel: Self.derivedChannel(of: address))]
        }
    }

    /// The pair the send will use.
    var target: ReplyTarget? {
        let choices = channelChoices
        guard choices.indices.contains(selectedChannel) else { return nil }
        return choices[selectedChannel]
    }

    /// True when the outgoing channel is email, and therefore needs a subject.
    ///
    /// ⛔ THE SAME RULE THE THREAD COMPOSER ENFORCES, AND FOR THE SAME REASON:
    /// `messages/send` substitutes "Message from District" for an absent or blank
    /// subject and DELIVERS, so this is the last place a missing one can be caught. A
    /// first email to a customer titled with our own literal is worse here than in a
    /// reply, because it is the first thing they ever see from this workspace.
    var requiresSubject: Bool {
        target?.channel == MessageChannel.email
    }

    /// ⚠️ A CONTACT'S STORED COLUMNS, NEVER AN `@` TEST. See the ⛔ on this extension:
    /// for a contact a stored answer exists, so deriving one beside it would be a
    /// second decision about the same value.
    /// ⚠️ Blank is treated as absent, because both columns are free text on a row an
    /// operator can edit and a whitespace-only cell is not an address.
    private static func choices(for contact: Contact) -> [ReplyTarget] {
        var choices: [ReplyTarget] = []
        if let phone = usable(contact.phoneNumber) {
            choices.append(ReplyTarget(to: phone, channel: MessageChannel.sms))
        }
        if let email = usable(contact.email) {
            choices.append(ReplyTarget(to: email, channel: MessageChannel.email))
        }
        return choices
    }

    private static func usable(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    /// ⛔ AN `@` AND NOTHING ELSE, MATCHING THE SERVER ADDRESS NORMALISER'S OWN TEST. A
    /// richer guess (digit counting, a regex) would disagree with the server about
    /// exactly the inputs that are hard, and the server is the side that has to deliver
    /// the message.
    private static func derivedChannel(of address: String) -> String {
        address.contains("@") ? MessageChannel.email : MessageChannel.sms
    }
}
