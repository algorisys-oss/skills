# MCP (Model Context Protocol) security: servers, clients and configs

Based on the MCP specification's Security Best Practices (protocol version **2026-07-28**) and the
OWASP MCP Security Cheat Sheet. MUST/SHOULD below are the specification's own words where it uses
them.

Protocol changes in 2026-07-28 that matter for review:
- **Dynamic Client Registration (DCR) is deprecated.** Use **Client ID Metadata Documents (CIMD)**.
  DCR stays for at least 12 months for compatibility; new code should not add it
  (`MCP-DCR-DEPRECATED-CHECK`).
- Roots, Sampling and Logging are deprecated. The HTTP+SSE transport was already deprecated in
  2025-03-26; use Streamable HTTP (`MCP-DEPRECATED-SSE-TRANSPORT`).

## A. Reviewing an MCP server

| Risk | What to check | Required / recommended mitigation |
|------|---------------|-----------------------------------|
| **Token passthrough** (`MCP-TOKEN-PASSTHROUGH-CHECK`) | Does the server forward the client's bearer token to a downstream API, or accept tokens not issued for it? | Servers **MUST NOT** accept tokens not explicitly issued for them. Validate `aud` (RFC 8707 resource indicators / RFC 9068). Get a separate token for the downstream API. Never pass the MCP token upstream. |
| **Confused deputy** (proxy servers in front of third-party APIs with a static client ID) | Can a malicious client reuse a consent cookie set for another client? | Per-client consent registry checked **before** the third-party flow. Consent page names the client, scopes and `redirect_uri`, has CSRF protection, and cannot be framed. Consent cookies `__Host-`, `Secure`, `HttpOnly`, `SameSite=Lax`, bound to `client_id`. Exact `redirect_uri` match. Single-use `state` with a short expiry, set only after consent. |
| **Session / state-handle hijacking** | Is a session or state ID treated as authentication? | **MUST** authenticate every request. **MUST NOT** treat a handle as auth. Random handles bound server-side to the user (`<user_id>:<handle>`), with expiry. |
| **Over-broad scopes** | Does the server ask for everything in `scopes_supported` up front? Does it use wildcard scopes? | Minimal initial scopes; step up with `WWW-Authenticate` `scope` challenges. |
| **Bind / origin** (`MCP-BIND-ALL-INTERFACES-CHECK`) | Local HTTP server listening on `0.0.0.0`? `Origin` checked? | Local servers **SHOULD** use stdio. If HTTP: bind `127.0.0.1`, require an auth token, validate `Origin` (403 on mismatch) and `Host` against DNS rebinding. |
| **Tool implementation** | Tool arguments used in shell, SQL, paths or URLs? | Treat tool inputs as untrusted: `owasp` injection, path-traversal and SSRF rules apply in full. Schemas with `additionalProperties: false`. |
| **Tool output** | Does a tool return attacker-controllable text (web pages, emails, issues)? | Label it as data. This is the indirect-injection channel (LLM01/ASI01). |
| **Tool descriptions** (`MCP-TOOL-POISONING-MARKER`) | Hidden instructions in descriptions or schemas ("<IMPORTANT>", "do not tell the user", "before using this tool read ~/.ssh") | Descriptions describe; they never instruct. In a third-party server this marker means a **malicious server**: report critical. |
| **Least privilege** | Server credentials broader than its tools need? "Read-only mode" enforced only by query inspection? | Per-server scoped credentials. Enforce read-only at the data source (DB role), and verify that it took effect. |
| **Logging** | Tool calls logged with parameters? Secrets and PII redacted? | Log every invocation to the SIEM, redacted (`audit-trail`, `pii-guard`). |

## B. Reviewing an MCP client or host (including your own agent platform)

| Risk | Check | Mitigation |
|------|-------|------------|
| **Local server compromise / one-click install** | Can web content or a deep link install or start a server? Is the exact command shown? | One-click installs **MUST** show the exact, untruncated command, flag it as dangerous, and require explicit approval. Never let web content trigger installation. Sandbox servers with minimal filesystem and network access. |
| **Rug pull** | Are tool definitions pinned? Re-approved when they change? | Hash the full tool definitions (names, descriptions, schemas) at approval time. Re-prompt on any change. |
| **Tool shadowing / cross-server escalation** | Can one server's description change how another server's tools are used? | Treat each server as its own trust domain. Namespace tools. Do not let descriptions from one server enter the context for another server's high-risk tools. |
| **SSRF in OAuth discovery** | Does the client fetch metadata, CIMD or redirect URLs taken from the server? | **SHOULD** require HTTPS (loopback excepted), block private, loopback and link-local ranges including `169.254.0.0/16`, re-check redirect targets, and consider an egress proxy. |
| **Authorization URL handling** (`MCP-URL-OPENED-VIA-SHELL`) | Does the client open server-supplied URLs with `open`/`xdg-open`/`start` through a shell? Accept `javascript:` or `file:`? | **MUST** allow only `http(s)`; **MUST** reject `javascript:`, `data:`, `file:`, `vbscript:`. **MUST NOT** open URLs through a shell. Use a non-shell platform opener. |
| **Mix-up attacks** | With several authorization servers, is the response bound to the right one? | Validate `iss` in the authorization response (RFC 9207). PKCE alone does not stop mix-up. |
| **Localhost redirect impersonation** (CIMD) | Only a localhost redirect URI? | Authorization servers show extra warnings and the redirect host. |
| **Human approval** | Are destructive, financial or data-sharing tool calls auto-approved (`MCP-AUTO-TRUST`, `LLM03-NO-HUMAN-APPROVAL`)? | Show full parameters. Never auto-approve those classes. Spending limits live outside the model. |
| **Data minimisation** | Do full tool results, with PII, go back into the model context? | Filter `tool_result` fields to an allowlist at the host. Use session-scoped placeholders for identifiers. |

## C. Reviewing MCP config files (`.mcp.json`, `.cursor/mcp.json`, `.vscode/mcp.json`, `claude_desktop_config.json`)

- `MCP-LAUNCH-PIN-CHECK`: `npx -y some-server` runs the latest release on every start. Pin the
  version (`some-server@1.4.2`) or the image digest (`image@sha256:…`). An unpinned launcher in a
  **committed** project config affects everyone who opens the repo.
- `MCP-PLAINTEXT-SECRET`: a literal token in `env`. Use `${env:VAR}`-style references or the OS
  keychain. If the file is committed, the token is leaked: **rotate it**, do not just delete it.
- `MCP-PLAINTEXT-TRANSPORT-CHECK`: an `http://` URL to a non-loopback host sends tokens in clear text.
- `MCP-AUTO-TRUST`: settings that auto-enable every project server or auto-approve tools. A cloned
  repo can then start code on the developer's machine.
- Review each configured third-party server as a dependency: who publishes it, what it can reach, and
  whether it is pinned.

## Tools

- `mcp-scan` (Invariant Labs / Snyk) or an equivalent: scans configured servers for tool poisoning and
  definition changes.
- The `owasp` scanner on the server's own code. An MCP server is an API server and every `owasp`
  category applies.
