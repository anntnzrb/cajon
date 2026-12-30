# Contributing

Bug reports, corrections, and small changes are welcome.

## Report a bug

[Open an issue](https://github.com/anntnzrb/cajon/issues/new/choose), and paste what `cajon diagnostics` prints. Read it first. It has no window titles, but it names your workspaces and the apps that you open. For a security problem, follow [the security policy](SECURITY.md) instead.

## Propose a feature

Open an issue before you write code, and describe what you missed while you used cajon. cajon switches workspaces, and leaves the size and the layout of windows alone. Tiling and resizing were rejected. For many other wishes, [`init`](docs/configuration.md#init) can already run a program of yours.

## Send a change

1. Read [the design](docs/design.md) and [AGENTS.md](AGENTS.md). They have the words, the rules, and the commands, for people too.
2. Add a test that fails without your change.
3. Correct the documents in the same change.
4. Run every check:

   ```bash
   nix flake check
   ```

5. If you changed how cajon controls windows, also run the tests with real ones. They open windows of their own for about a minute:

   ```bash
   nix develop -c swift run window-tests
   ```

6. Write the commits as [Conventional Commits](https://www.conventionalcommits.org), such as `fix(mac): keep the keyboard`, and open a pull request.

You can use an AI agent, and you are responsible for what it writes.

## License

Your contribution has the license of cajon, [AGPL-3.0-or-later](COPYING).
