import AuthenticationServices
import DistrictAuthCore
import DistrictNetwork
import Foundation
import Observation

/// What the shell knows about the session right now.
///
/// ⛔ FOUR CASES, NOT TWO, AND THE FOURTH IS THE ONE THAT MATTERS. "We could not
/// check" is not "you are signed out": ``TokenRefreshCoordinator`` reports
/// ``AccessTokenOutcome/retryLater(_:)`` for a locked Keychain, a throttled refresh
/// and a request that never left the device, and in all three the session is intact.
/// Collapsing that into a sign-out screen is the same class of mistake as rendering
/// `workspace/list`'s 503 `REGIONS_DEGRADED` as an empty list: "we could not look"
/// and "there is nothing" read to a paying customer as account loss.
enum AuthPhase: Equatable {
    case checking
    case signedIn
    /// Terminal for this session: the user must log in again.
    case signedOut(String)
    /// Transient. The session is intact; try again.
    case unavailable(String)
}

/// The session gate's model: what phase the app is in, and the actions that
/// change it, the browser sign-in, the Apple sign-in, and the sign-out.
///
/// ⚠️ `@Observable` AND `@State`, NOT `ObservableObject`. iOS 17 is the deployment
/// floor, so the macro's per-property tracking applies: a view that reads only
/// ``epoch`` is not invalidated when ``isBusy`` flips. New models in this app must
/// not reach for `@Published`.
///
/// ⛔ IT OWNS NOTHING BUT THE PHASE. Feature state belongs to the feature's own
/// model; this one exists so that ``RootView`` can decide between the shell and the
/// sign-in screen, and so that every feature model can react to a completed sign-in
/// through ``epoch``.
@MainActor
@Observable
final class SessionModel {
    private(set) var phase: AuthPhase = .checking
    private(set) var isBusy = false

    /// The authenticator-code step after Sign in with Apple, while it is open.
    ///
    /// ⛔ NOT A PHASE. The phase stays `signedOut` until the code is accepted: nothing is
    /// signed in, the ticket is not a session, and the sheet is drawn over the sign-in
    /// screen so cancelling it leaves exactly that screen. In memory only, like the
    /// Apple nonce: process death costs one more Apple prompt, never a stored ticket.
    private(set) var pendingMfa: PendingMfa?

    /// The sentence under the code field (a wrong code, offline), or nil.
    private(set) var mfaMessage: String?

    /// A code is on its way to the server. ⛔ Also the single-flight guard: a second
    /// submit while one is in flight is dropped, since a verified code is spent.
    private(set) var isVerifyingCode = false

    /// Bumped once for every COMPLETED sign-in.
    ///
    /// ⛔ THE MECHANISM THAT STOPS A SIGNED-IN USER STARING AT "your session has
    /// ended". Without it, a session that expires mid-use leaves every screen holding
    /// a terminal failure state, and signing back in reloads a model nobody is looking
    /// at, so the only way out is killing the app. Feature models attach `.task(id: session.epoch)` and re-read when it
    /// changes. Mirrors `OnSessionChanged` / `SessionSignal`.
    ///
    /// ⚠️ IT COUNTS SIGN-INS, NOT PHASE CHANGES. A failed attempt and a sign-out
    /// must not bump it: a screen that re-read on a sign-out would issue a request
    /// with no credential and render its own 401.
    private(set) var epoch = 0

    private let container: AppContainer
    private let selection: WorkspaceSelectionStore

    /// ⚠️ HELD TO TURN PUSH ON AT EVERY SIGN-IN AND TO ORDER ITS SIDE OF A SIGN-OUT. This is
    /// the one place that observes a session STARTING and ENDING, with or without a window.
    /// See ``setPhase(_:)``, ``refreshPhase()`` and ``signOut()``.
    private let push: PushRegistrar

    /// ⚠️ HELD TO ORDER THE RINGING SIDE OF A SIGN-OUT, for the reason ``push`` is: a live
    /// call, the presence and the socket all end BEFORE the revoke. nil in a test that
    /// builds no live session.
    private let live: DesktopLive?

    /// ⚠️ TOLD OF EVERY PHASE, so a ring waiting on an unresolved session is resolved and one
    /// whose session ended stops. nil in a test that builds no incoming-call model.
    private let incoming: IncomingCallModel?

    /// ⚠️ TOLD OF EVERY PHASE AND OF EVERY COMPLETED SIGN-IN, so the account's language on the
    /// server follows this app's. nil in a test that is not about it.
    private let language: AccountLanguageSync?

    /// Whether ``launch()`` has run in this process.
    private var launched = false

    /// The workspace read that starts this Mac ringing after a sign-in, while it runs.
    /// ⚠️ Exposed for the tests, which wait on it.
    private(set) var ringingLookup: Task<Void, Never>?

    init(
        container: AppContainer,
        push: PushRegistrar,
        live: DesktopLive? = nil,
        incoming: IncomingCallModel? = nil,
        language: AccountLanguageSync? = nil,
        selection: WorkspaceSelectionStore = WorkspaceSelectionStore()
    ) {
        self.container = container
        self.push = push
        self.live = live
        self.incoming = incoming
        self.language = language
        self.selection = selection
    }

    /// The app's launch: retry a revoke a failed sign-out left behind, and check the session.
    ///
    /// ⛔ ONCE PER PROCESS, AND CALLED FROM THE APP DELEGATE AS WELL AS FROM THE WINDOW. The app
    /// keeps running with no window (``BackgroundRinging``), and a launch at login may restore
    /// none, so the session check (and the ringing it starts) cannot wait for a view; the
    /// window's call is a no-op once the delegate's has run, and the other way round.
    func launch() async {
        guard !launched else { return }
        launched = true
        let container = container
        // ⚠️ ON EVERY LAUNCH, SIGNED IN OR NOT: a sign-out whose revoke failed last time is
        // retried. Its own task, as it was beside the window's session check.
        Task { await container.drainPendingRevoke() }
        await refreshPhase()
    }

    /// How long a quit waits for a token refresh already on the wire. ⚠️ Bounded: a quit
    /// must not hang on a network that has gone.
    static let quitRefreshSeconds: Double = 5

    /// The app is quitting: let a token refresh already on the wire reach the keychain first.
    ///
    /// ⛔ THE QUIT THAT SIGNED SOMEONE OUT (3.0.0, 2026-10-15): the server rotated the session
    /// at 14:29:02Z, the app quit at 14:29:05Z before the successor was written, and the next
    /// launch could only report an interrupted refresh ("Your session ended unexpectedly").
    /// The coordinator writes the successor before anything may use it; this keeps the
    /// process alive until that write has happened. It starts no refresh of its own
    /// (`TokenRefreshCoordinator.finishRefreshInFlight()`).
    func finishForQuit(within seconds: Double = SessionModel.quitRefreshSeconds) async {
        let coordinator = container.coordinator
        await QuitDeadline.wait(atMost: seconds) { await coordinator.finishRefreshInFlight() }
    }

    /// Move the gate, and tell everything that follows it.
    ///
    /// ⛔ HERE AND NOT IN A VIEW'S `onChange`, so a Mac with its window closed still follows
    /// its session: the incoming-call model resolves a ring that waited on it, a session that
    /// ended (or cannot be checked) stops this Mac ringing, and a signed-in one starts it.
    private func setPhase(_ next: AuthPhase) {
        phase = next
        incoming?.sessionChanged(next)
        language?.sessionChanged(next)
        // ⛔ A LIVE SUPERVISION ENDS WHEN THE SESSION DOES, AND THE KEYPAD'S CALL ON SIGN-OUT ONLY
        // (2026-11-06). A sign-out pressed in the app has already ended both through
        // ``DesktopLive/signOut()``; this is the session that ended, or must sign in again,
        // without one. ``CallTeardown`` holds the two rules.
        let callStack = container.callStack
        if CallTeardown.endsSupervision(next) {
            Task { await callStack.endSupervision() }
        }
        if CallTeardown.endsSoftphone(next) {
            Task { await callStack.endSoftphone() }
        }
        if case .signedOut = next {
            container.inboxSendKeys.sessionEnded()
        }
        switch next {
        case .signedOut, .unavailable:
            // ⚠️ NOTHING IS WITHDRAWN: there is no session left to do it with, and the
            // presence lapses on the server within ten minutes.
            ringingLookup?.cancel()
            live?.sessionEnded()
        case .signedIn:
            // ⛔ HERE AND NOT IN A VIEW, like the ringing: the quit app's ring is the APNs
            // alert, and a launch at login that restores no window must register for it too.
            // Once per signed-in session (``PushRegistrar/enableAfterSignIn()``).
            push.enableAfterSignIn()
            startRinging()
        case .checking:
            break
        }
    }

    /// Start ringing for the selected workspace, resolved as the shell resolves it.
    ///
    /// ⛔ A WORKSPACE THE SHELL ALREADY REPORTED WINS. The shell moves the ringing with the
    /// selection (``ShellView``); this read exists for a Mac with no window, so it reports
    /// only while nothing has, and never moves a ring the person chose in the shell.
    ///
    /// ⚠️ ITS OWN `workspace/list` READ, through ``WorkspaceSessionModel`` and the same
    /// ``WorkspaceSelectionStore``, so the precedence (this Mac's choice, the account's
    /// default, the server's first) is the shell's. With a window open the shell reads the
    /// list too: one more request per sign-in and launch.
    private func startRinging() {
        guard let live else { return }
        ringingLookup?.cancel()
        let workspaces = WorkspaceSessionModel(container: container, selection: selection)
        ringingLookup = Task { [weak self] in
            await workspaces.load()
            guard let self, !Task.isCancelled, phase == .signedIn, live.workspaceId == nil,
                  let workspaceId = workspaces.workspaceId
            else { return }
            live.signedIn(workspaceId: workspaceId, workspaceName: workspaces.selectedEntry?.name)
        }
    }

    /// Ask the coordinator where we stand.
    ///
    /// ⚠️ THIS CAN SPEND A REFRESH ROTATION, which is correct: the access token is
    /// memory-only by design, so a cold start has nothing cached and the answer to
    /// "am I signed in" genuinely requires asking the server.
    ///
    /// ⛔ THE PUSH MEMORY IS FORGOTTEN ON THE `reauthRequired` BRANCH, AND THIS IS
    /// THE SIGN-OUT NOBODY THINKS ABOUT. ``signOut()`` is the button; this is the
    /// session the SERVER ended, revoked from another device, expired at 60 days,
    /// a refresh rejected, where no local sign-out sequence ever runs. Without the
    /// clear here, the next account to sign in on this handset would find its own
    /// APNs token already remembered, skip the register, and never claim the
    /// installation row. The server's upsert is keyed on the INSTALLATION, so the
    /// PREVIOUS account would go on receiving this device's notifications.
    ///
    /// ⚠️ `retryLater` IS DELIBERATELY NOT THIS BRANCH. The session is intact
    /// there (a locked Keychain, a throttled refresh); forgetting would cost a
    /// pointless re-register the next time it succeeds.
    func refreshPhase() async {
        switch await container.coordinator.accessToken() {
        case .available:
            setPhase(.signedIn)
        case let .reauthRequired(reason):
            push.forget()
            // ⚠️ THE PHASE ENDS THE RINGING (``setPhase(_:)``) and withdraws nothing: the
            // server ended the session, so there is no bearer left to do it with.
            setPhase(.signedOut(Self.text(for: reason)))
        case let .retryLater(reason):
            setPhase(.unavailable(Self.text(for: reason)))
        }
    }

    func signIn() async {
        isBusy = true
        defer { isBusy = false }
        await settle(container.login.signIn())
    }

    /// The Guideline 4.8 door.
    ///
    /// ⛔ IT ENDS AT THE SAME ``settle(_:)`` AS THE BROWSER DOOR, AND THAT IS THE
    /// WHOLE POINT. `POST /api/auth/native/apple` returns the five keys
    /// `/api/auth/native/token` returns, ``AppleSignInController`` answers with
    /// the same ``LoginOutcome``, and the same coordinator adopts the pair, so
    /// nothing above this line can tell which door a session came through, and
    /// there is exactly one place a refusal is worded.
    ///
    /// ⚠️ THE RESULT ARRIVES FROM `SignInWithAppleButton`'s COMPLETION, so this
    /// takes it rather than starting anything: the sheet has already been
    /// presented and dismissed by the time this runs.
    func signInWithApple(_ result: Result<ASAuthorization, any Error>) async {
        isBusy = true
        defer { isBusy = false }
        await settle(container.appleLogin.complete(result))
    }

    /// Send the code typed into the authenticator step.
    ///
    /// ⚠️ `code` IS ALREADY SHAPE-CHECKED by `NativeMfaCode` in the sheet, which offers
    /// Verify only for a well-formed value.
    ///
    /// ⛔ A SUCCESS SIGNS IN EVEN IF THE SHEET WAS DISMISSED MEANWHILE. By then the
    /// coordinator has adopted the grant, and leaving the phase `signedOut` over a live
    /// session would show a sign-in screen to a signed-in person. A refusal that arrives
    /// after a dismissal is dropped: there is no sheet left to show it on.
    func submitMfaCode(_ code: String) async {
        guard let pending = pendingMfa, !isVerifyingCode else { return }
        isVerifyingCode = true
        defer { isVerifyingCode = false }
        mfaMessage = nil

        let outcome = await container.appleLogin.submitCode(code, for: pending.challenge)
        let stillOpen = pendingMfa?.id == pending.id
        switch outcome.reaction {
        case .signedIn:
            pendingMfa = nil
            await settle(.success)
        case let .stayOpen(message):
            if stillOpen {
                mfaMessage = message
            }
        case let .startOver(message):
            if stillOpen {
                pendingMfa = nil
                setPhase(.signedOut(message))
            }
        }
    }

    /// Close the code step without signing in. The ticket is dropped; signing in again
    /// starts from the Apple button.
    func cancelMfa() {
        pendingMfa = nil
        mfaMessage = nil
    }

    /// ⚠️ ONE SWITCH FOR BOTH DOORS. A second copy would be a second place to
    /// get `cancelled` wrong, which is the case that must stay a silent no-op.
    private func settle(_ outcome: LoginOutcome) async {
        switch outcome {
        case .success:
            // ⚠️ BEFORE the phase moves, so its `.signedIn` writes the language for this
            // account whatever this Mac stored for the last one.
            language?.signInCompleted()
            // ⚠️ AGAIN HERE, for a sign-in over a session that could not be checked, which never
            // passed through `signedOut` and may be somebody else's.
            container.inboxSendKeys.sessionEnded()
            await refreshPhase()
            // ⚠️ AFTER the phase is settled, so a model woken by the change reads a
            // coordinator that already holds a token rather than racing the refresh.
            epoch += 1
        case .cancelled, .noAttemptInProgress:
            // ⚠️ NOT AN ERROR AND NOT A STATE CHANGE. Dismissing the sheet is the
            // second commonest outcome of tapping sign in.
            break
        case .stateMismatch:
            setPhase(.signedOut(SessionCopy.signInNotVerified))
        case let .denied(reason):
            setPhase(.signedOut(SessionCopy.signInNotCompleted(reason)))
        case .rejected:
            setPhase(.signedOut(SessionCopy.signInExpired))
        case .rateLimited:
            setPhase(.unavailable(SessionCopy.tooManyAttempts))
        case .noAccount:
            // ⛔ `signedOut`, SO THE SCREEN KEEPS BOTH DOORS: the invited email
            // signs in through the browser door. The sentence is informational,
            // not a retry prompt; see ``SignInCopy/noAccount``.
            setPhase(.signedOut(SignInCopy.noAccount))
        case let .mfaRequired(challenge):
            // ⛔ THE PHASE DOES NOT MOVE. The Apple step is half of a sign-in; the code
            // sheet opens over the sign-in screen and the session settles only when
            // the code is accepted (``submitMfaCode(_:)``).
            mfaMessage = nil
            pendingMfa = PendingMfa(challenge: challenge)
        case .unreachable:
            setPhase(.unavailable(SessionCopy.unreachable))
        }
    }

    /// Local sign-out.
    ///
    /// ⛔ CLEARS THE WORKSPACE SELECTION TOO, AND IT IS NOT A SECRECY MEASURE. A
    /// workspace id is not a credential; leaving it means the next user of a shared
    /// device lands in the previous user's workspace by default. The Android client
    /// does the same in its own container and asserts it.
    ///
    /// ⛔ UNREGISTER, THEN REVOKE, THEN FORGET, IN THAT ORDER. The unregister
    /// authenticates with the ACCESS token, so it goes in as `beforeRevoke` and
    /// runs while the session is still alive; reversing it strands a live push row
    /// against a dead session. ``PushRegistrar/forget()`` runs after, because it is
    /// purely local and must happen whether or not the unregister reached the
    /// server.
    ///
    /// ⛔ THE UNREGISTER CANNOT FAIL THIS. It is bounded by its own short timeout
    /// and reports nothing back: a sign-out that hung, or refused, because a
    /// courtesy channel could not be withdrawn would leave a live refresh token
    /// behind, which is much the worse outcome.
    func signOut() async {
        isBusy = true
        defer { isBusy = false }
        // ⛔ THE LIVE SIDE FIRST: a placed call's carrier hang-up, then the presence's own
        // unregister (`PresenceController.signOut()`, which waits for a renewal already on
        // its way so it cannot land after the unregister), then the alert token's. All three
        // authenticate with the session the revoke is about to end. The two unregisters hit
        // the same route (it withdraws every row this installation holds); the second is
        // the existing, bounded alert-token path and costs one idempotent request.
        await container.signOut(beforeRevoke: { [live, push] in
            await live?.signOut()
            await push.unregisterForSignOut()
        })
        push.forget()
        selection.setSelectedWorkspaceId(nil)
        setPhase(.signedOut(SessionCopy.signedOut))
    }

    /// After the service deleted the account: everything ``signOut()`` clears on this Mac, with
    /// none of its calls to the service, then the sign-in screen saying so. Ported from
    /// district-ios.
    ///
    /// ⛔ NO PUSH UNREGISTER, NO PRESENCE UNREGISTER AND NO REVOKE. All three authenticate as an
    /// account that no longer exists; the service removed its rows with it. See
    /// ``AppContainer/forgetDeletedAccount()``. The phase ends the ringing and any call the way a
    /// session the server ended does (``setPhase(_:)``, ``DesktopLive/sessionEnded()``), which
    /// withdraws nothing.
    ///
    /// ⚠️ `externalErasurePending` IS THE SERVICE'S OWN FLAG: the account is deleted either way,
    /// and the sentence says so before it says what is still being erased.
    func finishDeletedAccount(externalErasurePending: Bool) async {
        await container.forgetDeletedAccount()
        push.forget()
        selection.setSelectedWorkspaceId(nil)
        setPhase(.signedOut(
            externalErasurePending ? DeleteAccountCopy.deletedErasurePending : DeleteAccountCopy.deleted
        ))
    }

    // ── Wording ──────────────────────────────────────────────────────────────

    /// ⚠️ ONE MAPPING, IN ONE PLACE, and the sentences themselves live in
    /// ``SessionCopy`` so ``SignInStatusTone`` reads the same constants. What must survive any rewrite is that every
    /// reason that IS a reason has a sentence and that none of them accuses the
    /// user of anything.
    ///
    /// ⚠️ A COLD START HAS NOTHING TO EXPLAIN, SO `.noSession` IS EMPTY. The
    /// sign-in screen already says "Sign in to your workspace." above its one
    /// button; a second instruction underneath reads as a duplicated line. The
    /// status slot exists to carry
    /// a REASON ("signed out after 60 days", "could not be verified"), and
    /// Android's `SignInScreen` likewise shows no status on a cold start.
    /// `SignInView` renders the panel only for a non-empty reason.
    private static func text(for reason: ReauthReason) -> String {
        switch reason {
        case .noSession:
            ""
        case .interruptedRefresh:
            // ⛔ Not a security event; see ``SessionCopy/interruptedRefresh``.
            SessionCopy.interruptedRefresh
        case .refreshTokenExpired:
            SessionCopy.refreshTokenExpired
        case .refreshRejected:
            SessionCopy.refreshRejected
        case .refreshUnreachable:
            SessionCopy.refreshUnreachable
        }
    }

    private static func text(for reason: RetryReason) -> String {
        switch reason {
        case .refreshThrottled:
            SessionCopy.refreshThrottled
        case .refreshNotSent:
            SessionCopy.refreshNotSent
        case .storeUnavailable:
            SessionCopy.storeUnavailable
        case .markerNotDurable:
            SessionCopy.markerNotDurable
        case .sessionReplaced:
            SessionCopy.sessionReplaced
        }
    }
}
