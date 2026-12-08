# 0005 — Merchant authentication: API key + HMAC request signing

- **Status**: accepted
- **Date**: 2026-12-08
- **Related**: `0001-modular-monolith-ports-and-adapters.md`, `docs/architecture/c4-2-conteineres.mmd`

## Context

Merchants call the gateway's API directly, server-to-server, with no third-party delegation involved. We need an authentication mechanism that is both easy to operate for a one-person team and defensible as "real production", since the project is meant to seed a real e-commerce system later.

## Options considered

### Option A — OAuth2 client credentials via self-hosted OpenIddict
OpenIddict (Apache-2.0, free for commercial use, license verified) implements the OAuth2/OIDC authorization server: `client_credentials` token endpoint, scopes, revocation via introspection.
- Pros: unambiguous permissive license; integrates natively with ASP.NET Core Identity/EF Core; gives fine-grained scopes (`payments:write`, `refunds:write`, ...) and centralized revocation without rotating a long-lived merchant secret.
- Cons: every client must implement token fetch + cache + refresh (extra round trip, clock-skew bugs, cache mistakes hammering `/connect/token`); this complexity competes for a one-person team's engineering time against what is actually critical here — the ledger and idempotency. No mainstream payment gateway (Stripe, Adyen, Mercado Pago, PagSeguro) authenticates a merchant calling it directly this way; adopting it here would be the exception, not the norm, which undermines the "defensible as real production" goal specifically at this point.

### Option B — API key (bearer secret) + per-request HMAC signature
The merchant receives a secret at onboarding; every request carries `Authorization: Bearer <secret>` (TLS protects it in transit) plus `X-Request-Timestamp` and `X-Request-Signature: HMAC-SHA256(secret, timestamp + "." + raw_body)`. The server recomputes the signature (constant-time comparison) and rejects requests outside a tolerance window (e.g. ±5 min), blocking replay.
- Pros: this is literally how real gateways do it — directly defensible without needing to justify the choice. It reuses the same HMAC+timestamp primitive already required for outgoing webhooks, so the signing/verification code is written and tested once and used in both directions (with distinct secrets per direction), reducing the total auth surface to maintain. No token server, no expiry management, no OAuth session clock-skew. Revocation = rotate the key (supporting two simultaneously active keys during rotation, as Stripe does).
- Cons: no automatic per-token expiry (mitigated by the fact that the secret itself never travels over the wire — only the signature does, unlike a bare bearer token); no standard protocol tooling, so each integrator implements the signature manually (the same friction the real market already accepts).

## Decision

We chose **Option B** because it is the real pattern for this domain (direct merchant → gateway, no delegation), it reuses the HMAC+timestamp primitive already required for webhooks, and it avoids a full authorization server competing for engineering time against the ledger and idempotency, which must be impeccable.

## Consequences

- Positive: one signing/verification component used for both inbound auth and outbound webhooks, with distinct secrets per direction (documented explicitly, to avoid a key-reuse security bug); simple to operate; matches real-world practice.
- Negative / accepted costs: no standard OAuth tooling; manual signing per integrator.
- What would make us revisit this decision: a real delegation scenario appears (a partner/marketplace app acting on behalf of a merchant) — at that point, add OpenIddict as a **secondary, optional** mechanism reserved for that case, not a replacement for this primary one.
