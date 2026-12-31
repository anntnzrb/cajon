# Separate the client from the server

Accepted on 2026-12-29.

## Context

Commands already reached the manager through a socket, but both sides lived in one module. Nothing stopped a command from using the code that controls windows. A status bar or another client would have needed that whole module.

OpenCode keeps its protocol in a package of its own, and its clients cannot import its server.

## Decision

Split the messages into `CajonProtocol` and the client into `CajonClient`. The client does not depend on `CajonMac`, so the compiler refuses a shortcut around the protocol.

`state` and `doctor` now include the version of the running manager, because an old one can keep running after an update.

When the client cannot connect, `cajon diagnostics` still has to say why. `Main` gives the client a function of `CajonMac` for that, which only reads. The client itself still does not import it.

## Consequences

The replies need written initializers, because Swift does not create them across modules. Another client can use `CajonProtocol` without changing the manager.
