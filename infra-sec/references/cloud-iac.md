# Cloud infrastructure as code (Terraform / OpenTofu, CloudFormation, policy JSON)

The grep rules find the obvious misconfigurations. The serious ones are often **combinations**: a
public endpoint, plus a role with `*`, plus no logging. Report a chain as one finding at the chain's
severity.

## Storage and data

| Rule | Risk | Severity | Fix |
|------|------|----------|-----|
| `CLOUD-PUBLIC-BUCKET` | Public ACL, or the account/bucket public-access block turned off. The classic KYC-document leak. | Critical when the bucket holds documents or PII | Turn on the S3 Block Public Access settings (account and bucket); `BucketOwnerEnforced` object ownership; serve files through signed, short-lived URLs or CloudFront with OAC. |
| `CLOUD-GCP-PUBLIC-MEMBER` | `allUsers`/`allAuthenticatedUsers` on a bucket, function or dataset. `allAuthenticatedUsers` means **any Google account**, not your users. | Critical for data | Remove; turn on uniform bucket-level access and public access prevention. |
| `CLOUD-ENCRYPTION-DISABLED` | Unencrypted disk, database, bucket or state backend (`encrypt = false`). | Medium; High for regulated data (PCI Req. 3, RBI, DPDP) | Encrypt at rest with KMS customer-managed keys for regulated data; turn on default encryption. |
| `CLOUD-KMS-NO-ROTATION` | Key rotation off. | Low → Medium | `enable_key_rotation = true`. |
| `CLOUD-NO-RECOVERY-CHECK` | No final snapshot, no deletion protection, backup retention 0, versioning off. | Medium (ransomware and accidental deletion) | Turn them on for production data stores; use object lock or immutable backups for critical records. |
| `CLOUD-STATE-FILE-IN-REPO` | `terraform.tfstate` committed. State holds every resource attribute in **plaintext**, including generated passwords. | High | Remote backend (S3 with encryption, locking and restricted access, or Terraform Cloud); delete the file from history; rotate what it contained. |

## Network exposure

| Rule | Risk | Severity |
|------|------|----------|
| `CLOUD-OPEN-INGRESS-CHECK` | `0.0.0.0/0` or `::/0` ingress. Fine on 80/443 for a public load balancer; **critical** on 22, 3389, database ports or admin panels. Read the port range on the same resource. | Varies |
| `CLOUD-PUBLIC-ENDPOINT-CHECK` | `publicly_accessible = true` on RDS, public IPs on instances, Azure `public_network_access_enabled`, Cloud SQL `ipv4_enabled`. | High for databases |
| `CLOUD-IMDSV1-ALLOWED` | `http_tokens = "optional"`: IMDSv1 lets any SSRF read instance credentials. Capital One, 2019. | High |
| `CLOUD-WEAK-TLS` | TLS 1.0/1.1 allowed on load balancers, CDNs or databases. PCI DSS forbids it. | Medium |

Fix: private subnets and private endpoints (PrivateLink, Private Service Connect) for data stores;
SSM Session Manager or IAP instead of SSH open to the world; `http_tokens = "required"` with
`http_put_response_hop_limit = 1`; TLS 1.2 minimum.

## Identity

| Rule | Risk | Severity |
|------|------|----------|
| `CLOUD-IAM-WILDCARD-ACTION` | `"Action": "*"` or `"s3:*"`. | High (Critical with `Resource: *`) |
| `CLOUD-IAM-WILDCARD-RESOURCE-CHECK` | `"Resource": "*"`. Needed for some read-only and describe actions; dangerous with write actions. | Medium → High |
| `CLOUD-PUBLIC-PRINCIPAL` | `"Principal": "*"` in a resource policy (bucket, queue, KMS key, role trust). Without a condition, the resource is public. | Critical |
| `CLOUD-ADMIN-POLICY-ATTACHED` | `AdministratorAccess`/`PowerUserAccess`/`IAMFullAccess` on a role used by an application or CI. | High |
| `CLOUD-GCP-PRIMITIVE-ROLE` | `roles/owner`/`roles/editor` on a service account. | High |
| `CLOUD-OIDC-WILDCARD-SUBJECT` | CI OIDC trust bound to `repo:org/*` or `*`: **any** repo, branch or fork PR in scope can assume the role. | Critical for deploy roles |
| `CLOUD-HARDCODED-CREDENTIAL` / `CLOUD-AWS-ACCESS-KEY` | Credentials in code. | Critical (rotate first, then remove) |

Fix: least-privilege policies generated from access logs (IAM Access Analyzer), `iam:PassRole` limited
to specific roles, conditions on resource policies (`aws:SourceArn`, `aws:PrincipalOrgID`), OIDC
subjects pinned to repo, environment and branch, no long-lived keys (use roles, workload identity, or
managed identities).

## Logging and detection

`CLOUD-LOGGING-DISABLED`: CloudTrail with log-file validation, multi-region, and organisation trail;
VPC flow logs; GCP audit logs including Data Access for sensitive services; Azure diagnostic settings.
CERT-In's April 2022 directions require **180 days of log retention, kept in India**, for covered
entities. PCI DSS Req. 10 needs 12 months, with 3 months immediately available. `audit-trail` and
`regtech` own the mapping; flag the gap here.

## Residency (hand to `regtech`)

Note the regions resources are deployed in. RBI's 2018 payment-data storage circular requires payment
system data to be stored **only in India**. DPDP Act cross-border rules apply to personal data. A
`region`, `location` or replica outside India on a bucket, database or backup of payment or KYC data
is a `regtech` finding. Cite the resource and let `regtech` judge it.

## Tools (run them when installed)

- `trivy config .` or `checkov -d .`: broad policy libraries (CIS AWS/GCP/Azure). Also note `tfsec`
  is now part of trivy.
- `terraform plan` output scanned with the same tools catches values computed from modules.
- Cloud-side posture (Prowler, ScoutSuite, AWS Security Hub) sees drift that IaC cannot. That is a
  live-account assessment and needs authorization in the way `vapt` does.
