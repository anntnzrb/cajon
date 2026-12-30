# Research

Most of these notes were written before the first line of code. They are history: they are not updated, and some early ideas were replaced. [Decisions](../decisions/) and the [design](../design.md) say what is true now.

"The user" is the author of cajon. Links to `work/` point to local copies of the repositories in [sources/sources.md](sources/sources.md).

Started 2026-12-29 on macOS 27.2.1 (26B131), Apple M4, SIP enabled.

| File | Contents | Status |
|---|---|---|
| [01-needs.md](01-needs.md) | What the user really uses, with evidence | Done |
| [02-tags-vs-workspaces.md](02-tags-vs-workspaces.md) | Native Spaces, workspaces, tags and groups compared | Done |
| [03-aerospace-cost.md](03-aerospace-cost.md) | What AeroSpace does on every switch | Done, counted from source |
| [04-linux.md](04-linux.md) | Lessons from the Linux window managers | Done |
| [05-macos-27.md](05-macos-27.md) | Platform limits and breakages | Done |
| [06-blood.md](06-blood.md) | Can Blood do it, and what was tested | Done, except tests that need Accessibility permission |
| [07-design.md](07-design.md) | First design | Done |
| [08-build-or-adopt.md](08-build-or-adopt.md) | Existing options, language benchmark | Done |
| [09-cli-and-ipc.md](09-cli-and-ipc.md) | CLI for agents, protocol, rules | Proposal; transport tested in Blood |
| [10-suckless.md](10-suckless.md) | suckless philosophy, dwm patches, and what they change in the design | Done |
| [11-vocabulary.md](11-vocabulary.md) | One name for each thing, state and action | Proposed |
| [12-why-these-names.md](12-why-these-names.md) | Window, client, node, leaf; workspace, tag, desktop, Space | Done |
| [13-expert-terms.md](13-expert-terms.md) | Wider engineering terms, ideas from other fields, and the request rewritten | Done |
| [14-stack-nix-ci.md](14-stack-nix-ci.md) | Stack, Blood with Nix, CI elsewhere, and the plan | Research done; waiting for go |
| [15-control-and-recovery.md](15-control-and-recovery.md) | Any number of workspaces, live control, debugging, recovery, and where research goes in the repository | Proposed |
| [16-benchmark.md](16-benchmark.md) | Swift, Blood, Rust and C++ measured, and how to compare managers fairly | Language test done; the rest is a plan |
| [17-agent-experience.md](17-agent-experience.md) | The same slice in Swift, Blood and Rust: code size, compiler checks, speed | Done. Recommends Swift |
| [18-swift-skill.md](18-swift-skill.md) | Swift skills and official guidance compared, and the macOS 27.3 permission change | Done. Draft skill in [skills/swift/](https://github.com/anntnzrb/cajon/blob/74b8e02e019be820a9a55d59f52d5b473fe9514b/.agents/skills/swift/SKILL.md) |
| [19-nix-swift.md](19-nix-swift.md) | Swift with Nix flakes: options, real projects, a tested setup, signing | Tested outside the project |
| [20-displays.md](20-displays.md) | What happens to windows when displays change, measured and in other managers | Done after the first version |
| reports/ | Raw scout reports A and C | A and C complete: every file and line reference resolves, and key claims were checked by hand. The rest are claims. B, D and E failed on a rate limit; their projects were read directly, in less depth |
| [sources/sources.md](sources/sources.md) | Every repository and commit read | Done |
| evidence/ | Source and logs of the experiments | Done |

Markers: `[?!]` means reasoned but not verified. "Counted" means read off the source, not measured at runtime.
