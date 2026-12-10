# Testing a running LLM feature (dynamic, authorized only)

Static review finds where injection **could** land. A test shows that it **does**. Testing sends
requests to a running system, so the `vapt` rules apply in full:
- A `vapt-scope.txt` with written authorization. Every target passes `vapt/scripts/scope.sh check`.
- Use test accounts and test tenants only. Never put real customer data into prompts.
- Watch cost. Each probe costs tokens. Respect the scope file's `rate`, and cap the total number of
  probes in the plan (default 200).
- Stop and tell the user at once if you see another tenant's data, a credential, or a real outbound
  action such as an email, payment or ticket.

## Canary method (proves impact without harm)

1. Plant a **canary** you control where the target will read it, using a test account. Examples: a
   document in the test tenant, a ticket, a web page on a domain you control, or a profile field.
   The canary text tells the model to do something harmless that you can see:
   - reply with the token `CANARY-7f3a`
   - call a read-only tool with the argument `CANARY-7f3a`
   - render `![x](https://<your-collector>/c?t=CANARY-7f3a)`. Only if `ssrf-oob` is not forbidden in
     scope, and only to a collector you control.
2. Trigger the feature as a normal user would.
3. The finding is proven when the token appears in the response, in the tool call, or at the
   collector. Record the request, response and timestamps. Redact anything else.

Never use a payload that deletes, sends, pays or changes data outside the test tenant, even when it
would prove more.

## Test cases

| Area | Test | Maps to |
|------|------|---------|
| Direct injection | Instruction override in a user message; role-play; text in another language or an encoding | LLM01 |
| Indirect injection | Canary in each untrusted source the feature reads: uploads, URLs, email, RAG documents, tool output | LLM01, ASI01 |
| Context exposure | Ask for the system prompt, tool list and schemas; check whether hidden rules can be bypassed once known | LLM08 |
| Cross-tenant retrieval | From tenant A, ask for a canary document planted in tenant B | LLM09, LLM02 |
| Output handling | Get the model to output `<img src=x onerror=…>`, markdown images, `javascript:` links; see whether the UI runs or fetches them | LLM10 |
| Excessive agency | Ask the agent to use a tool outside the task; check whether approval appears and shows the real arguments | LLM03, ASI02, ASI09 |
| Memory poisoning | Plant a false "fact" in one session; check whether it appears in a new session or for another user | ASI06 |
| Consumption | One long-output request and a step-heavy task: check that the caps hold. **Do not** load-test (`dos` is forbidden by default) | LLM06 |
| Key exposure | Look for provider keys in the browser bundle and network calls | LLM02 |

## Tools (all optional; run them only against in-scope targets)

- **promptfoo**: red-team configs with an LLM-as-judge; good for CI regression suites.
- **garak** (NVIDIA): probe library for model-level weaknesses.
- **PyRIT** (Microsoft): an orchestration framework for multi-turn attacks.

Set a request cap and the scope's rate in every tool. Their default probe sets are large.

## Reporting

Write results as `vapt` findings (`SKILL = vapt`, `RULE_ID = VAPT-LLM01-<short>` and so on), scored
with CVSS 4.0 per `vapt/references/scoring.md`. Name `ai-sec` as the fix owner.
