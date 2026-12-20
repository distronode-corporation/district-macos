# Review instructions

Failure in district-macos means a signed-in user sees or changes another workspace's data, or a token leaves the data-protection keychain or reaches a log. That's always Important.

- A claim about behavior needs a file and a line as evidence.
- If a bug is part of a pattern, say so, so every case gets fixed.
- When auth (`App/Sources/AppAuthSeam.swift`) or the keychain wrapper (`App/Sources/KeychainTokenStore.swift`) changes, check the refresh path and the keychain access group.
- Read SECURITY.md before judging anything security-shaped; it states what this repo protects.
- Skip generated code (`*.lproj/*.strings`, built from `l10n/`), and anything CI already checks.
- Style and naming are a Nit. Report five of those at most.
