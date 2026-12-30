# Swift or Blood: which is better for an agent

**Status:** measured on 2026-12-29, macOS 27.2.1, Apple M4. **Recommendation: Swift.** The user settled on Swift the same day.

## What was built
The same throwaway slice of cajon in Swift 6.4.4, Blood 0.0.26 and Rust 1.100.1: the workspace logic, text commands, JSON replies, and the macOS calls for an observer, a shortcut and moving a window. All three gave identical results on 28 written commands and 20,050 generated ones (null fields removed before comparing).

Code, scripts and logs: `evidence/slice-comparison/`.

## Results

| | Swift | Blood | Rust | Best |
|---|---:|---:|---:|---|
| Lines, without comments or blanks | **186** | 264 | 301 | Swift |
| Tokens, whole slice | **2,090** | 3,469 | 2,944 | Swift |
| Tokens, macOS part and entry point | **477** | 1,444 | 868 | Swift |
| Program size | **117 KB** | 353 KB | 355 KB | Swift |
| Planted bugs caught, of 12 | 7 | **8** | 7 | Blood |
| The same, with the two rules below | 9 | 9 | Not tested | Tie |
| Checks until the first clean compile | **1**, with 2 warnings | 4 | **1** | Swift, Rust |
| Release build after a change | 1.6 s | **0.4 s** | 3.3 s | Blood |
| CPU per command, logic and JSON | 74 µs | **5 µs** | 20 µs | Blood |
| Peak memory under load | 3.4 MB | 3.3 MB | 2.7 MB | Rust |
| Idle memory with AppKit | 5.6 MB | 5.6 MB | 5.5 MB | Tie |
| Start, run one command and exit | 8.4 ms | 8.1 ms | 8.7 ms | Tie |
| Leaks found by `leaks` in the command test | 0 | 0 | 0 | Tie |
| Outside packages in the build | 0 | 0 | 31 | Swift, Blood |

## Planted bugs

| Mistake | Swift | Blood | Rust |
|---|---|---|---|
| A new command nobody handles | Error | Error | Error |
| A process ID used as a window ID | Error | Error | Error |
| A failure ignored | Error | Error | Warning |
| A missing window used as if present | Error | Error | Error |
| A shared global changed in a callback | Error | Error | Error |
| An unused variable | Warning | Warning | Warning |
| Wrong arguments in a call to macOS | **Error** | Missed | Missed |
| File access inside the pure logic | Missed | **Error** | Missed |
| A function nobody uses | Missed | **Found by lint** | Warning |
| A macOS error code ignored | Missed | Missed | Missed |
| An index out of range | Missed | Missed | Missed |
| An inverted condition | Missed | Missed | Missed |

- The checks were `swiftc` in Swift 6 mode plus `swift-format lint`, `blood check` plus `blood lint --dead`, and `cargo clippy`.
- The log says Blood missed the unused function. That was an error in the script. A separate run found it.
- A 13th mistake applies only to Blood's direct calls: forgetting to release a macOS object. Blood missed it. Swift releases these objects by itself, and so do the Rust packages used here.
- No compiler catches the last two. Those need tests.

## Why Swift wins here
1. **It reads Apple's real headers.** This program is mostly calls to macOS. Blood needed 20 functions declared by hand, and nothing checks those declarations against macOS. A mistake there fails on the user's Mac, which is what the user wants to avoid.
2. **Less to write and read.** Blood needs 66% more tokens for the same slice, and three times as many for the macOS part.
3. **Agents already know it.** The Blood repository was created on 2026-12-12 and had 8 releases in the week to 2026-12-28. An agent must read its guides first. The four main ones are about 29,000 tokens.

## What Blood does better
- **Effects.** A function must declare that it touches files or the network. This is a real advantage for a pure core, and neither of the others has it.
- **Error messages.** Short, exact and often with the fix. They cost an agent fewer tokens.
- **Speed.** 13 times less CPU per command than Swift here. The absolute saving is about 0.07 s per 1,000 commands. Tatami measures 45 to 100 ms for one switch, almost all of it waiting for apps, so nobody would notice.

## Two rules that close most of the gap in Swift
Both were tested:
1. The workspace logic is a separate module that imports nothing. The planted file access then fails to compile. Adding an `import` would bypass this, so CI must refuse imports there.
2. Every macOS call that returns an error code goes through one `check` function that can fail. Ignoring a failed call then does not compile.

Also turn warnings into errors. For what no compiler catches, use tests that compare random commands with fixed rules, such as "no window is ever lost".

## Limits
- Swift was checked with `-typecheck`, which misses some data-race errors. A planted data race passed `-typecheck` and failed `-emit-sil`, so its score of 7 may be low.
- One program, written once per language by one agent that knew Swift and Rust before and Blood only from its guides. The number of attempts partly measures that, which is also a real cost for any agent today.
- The CPU figures mix language, JSON library, output buffering and build settings. Swift and Rust were built for small size, Blood with its defaults. They do not rank the languages in general.
- Tokens were counted with `o200k_base`, not with Claude's tokenizer.
- No real windows were moved, because that needs Accessibility permission. GPU use was not measured: none of the versions draws anything.
- `swift-format` ran without failing on style findings. SwiftLint was not used.
- A Nix build with Swift was tested later: [19-nix-swift.md](19-nix-swift.md).
