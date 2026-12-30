# Swift practices and skill

**Status:** researched on 2026-12-29. A draft skill is in [skills/swift/](https://github.com/anntnzrb/cajon/blob/74b8e02e019be820a9a55d59f52d5b473fe9514b/.agents/skills/swift/SKILL.md). It is not installed, and the user's agent repository was not changed. Nothing of cajon was built.

## What exists
Install counts come from the skills.sh search on 2026-12-29. They measure popularity, not quality.

| Skill | Installs | License | Result |
|---|---:|---|---|
| [emilkowalski `write-swift`](https://github.com/emilkowalski/skills) | 241,702 | MIT | Good on language and concurrency. **Outdated:** it calls Swift 6.4 unreleased |
| [AvdLee `swift-concurrency`](https://github.com/AvdLee/Swift-Concurrency-Agent-Skill) | 19,057 | MIT | Good table from error message to fix |
| [twostraws `swift-concurrency-pro`](https://github.com/twostraws/swift-concurrency-agent-skill) | 15,207 | MIT | Good list of mistakes that agents make |
| [twostraws `swift-testing-pro`](https://github.com/twostraws/swift-testing-agent-skill) | 12,175 | MIT | Good, with one rule that Apple contradicts |
| [tenequm `swift-dev`](https://github.com/tenequm/skills) | Not found in the results | MIT | **Closest to cajon.** Covers Accessibility, SwiftPM and macOS 27.3, and says how it checked its claims |
| [dpearson2699 `swift-ios-skills`](https://github.com/dpearson2699/swift-ios-skills) | About 5,000 each | PolyForm Perimeter | Not used: not an open source license, so it cannot be ported under AGPL |
| Apple's skills in Xcode 27 | - | No license found | SwiftUI, UIKit, tests and security settings. No general Swift skill. Read through an [unofficial copy](https://github.com/superagents-lab/xcode27-skills). Not copied |

**Recommendation:** use a small skill of our own. No single one fits. Most center on SwiftUI and iOS, and only `swift-dev` of those searched covers controlling other apps, but it also covers iOS, SwiftData, audio and more.

## Conflicts found

| Claim | Evidence | In the draft |
|---|---|---|
| Swift 6.4 is unreleased (`write-swift`) | [Released on 2026-09-15](https://www.swift.org/blog/). This Mac has 6.4.4 | 6.4 is the baseline |
| Never write `#expect(!x)` (`swift-testing-pro`) | Apple's `test-modernizer` recommends it. In a test here, `!values.contains(2)` showed more detail on failure than `values.contains(2) == false` | Left out |
| Typed errors everywhere (our own earlier test) | [SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md#when-to-use-typed-throws): untyped is better for most code, typed fits inside one module | Untyped by default |
| Check a file with `-typecheck` (used in our comparison) | A planted data race passed `-typecheck` and failed `-emit-sil` | `-emit-sil` |

The last row affects [17-agent-experience.md](17-agent-experience.md). Swift was checked with the weaker command, so its score of 7 may be low. It cannot be too high for this reason.

## Checked on this Mac
Swift 6.4.4 with the Command Line Tools. Xcode is not installed.
- An ignored macOS error code compiles without a warning.
- A misspelled compiler feature is ignored without a warning.
- `swift format lint` reports problems and still exits 0. It needs `--strict`.
- Swift 6 rejects the constant for the Accessibility prompt. The string works.
- `.strictMemorySafety()` marks every unsafe call to macOS. AeroSpace uses it too (`Package.swift:9`).
- The draft's package template passes the formatter and a release build, and its program ran. Swift Testing works, including exit tests. The linker prints warnings about missing folders of the Command Line Tools. They do not stop the build.

## Important for cajon: macOS 27.3
Apple documents this in three places: the [release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes), a [support article](https://support.apple.com/en-us/149699), and the header `AXUIElement.h`. The user is on 27.2.1, so it applies after the next update.

- For apps like cajon, the permission is called **System & App Protection Override**.
- The user can allow control of only some apps, or ask every time.
- `AXIsProcessTrusted()` can return true when only one app is allowed. The answer must not be cached.
- macOS shows an indicator while an app controls another.
- Permissions granted before 27.3 stay in effect.

**Design changes:** `doctor` must report which apps cajon cannot control. A window of an app that is not allowed must be left alone, never treated as an error of the whole manager.

## Practices to use in cajon
1. Two targets: logic without imports, and a thin macOS part on the main actor.
2. Warnings as errors, and strict memory safety.
3. Every macOS status goes through one function that throws.
4. No locks, no background tasks and no `async` until a measurement asks for them.
5. Swift Testing, with random command sequences from a printed seed.

## Not covered
- No agent has been tested with and without the draft skill, so its effect is unproven.
- Apple's own skills could not be exported here, because that needs Xcode.
- The [migration guide](https://github.com/swiftlang/swift-migration-guide) was opened only in part.
