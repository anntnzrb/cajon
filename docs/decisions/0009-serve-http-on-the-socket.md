# Serve HTTP on the socket

Accepted on 2026-12-29. Replaces the request format of [0004](0004-one-line-in-json-out.md).

## Context

More features and more clients are expected, such as a status bar. A line of text has no status, no description that a program can read, and no room for new fields.

OpenCode serves HTTP, describes it with OpenAPI, and has an `api` command that calls any operation.

## Decision

Requests are HTTP/1.1 on the same Unix socket. `GET /openapi.json` describes the operations, and `cajon api` calls them. The commands and their JSON stay the same.

- **No network port.** A web page or another user could reach a port on `localhost`, so it would need a password. The socket already accepts only the same user.
- **One format.** The line of text is gone, because two formats for the same commands would drift apart.
- **No dependency.** `CFHTTPMessage` from macOS reads the requests. Each connection carries one request and then closes.
- **Strict names.** An unknown field is refused, so a typing mistake in `window` never moves the focused window instead.

## Consequences

Any HTTP client that supports Unix sockets works, such as `curl`. A browser does not. The OpenAPI document is written by hand, and tests compare it with the operations and with the fields of each reply.
