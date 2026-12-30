# Watch for each new macOS

Accepted on 2026-12-30.

## Context

macOS 27.3 changed the permission that cajon needs, and nothing in this repository noticed. The machines of GitHub had macOS 27.0.1 when 27.3.1 was the newest.

yabai, AeroSpace, and Amethyst learned about most changes from the people whose windows stopped moving. Apple publishes a list of its releases, also of the betas.

## Decision

- A workflow reads the list every day, and opens an issue for each new version.
- [Handle a new macOS](../macos-updates.md) lists what cajon uses, and says how to test a version, and how to find and correct what broke. A test compares the list with the code.
- The window tests run on the machines of GitHub, or on a Mac that already has the new version.

## Not included

A virtual Mac with the new version. It worked: on 2026-12-30, the window tests passed in one with macOS 27.3.1. But it took a download of 26 GB and a disk of 33 GB, which is too much for the Mac of a person, and GitHub cannot start one on its machines.

So nobody tests a beta before its release, unless someone has a Mac with it. An issue does not say whether cajon works, only that nobody looked yet.
