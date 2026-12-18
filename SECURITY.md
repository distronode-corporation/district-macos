# Security Policy

## Reporting a vulnerability

Please report privately, not in a public issue.

- **Preferred:** GitHub's private vulnerability reporting. Open the repository's
  **Security** tab and choose **Report a vulnerability**, or go straight to
  <https://github.com/distronode-corporation/district-macos/security/advisories/new>.
- **Fallback:** email **opensource@distronode.com** if you cannot use GitHub.

Include what you did, what happened, and what you expected, with the app version (or
commit) and the macOS version. A proof of concept is welcome but not required. Never
include a real token, session or anyone's personal data; if one is part of the problem,
say where it appeared, not what it was. Test only against accounts and workspaces that
are yours.

Expect an acknowledgement within 2 working days, an assessment within 7 days, and for a
confirmed vulnerability a fix or a mitigation within 30 days of the report. There is no paid
bug bounty; what you get is credit in the changelog entry for the fix, if you want it.

## After you report

The steps are the organization's
[vulnerability response](https://github.com/distronode-corporation/.github/blob/main/GOVERNANCE.md#vulnerability-response):
acknowledgement within 2 working days; an assessment within 7 days, against this file and
[SECURITY-MODEL.md](SECURITY-MODEL.md) (whether it is in scope, how bad it is, which
versions it affects), with you kept informed in the private advisory or by email; for a
confirmed vulnerability, within 30 days of the report, a fix developed privately while the
report is undisclosed, with a test that fails without it, in a new release, or, where the
fix needs longer, a mitigation made available without the vulnerability's details and a
date for the fix; once the fix is released, a GitHub security advisory and a CHANGELOG
entry that credit you, unless you ask to stay anonymous.

## Supported versions

Only the current release receives security fixes: the direct download on
[Releases](https://github.com/distronode-corporation/district-macos/releases/latest), the Homebrew cask and the
[Mac App Store](https://apps.apple.com/app/id6809297970?platform=mac) build, where a new version can arrive later
while Apple reviews it. Fixes ship in a new release rather than being backported.

## What the app does to protect you

So a report can say which of these it breaks:

- **Sign-in** runs in `ASWebAuthenticationSession`, not an embedded web view, with PKCE
  (S256), or through Sign in with Apple.
- **Tokens** are stored only in the data-protection keychain, as
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and never synchronised, under one
  keychain access group. One refresh coordinator exists per process, because the service
  treats a refresh token presented twice as stolen.
- **The app is sandboxed**, in both distributions: network client, microphone, camera
  and files the user picks, nothing else.
- **Role checks in the app are a courtesy.** The service authorises every request.
- **Crash reporting is off in this build and returns after launch** (issue #146). The
  crash-reporting SDK is not part of the app at present.
- **Updates are signed.** The direct download's Sparkle updates are verified against an
  EdDSA public key built into the app, and the app refuses updates while that key is
  the placeholder in `project.yml`.

## Scope

In scope, in rough order of damage:

- A token or session reaching a log, the pasteboard, a crash report, a notification, a
  file outside the keychain, or any host other than the District AI service.
- A `districtai://` link or notification that makes the app act (place or answer a call,
  open the microphone or camera, send a message, change a setting) without the user
  doing it.
- One workspace's data shown under another workspace, or after sign-out.
- The microphone or camera staying live after the user ended a call or left a room.
- An update path (Sparkle, the appcast, the Homebrew cask) that installs code not built
  and signed by this project.

Out of scope for this repository:

- The District AI service itself. Its vulnerabilities are still welcome at the address
  above, but its code is not here.
- Anything that needs an attacker who already has the unlocked Mac and the user's
  account password.
- A control the app shows to a role that the service then refuses (see above).
