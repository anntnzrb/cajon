# Separate the client from the server

Accepted on 2026-12-29. [0009](0009-serve-http-on-the-socket.md) adds the HTTP API that this one left out.

## Context

Commands already reached the manager through a socket, but both sides lived in one module. Nothing stopped a command from using the code that controls windows. A status bar or another client would have needed that whole module.

OpenCode keeps its protocol in a package of its own, and its clients cannot import its server.

## Decision

Split the messages into `CajonProtocol` and the client into `CajonClient`. The client does not depend on `CajonMac`, so the compiler refuses a shortcut around the protocol. The line of text, the JSON, and the socket of [0004](0004-one-line-in-json-out.md) stay.

`state` and `doctor` now include the version of the running manager, because an old one can keep running after an update.

HTTP and a generic `api` command were left out. OpenCode has 216 operations and needs a generic way to call them. cajon has six, and each one is already a command.

## Consequences

The replies need written initializers, because Swift does not create them across modules. An HTTP server or another client can use `CajonProtocol` later without changing the manager.
