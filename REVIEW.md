# Review instructions

Failure in district-macos means a signed-in user sees or changes another workspace's data, or a token is stored outside the data-protection keychain or reaches a log. That's always Important. These are examples, not the whole list.

- A claim about behavior needs a file and a line as evidence.
- If a bug is part of a pattern, say so, so every case gets fixed.
- When auth (`App/Sources/AppAuthSeam.swift`) or the keychain wrapper (`App/Sources/KeychainTokenStore.swift`) changes, check the refresh path and the keychain access group.
- Read SECURITY.md and SECURITY-MODEL.md before judging anything security-shaped; they state what this repo protects.
- Skip generated code (`*.lproj/*.strings` and `App/Sources/L10n/Generated/Copy.swift`, built from `l10n/`), and findings that only repeat what a CI check already reports.
- Style and naming are a Nit. Report five of those at most.
