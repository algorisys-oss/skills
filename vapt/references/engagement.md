# Engagement: authorization, scope, rules of engagement

Testing a system without permission is illegal in most countries (India: IT Act 2000 s.43 and s.66;
UK: Computer Misuse Act; US: CFAA), whatever the intent. Every `vapt` run starts here.

## 1. Authorization

Before any request, there must be **written permission from someone who can grant it** for the
specific systems: the system owner, or the client's authorised signatory in a contracted engagement.
For a third-party host (cloud provider, SaaS, payment gateway, KYC vendor) the app's owner cannot grant
permission; that provider's own policy applies, and most forbid testing their platform.

Record a reference to that permission in the scope file's `authorization` line — not the document
itself. Good references: `SOW-2026-114 signed 2026-12-08 by CISO`, `JIRA SEC-482 approved by
<role>`, `email from app owner 2026-12-09 "staging pentest approved"`.

Ask the user to confirm the permission exists. If they say the app is theirs, that covers hosts they
actually control (their staging server, their domain), not the shared services it runs on.

**Cloud note:** AWS, GCP and Azure allow customers to test their own resources for most services
without prior approval, but forbid DoS and testing the provider's infrastructure. Check the current
policy page if the target runs on a managed service you are unsure about.

## 2. The scope file

`vapt-scope.txt` at the repo or engagement root (or `$VAPT_SCOPE`). `scripts/scope.sh` reads it and
**fails closed**: no file, no `authorization`, no `allow`, or an expired or unparseable `window` → exit 2.

```
# vapt-scope.txt — engagement: <name>
authorization  SOW-2026-114 signed 2026-12-08 by <role>
owner          <team or role that approved>
env            staging                       # staging | uat | production | dev
window         2026-12-10T09:00:00+05:30 2026-12-12T18:00:00+05:30
rate           5                             # max requests/second for scripts and tools

allow          app.staging.example.com
allow          api.staging.example.com
allow          *.preview.example.com         # subdomains only, not preview.example.com itself
allow          203.0.113.10                  # IPv4 literal; list each IP, no CIDR
deny           pay.staging.example.com       # deny wins over allow (e.g. gateway sandbox)

forbid         dos bruteforce data-modification social-engineering physical
accounts       userA userB opsAdmin          # labels only; credentials stay out of this file
```

Test names used with `forbid` (`scope.sh forbids <name>`), so checklist steps can check them:

| Name | Covers |
|---|---|
| `dos` | Any load, flood, slow-request, ReDoS/decompression-bomb payload, smuggling beyond timing detection |
| `bruteforce` | More than a handful of login/OTP/reset attempts per account |
| `data-modification` | Creating/changing/deleting data outside the test accounts' own records |
| `race` | Parallel request bursts |
| `payments` | Any request that initiates a real or sandbox money movement |
| `notifications` | Anything that sends SMS, email or push to a real recipient |
| `uploads` | Uploading test files |
| `ssrf-oob` | Out-of-band callbacks to an external host |
| `scanning` | Automated scanners (nuclei, ZAP active, nmap) |
| `social-engineering`, `physical` | Always out of scope for this skill |

## 3. Rules of engagement (always on)

- **Stay in scope.** `scope.sh check` before every request, including redirects you follow, URLs found
  in responses, SSRF targets, and callback hosts. A host you discover is a finding to report, not a
  target to test.
- **Rate.** Never exceed `rate` requests/second across everything running. Default 2.
- **Accounts.** Use only the test accounts given. Never log in as a real customer, even with leaked
  credentials found during the test — report the leak instead.
- **Data.** Read the minimum needed to prove impact (one record, one field, redacted). Do not
  download datasets. If you hit real customer data in a non-production environment, stop and report it
  as its own finding (production data in staging is a DPDP/GDPR issue).
- **No persistence.** No web shells, no accounts left behind, no scheduled jobs. Remove anything you
  created (uploaded files, test records) or list it in the report for the owner to remove.
- **Out-of-band.** SSRF/XXE/blind-injection callbacks go to a host the user controls and lists in
  scope, not to public interaction services, because those log the victim's data on a third party.
- **Credentials and secrets found** (keys in JS bundles, `.env`, git history): prove they are live only
  if the scope allows it and only with a read-only, non-billable call; otherwise report as found and
  recommend rotation.

## 4. Stop conditions — pause and tell the user

- A critical finding: RCE, authentication bypass, admin takeover, live credentials, another tenant's or
  real customer's data.
- Signs of impact: 5xx rates rising, latency spikes, account lockouts of real users, alerts the client
  did not expect.
- The target answers from an IP or host not in scope (DNS changed, a CDN fronts something else).
- The window is about to end (`scope.sh` will refuse after it does).

For a critical in production, the client usually wants it reported immediately rather than at the end;
draft a short advisory (what, where, impact, interim mitigation) for the user to send.

## 5. Regulatory context (India and global)

- **RBI** (Master Direction on IT Governance, Risk, Controls and Assurance Practices, 2023; Cyber
  Security Framework for banks) expects periodic VAPT of critical and internet-facing systems, with
  findings tracked to closure.
- **CERT-In** maintains a list of empanelled information-security auditing organisations; regulated
  entities often need the audit from one of them. This skill supports the work; it does not make the
  report an empanelled audit.
- **PCI DSS v4.0.1** Req. 11.3 (vulnerability scans, internal and external by an ASV) and 11.4
  (penetration testing at least every 12 months and after significant change, including segmentation
  testing).
- **SEBI CSCRF** (2024) requires VAPT for regulated entities at a frequency by category.

Say which of these the report is meant to satisfy, and that the client's auditor decides whether it does.
