import DistrictAuthCore
@testable import DistrictMac
import Foundation

/// The signed-in app a screen is drawn in, and the defaults it reads.
extension ScreenSnapshotCase {
    /// The app's object graph, signed in, with every request going to the fixture transport.
    @MainActor
    struct SignedInApp {
        let container: AppContainer
        let push: PushRegistrar
        let live: DesktopLive
        let session: SessionModel
        let workspaceId = ScreenSnapshotCase.workspaceId

        /// - Parameter microphone: denied unless a test needs a call to get past the
        ///   microphone question (the dial's refusals, which stop before any media starts).
        init(
            transport: FixtureTransport,
            defaults: UserDefaults,
            microphone: FakeMicrophoneAccess = FakeMicrophoneAccess(status: .denied)
        ) async {
            container = AppContainer(
                baseURL: URL(string: "https://api.invalid")!,
                microphone: microphone,
                transport: transport,
                tokenStore: InMemoryTokenStore()
            )
            // ⚠️ A SESSION IN MEMORY ONLY, as `MacListSectionLoadTests` adopts it: the access
            // token is fresh so no request waits on a refresh, and nothing reaches the keychain.
            let hour: Int64 = 3_600_000
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            await container.coordinator.adopt(
                NativeTokens(
                    accessToken: "access",
                    accessTokenExpiresAt: now + hour,
                    refreshToken: "refresh",
                    refreshTokenExpiresAt: now + 24 * hour
                ),
                deviceId: container.deviceId
            )
            push = PushRegistrar(container: container, system: .silent)
            // ⛔ NO LIVE SESSION: the factory builds nothing, so no socket is opened.
            live = DesktopLive(calls: container.callStack) { _ in nil }
            session = SessionModel(
                container: container,
                push: push,
                live: live,
                selection: WorkspaceSelectionStore(defaults: defaults)
            )
        }
    }

    /// ⚠️ A FRESH, EMPTY DEFAULTS DOMAIN PER SCREEN, so a workspace another test selected is
    /// not the one this screen opens on.
    static func scratchDefaults() -> UserDefaults {
        let name = "snapshots.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
