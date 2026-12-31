# Research

These notes are from the days before and after the first line of code. Each page is a snapshot with its date, and nobody updates it. A plan or a recommendation in it says what seemed right that day. [Decisions](../decisions/) and the [design](../design.md) say what is true now.

"The user" is the author of cajon. Paths that start with `work/` were copies on that Mac of the repositories in [sources/sources.md](sources/sources.md).

Started 2026-12-29 on macOS 27.2.1 (26B131), Apple M4, SIP enabled.

| File | Contents |
|---|---|
| [01-needs.md](01-needs.md) | What the user really uses, with evidence |
| [02-tags-vs-workspaces.md](02-tags-vs-workspaces.md) | Native Spaces, workspaces, tags and groups compared |
| [03-aerospace-cost.md](03-aerospace-cost.md) | What AeroSpace does on every switch |
| [04-linux.md](04-linux.md) | Lessons from the Linux window managers |
| [05-macos-27.md](05-macos-27.md) | Platform limits and breakages |
| [06-blood.md](06-blood.md) | Can Blood do it, and what was tested |
| [07-design.md](07-design.md) | First design |
| [08-build-or-adopt.md](08-build-or-adopt.md) | Existing options, language benchmark |
| [09-cli-and-ipc.md](09-cli-and-ipc.md) | CLI for agents, protocol, rules |
| [10-suckless.md](10-suckless.md) | suckless philosophy, dwm patches, and what they change in the design |
| [11-vocabulary.md](11-vocabulary.md) | One name for each thing, state and action |
| [12-why-these-names.md](12-why-these-names.md) | Window, client, node, leaf; workspace, tag, desktop, Space |
| [13-expert-terms.md](13-expert-terms.md) | Wider engineering terms, ideas from other fields, and the request rewritten |
| [14-stack-nix-ci.md](14-stack-nix-ci.md) | Stack, Blood with Nix, CI elsewhere, and the plan |
| [15-control-and-recovery.md](15-control-and-recovery.md) | Any number of workspaces, live control, debugging, recovery, and where research goes in the repository |
| [16-benchmark.md](16-benchmark.md) | Swift, Blood, Rust and C++ measured, and how to compare managers fairly |
| [17-agent-experience.md](17-agent-experience.md) | The same slice in Swift, Blood and Rust: code size, compiler checks, speed |
| [19-nix-swift.md](19-nix-swift.md) | Swift with Nix flakes: options, real projects, a tested setup, signing |
| [20-displays.md](20-displays.md) | What happens to windows when displays change, measured and in other managers |
| [21-hiding.md](21-hiding.md) | Every known way to hide a window of another app, measured, and how long apps take to answer |
| [22-footprint.md](22-footprint.md) | Where the processor time, the memory, and the size of the app go, and what could make them less |
| reports/ | Raw reports of research agents |
| [sources/sources.md](sources/sources.md) | Every repository and commit read |
| evidence/ | Source and logs of the experiments |

Markers: `[?!]` means reasoned but not verified. "Counted" means read off the source, not measured at runtime.
