# OWASP Top 10 for Agentic Applications 2026 (ASI01–ASI10)

Published by the OWASP GenAI Security Project on 9 December 2025. It covers systems where a model
**plans, keeps memory, calls tools and acts with delegated authority**. Use it together with
`llm-top10.md`. An agent has every LLM risk plus these.

The project also took in the **Agent Control Standard (ACS)** in September 2026. ACS defines middleware
hooks in agent platforms where policy is enforced at runtime. Where a framework supports such hooks, a
finding's fix is usually "enforce at the hook", not "tell the model".

First, map the agent. Writing this table is the most useful part of the review:

| Agent | Who triggers it | What it reads (trust level) | Tools + credentials | Memory it writes | Who approves actions | Step/spend limits |
|-------|-----------------|------------------------------|---------------------|-------------------|----------------------|-------------------|

Every row that combines untrusted input with a state-changing tool and no approval is a candidate
finding.

---

### ASI01 Agent Goal Hijack (Critical)
An attacker changes what the agent is trying to do, usually by indirect prompt injection in an email,
document, ticket, web page or tool result.
- **Check:** can content from outside the trust boundary reach the planning context of an agent that
  has write tools?
- **Fix:** split privileges. A quarantined model reads untrusted content and returns only typed data
  to a privileged planner, which never sees the raw text. Re-check the goal before each consequential
  action, and require approval for actions outside the declared task.

### ASI02 Tool Misuse & Exploitation (High)
The agent uses legitimate tools in harmful ways: wrong arguments, unsafe chains such as read secret →
http_post, or poisoned tool descriptions.
- **Check:** tool arguments validated in code (types, ranges, allowlisted hosts and paths)? Rate limits
  per tool? Chains that move data from a private source to an outbound tool?
- **Fix:** strict schemas with `additionalProperties: false`, argument allowlists, per-tool quotas,
  and data-flow rules such as "after reading customer data, no outbound tools without approval".

### ASI03 Identity & Privilege Abuse (Critical)
The agent acts with a shared service account, a long-lived token or broad scopes, so any hijack gets
all of it. Also: one user's agent acts on another user's data.
- **Check:** do tools use the end user's delegated, scoped, short-lived credentials? Is there a
  separate identity per agent? Does the audit log show user **and** agent?
- **Fix:** OAuth token exchange or on-behalf-of flows with narrow scopes; per-agent workload identity;
  credentials kept outside the context window, never pasted into prompts.

### ASI04 Agentic Supply Chain Vulnerabilities (High)
Malicious or compromised MCP servers, tools, plugins, prompt templates or agent frameworks, loaded at
install time or found at runtime.
- **Check:** pinned versions or digests for MCP servers and tools? Are tool definitions re-reviewed
  when they change (rug pull)? Is there an allowlist of registries? See `mcp.md`.
- **Fix:** pin and verify checksums, keep an inventory, alert on definition changes, and run servers
  sandboxed.

### ASI05 Unexpected Code Execution (Critical)
Natural language becomes code that runs: code-interpreter tools, `eval` of generated code, generated
shell commands, generated SQL, or template rendering.
- **Check:** `LLM03-HIGH-RISK-TOOL` and `LLM10-MODEL-OUTPUT-TO-SINK` hits. What sandbox is there?
  Network? Secrets in its environment? Time and memory limits?
- **Fix:** run in an ephemeral container or microVM with no network by default, no credentials, a
  read-only base and a time limit. Never run generated code in the application process.

### ASI06 Memory & Context Poisoning (High)
False or malicious content is written into memory, a RAG store or a shared scratchpad, and shapes
later sessions and other users.
- **Check** (`ASI06-MEMORY-WRITE-CHECK`): what can write to long-term memory? Is memory scoped per
  user or tenant? Can content from untrusted input be saved as "facts"? Is there expiry and provenance?
- **Fix:** memory per user and tenant; provenance on every entry; no automatic promotion from untrusted
  input to shared memory; users can view and delete; expiry.

### ASI07 Insecure Inter-Agent Communication (High)
Messages between agents (A2A, queues, shared state) without authentication, integrity or replay
protection, so an attacker can spoof an agent or inject messages.
- **Check** (`ASI07-INTER-AGENT-CHANNEL-CHECK`): is the peer agent authenticated (mTLS, signed tokens)?
  Are agent cards and capabilities verified? Is a peer's output treated as untrusted input?
- **Fix:** authenticate and authorise every hop; sign messages when the channel crosses trust
  boundaries; check nonces and timestamps; never let a peer's message raise privileges.

### ASI08 Cascading Failures (Medium → High)
One agent's error or compromise spreads through a pipeline of agents: a loop, an amplification, a
wrong value that every later step trusts.
- **Check** (`ASI08-MULTI-AGENT-INVENTORY`): limits on depth, fan-out, total steps and total spend per
  task? Checks between stages? A kill switch?
- **Fix:** global budgets per task, validation between stages, circuit breakers (`resilience`), and a
  way to stop all agents for a tenant.

### ASI09 Human-Agent Trust Exploitation (High)
People approve harmful actions because the agent's summary was persuasive, wrong or manipulated.
Approval becomes a rubber stamp.
- **Check:** does the approval screen show the **raw action and arguments** (amount, payee, recipient,
  SQL) or only the model's description of them? Is approval fatigue designed out?
- **Fix:** render approvals from the structured tool call, not from model text. Highlight risky
  fields. Require a second approver above amount thresholds. Never let the agent write the approval
  prompt.

### ASI10 Rogue Agents (High)
An agent keeps acting outside policy through compromise, misalignment or drift while it still looks
legitimate.
- **Check:** is every tool call logged with user, agent, arguments and result (`audit-trail`)? Is there
  behaviour monitoring, such as unusual tools, volumes or destinations? Can one agent be revoked?
- **Fix:** immutable action logs, anomaly alerts, per-agent revocation, and periodic re-review of agent
  permissions.

---

## Fintech defaults for agents

These are the house position for banking, NBFC and payments agents. Deviations need a written reason:
- No agent initiates or approves money movement, credit decisions or KYC outcomes without a human
  approver who sees the structured action.
- An agent never holds a credential with more rights than the user it acts for.
- Every agent action is audit-logged with the user identity, agent identity, model and version, tool,
  arguments (redacted) and result.
- Customer-facing agents get no tool that can reach another customer's data, even when filtered.
  Enforce the boundary in the data layer.
