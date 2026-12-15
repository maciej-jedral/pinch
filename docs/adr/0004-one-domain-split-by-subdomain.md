# 0004. One domain, split by subdomain

- **Status:** Accepted (recorded retroactively on 2026-12-15)

## Context

The frontend runs on Vercel and the backend on EC2. Both need public HTTPS names. The AWS account is on the
Free plan, which cannot pay for Route 53 domain registration and will close.

## Decision

`pinchapp.fyi` is registered at Porkbun (`.fyi`, flat $5.66/year). The apex (and `www`, redirecting) points
to Vercel; `api.pinchapp.fyi` points to the EC2 Elastic IP. DNS records are managed in Terraform
([terraform ADR 0005](../../terraform/docs/adr/0005-dns-in-terraform.md)). Auto-renew is off and no card
is on file; the domain is renewed manually.

## Alternatives considered

- **Route 53 registration** — cannot be paid with Free-plan credits and dies with the account.
- **Free subdomain services** — they are on the Public Suffix List, so app and API would be cross-site.
- **`.ovh`** — closed to new registrations.
- **Separate names for app and API** — loses same-site behaviour.

## Consequences

- App and API are same-site, so cookies and CORS stay simple if a browser ever calls the API directly.
- DNS is never edited in the Porkbun dashboard, and Vercel's "use our nameservers" offer is never
  accepted: it would take the `api` record away from Terraform.
- The domain expires unless renewed by hand (~2027-09-18).
