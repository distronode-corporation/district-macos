# Contributing to District AI for Mac

Thanks for helping. The [README](README.md) covers requirements, the layout and how to
build. This file is the rules a change has to meet.

## Where a change belongs

Most of the logic the Mac app runs (models, the API client, repositories, sign-in and
token refresh, the call state machines) lives in
[district-core-swift](https://github.com/distronode-corporation/district-core-swift),
shared with the iOS app and tested on Linux at 100% line coverage. If a change can live
there, it belongs there, with its test. This repository is the macOS shell: SwiftUI,
AppKit, the keychain, push, Sparkle and LiveKit.

## The whole local gate

This is what CI runs:

```sh
swiftformat --lint .                          # SwiftFormat 0.63.0
swiftlint --strict                            # SwiftLint 0.65.1
python3 scripts/check-public-hygiene.py --self-test
python3 scripts/check-public-hygiene.py
python3 tools/l10n/frcheck.py all --termbase '' --tm '' .
python3 scripts/check-fr-signoff.py --self-test
xcodegen generate --spec project.yml
# then both targets built, and DistrictMacTests run (the README has the commands)
```

CI also runs `gitleaks git .` (gitleaks 8.30.1) over the full history with
`.gitleaks.toml`, and zizmor over the workflows; run them locally if you have them.

## Rules CI enforces

**Style.** SwiftFormat and SwiftLint, at the versions above, from the repository root.
The two tools disagree by default about some constructs and are configured to agree;
another version can put them back at odds. SwiftLint runs with `--strict`, so a warning
is a failure, and there is no baseline file.

**No em or en dashes, internal host names or GitLab URLs**, anywhere in the tree. Use
commas, periods or parentheses. A string that must hold a dash at run time spells it as
an escape (`"\u{2014}"`).

**Tests.** A change in behaviour comes with a test that fails without it, in the core
when it can live there and in `App/Tests` when it cannot.

**Line coverage has a floor.** CI's `app` job measures the app target's line coverage from
`DistrictMacTests` with xccov (all of `App/Sources`; nothing is excluded) and fails below
`COVERAGE_FLOOR` in `.github/workflows/ci.yml`. The floor is a ratchet: the pull request
that adds coverage raises it, and it is never lowered to let a change pass. It is 80 percent,
the OpenSSF Best Practices silver target
([#157](https://github.com/distronode-corporation/district-macos/pull/157)); the app measures
81.57 percent.

**The project is `project.yml`.** Never commit a `.xcodeproj`; it is generated. The two
`.entitlements` files are generated from it too: edit the spec.

**Sparkle stays out of the App Store build.** Code that imports Sparkle goes in
`App/Direct`, which only `DistrictMacDirect` compiles. Shared code that needs to know
which build it is in checks `#if DEVELOPER_ID`.

**Every request that names the client platform says `.macos`.** The core's clients take a
`ClientPlatform` that defaults to `.ios`, so a request built without one lists this Mac as
an iPhone. Each such request is built in one place in the app, with `.macos`, and
`App/Tests/MacClientPlatformTests.swift` pins its bytes: a new one gets a test there.

## Strings and French

The app's words live in the catalogs in `l10n/` (`macos.toml`, `infoplist.toml`,
`push.toml`), in English and Canadian French; `python3 scripts/gen-l10n.py` regenerates the
Swift after an edit. CI runs `tools/l10n/frcheck.py all`, the French rules (typography,
terms, one French version of an English string across catalogs), over every catalog; an
error fails it, a warning does not.

The French is signed off per release. `i18n/fr-CA/signoff.json` names who signed it off,
the release and commit the catalogs were read at, and the SHA-256 of every catalog;
`python3 scripts/check-fr-signoff.py` fails, naming each catalog, when one differs, is
missing or is not listed. `release.yml` runs it on a tag, never on pull requests, because
catalogs change between releases. A release whose catalogs changed (French, or English the
French follows) needs the manager's review of the French and a new `signoff.json` before
it is tagged.

## Accessibility

Two parts are tests CI runs with `DistrictMacTests`. Colours come from the design system's
tokens, and `App/Tests/DistrictContrastTests.swift` holds them to WCAG 2.1: 4.5:1 for text,
filled controls and badges on every surface (badges under Increase Contrast too) and 3:1
for a text field's edge. Strings that exist only to be spoken, such as a chart bar's value,
are pinned in `App/Tests/A11ySpokenFormTests.swift`. A new colour pair or spoken string gets
its test there.

The rest is checked in review, not by CI: a control that shows no text, or whose meaning is
not its text, gets an `accessibilityLabel`, and a purely decorative symbol is hidden from
VoiceOver.

## Dependencies

Swift packages are pinned to an exact version (`exactVersion`) in `project.yml`, and `ci.yml`
submits the versions Xcode resolved to GitHub's dependency graph, except for a pull request
from a fork, which cannot submit them, so that pull request's dependency review covers only
what GitHub finds by itself. Dependabot cannot read an XcodeGen project, so it proposes only
GitHub Actions updates (weekly, once a release is 7 days old, and security updates without that
wait, once a fixed version exists); the weekly `package-pins.yml` workflow keeps one issue
listing every Swift package pin that is behind its newest release, and each bump is its own
pull request. `ci.yml` runs GitHub's dependency review on pull requests. Choosing, pinning and
tracking a dependency follows the organization's
[dependency policy](https://github.com/distronode-corporation/.github/blob/main/GOVERNANCE.md#dependencies).

## Pull requests

Pull requests run [`.github/workflows/ci.yml`](.github/workflows/ci.yml), and all of it
must be green. The workflow reads no secrets, so a pull request from a fork runs exactly
the same checks.

Conventional Commits are not required. What is required is that the message says **why**:
the diff already says what.

Things CI cannot check (a real call, push delivery, a signed build) are fine to leave
untested; say so in the pull request.

## Reporting bugs and asking questions

Use the bug report form for a bug. Questions and ideas go to
[Discussions](https://github.com/distronode-corporation/district-macos/discussions), not
Issues. For anything security-relevant, do not open an issue; see
[SECURITY.md](SECURITY.md).

## Licence of contributions

By contributing you agree that your contribution is licensed under the Apache License 2.0, as
section 5 of [the licence](LICENSE) provides. There is no CLA.

Every commit carries a [Developer Certificate of Origin](https://developercertificate.org/)
sign-off: a `Signed-off-by:` line that matches the commit author's name and email exactly,
apart from letter case. A plain `git commit -s` writes one from your git `user.name` and
`user.email`, so it matches when those are the author's; when they differ, the `dco` check
fails. A commit someone else wrote needs their sign-off, not yours. It certifies that you wrote
the change, or otherwise have the right to submit it under the project's licence. The `dco`
check fails a pull request with a commit that lacks one; to fix your own commits, set
`user.name` and `user.email` to yours and run
`git commit --amend --no-edit --allow-empty -s --reset-author` for the last commit, when it is
the only one without a sign-off, or, when every commit on the branch is yours and none is a
merge, fix them all, where `<base>` is the base commit the failed check prints: run
`git fetch https://github.com/distronode-corporation/district-macos.git <base>` (with
`--unshallow` after `fetch` if your clone is shallow), then
`git rebase --reapply-cherry-picks --empty=keep --exec 'git commit --amend --no-edit --allow-empty -s --reset-author' <base>`
(it keeps a commit even when its patch is already upstream, resets the author of every commit
it replays, and drops merge commits with any change made inside one), then
`git push --force-with-lease`. Dependabot's commits in its own
pull requests are exempt, and so is a merge commit that only joins its parents, as GitHub's
"Update branch" makes. The organization's
[CONTRIBUTING.md](https://github.com/distronode-corporation/.github/blob/main/CONTRIBUTING.md#sign-off-developer-certificate-of-origin)
has the details.
