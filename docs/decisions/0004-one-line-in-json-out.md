# Control it with one line in and JSON out

Accepted on 2026-12-29. [0009](0009-serve-http-on-the-socket.md) replaces the line of text with HTTP. [0016](0016-print-text-for-people.md) prints text by default.

## Context

Agents are the main users of the command line. JSON-RPC and HTTP were considered.

## Decision

Use a Unix socket. A request is one line of text, and a reply is one line of JSON. Events are more lines on the same connection.

## Consequences

Any language can use it without a library. The six commands have no version number, so a change of their meaning breaks clients.

Notes: [15-control-and-recovery.md](../research/15-control-and-recovery.md)
