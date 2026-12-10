---
name: ai-sec
description: Find and (on request) fix security risks in LLM features, AI agents and MCP servers/clients in JS/TS, Python and Go code. Covers the OWASP Top 10 for LLM Applications 2026 (prompt injection, sensitive disclosure, excessive agency, supply chain, poisoning, unbounded consumption, misinformation, hidden context exposure, vector/embedding weaknesses, improper output handling), the OWASP Top 10 for Agentic Applications 2026 (ASI01-ASI10: goal hijack, tool misuse, privilege abuse, memory poisoning, inter-agent trust, rogue agents) and the MCP 2026-07-28 security best practices (token passthrough, confused deputy, tool poisoning, rug pulls, unpinned servers). Use when the user asks to "run ai-sec", "check our LLM/agent/chatbot/RAG for security", "prompt injection review", "MCP security", "is this agent safe", "red-team the AI feature", or invokes /ai-sec.
user-invocable: true
---

# ai-sec

Find security risks in code that **calls a model, runs an agent, or speaks MCP**. Explain each one in
context and fix it when asked. Use it for chatbots, RAG search, document extraction, KYC assistants,
coding and ops agents, and MCP servers and clients.

`owasp` category 20 gives a one-paragraph summary of this area. This skill goes deep. Use it whenever
the repo calls an LLM provider, uses an agent framework, or contains an MCP server or MCP config.

## The one idea to keep

**Any text the model reads can carry instructions, and no prompt reliably stops that.** So every
control that matters sits **outside the model**:
- authorization in the tool, using the end user's rights
- validation of the model's output before any sink
- human approval for consequential actions
- caps on steps, tokens and spend

A finding is usually one of those four controls missing on a path where untrusted text reaches the
context.

## Default behavior

- **Report, do not auto-modify.** Fix only on `--fix` or an explicit request.
- **Default scope is the whole repository.** A path or flag narrows it.
- **Static by default.** `--redteam` sends requests to a running system and needs the `vapt` scope
  gate (see step 6).

## Invocation

```
/ai-sec                    Review the whole repo
/ai-sec <path>             Narrow to a directory or file
/ai-sec --diff | --staged  Changed or staged files only
/ai-sec --mcp              MCP servers, clients and config files only
/ai-sec --map              Only build the agent map (step 2) and stop
/ai-sec --redteam <url>    Authorized dynamic test of a running LLM feature (needs vapt-scope.txt)
/ai-sec --fix [scope]      Review, then apply fixes for confirmed findings
```

## Workflow

### 1. Inventory
Find where AI lives in the code:
- provider SDKs: `openai`, `@anthropic-ai/sdk`/`anthropic`, `@google/genai`, `ai` (Vercel AI SDK),
  `litellm`, `ollama`, Bedrock and Vertex clients
- frameworks: LangChain/LangGraph, LlamaIndex, CrewAI, AutoGen, OpenAI Agents SDK, Claude Agent SDK,
  Mastra, Pydantic AI
- vector stores: pgvector, Pinecone, Qdrant, Weaviate, Chroma, OpenSearch k-NN
- MCP: `@modelcontextprotocol/sdk`, `mcp`/`FastMCP`, `mcp-go`, and config files such as `.mcp.json`,
  `.cursor/mcp.json`, `.vscode/mcp.json`, `claude_desktop_config.json`

No AI code and no MCP config means stop and say so. Do not report generic findings.

### 2. Map the agents and data flows
For each LLM feature or agent, fill the map table at the top of `references/agentic.md`: trigger, what
it reads and how trusted that is, tools and their credentials, memory writes, approvals, limits. Then
mark the **lethal trifecta**: one context that has private data, untrusted content, and a way to send
data out. That map ranks everything that follows. A trifecta path is critical until shown otherwise.

### 3. Run the pre-filter
```sh
scripts/scan.sh [PATH]      # or --diff / --staged
```
Output is `RULE \t file:line \t text`. The scanner is **high-recall, low-precision**:
- `-CHECK` and `-INVENTORY` rules mark places to read, not findings.
- The other rules are candidates that still need triage.
The scanner cannot see the trifecta, missing approvals or missing tenant filters, which are the
highest-value findings. Those come from step 2.

### 4. Triage in context
Read the reference for each hit and decide using data flow:
- `references/llm-top10.md`: LLM01–LLM10 (2026 IDs, with the 2025→2026 mapping)
- `references/agentic.md`: ASI01–ASI10, plus the fintech defaults for agents
- `references/mcp.md`: MCP server, client and config review

Questions that settle most hits:
- **Can untrusted text reach this context?** Look at user input, uploads, URLs, email, RAG, tool
  output and memory. If no untrusted text can, most LLM01, LLM10 and ASI01 hits drop to low.
- **What is the worst tool this context can call, and with whose credentials?**
- **Where is the check enforced?** A check in the prompt does not count. A check in code does.
- **Does the model's output reach a sink** (shell, SQL, HTML, URL fetch, file path, money movement)
  **without schema validation?**

### 5. Report
Lead with one line: counts by severity, and whether a trifecta path exists. Then, per finding:
- severity and ID (`LLM03:2026`, `ASI05`, or `MCP` with the risk name)
- `file:line`
- the path from untrusted source to impact, in one or two sentences
- the fix, which must be a control outside the model

End with a coverage note: features reviewed, features out of scope, and whether anything was tested
dynamically.

For `sec-sweep`, write rows with `SKILL = ai-sec` and `RULE_ID = AI-<id>-<short>`, for example
`AI-LLM01-INTERPOLATED-SYSTEM-PROMPT` or `AI-ASI06-MEMORY-WRITE`.

### 6. Dynamic testing (only on `--redteam`)
Read `references/redteam.md`. First run `vapt/scripts/scope.sh check <url>`; when it fails, stop. Use
the canary method: plant a harmless token where the target will read it, and prove that the model
obeys it. Never use payloads that send, pay, delete or change data outside the test tenant. Write the
results as `vapt` findings and name `ai-sec` as the fix owner.

### 7. Fix (only on `--fix`)
Fix in this order, because each step removes the most risk for the least change:
1. **Break the trifecta.** Remove the outbound tool from contexts that read untrusted content, or
   require approval for it.
2. **Validate output with a schema** before any sink, then apply the sink's normal defence.
3. **Narrow tools and credentials** to the user's own rights.
4. **Add caps**: tokens, steps, spend, timeouts.
5. **Pin** models, MCP servers and tool definitions.

Confirm before changing a tool's interface or removing a capability that users rely on. Show the
diff. Never "fix" injection by adding prompt text alone; say so if that is the only change requested.

## Boundaries

- Static review of the application's own code and config. It does not assess the model itself
  (bias, jailbreak robustness of a base model) or a provider's platform security.
- Generic web bugs in AI code (SQLi, XSS, SSRF) belong to `owasp`. Report them through it, or with an
  `owasp` owner in `sec-sweep`.
- PII masking belongs to `pii-guard`, audit logging to `audit-trail`, rate limits and circuit
  breakers to `resilience`, and regulatory mapping of automated decisions to `regtech`.
- `--redteam` is a penetration test and follows every `vapt` rule. Without a valid scope file, it
  sends nothing.
- Defensive posture: prove impact with canaries, never with harmful payloads.

## Resources

- `references/llm-top10.md`: OWASP LLM Top 10 2026, checks and fixes, 2025→2026 ID mapping.
- `references/agentic.md`: OWASP Agentic Top 10 2026 (ASI01–ASI10), agent map, fintech defaults.
- `references/mcp.md`: MCP 2026-07-28 security best practices for servers, clients and configs.
- `references/redteam.md`: authorized dynamic testing with the canary method.
- `scripts/scan.sh`: heuristic pre-filter (JS/TS, Python, Go, MCP configs).
- Sibling skills: `owasp`, `pii-guard`, `audit-trail`, `resilience`, `regtech`, `threat-model`, `vapt`,
  `sec-sweep`.
