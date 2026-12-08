# 0001 — Modular monolith with ports & adapters

- **Status**: accepted
- **Date**: 2026-12-08
- **Related**: `docs/architecture/README.md`, `docs/constitution.md`

## Context

GatewayPayment is a payment gateway simulator built as a senior portfolio project, maintained by a single person, and explicitly meant to double as a reusable base for a real e-commerce system later. The most critical quality attribute is consistency/idempotency: money must never be duplicated or lost. Payment methods (Pix now, card later) must be swappable without touching the domain core — today they are simulated, later they could call real acquirers.

## Options considered

### Option A — Modular monolith with ports & adapters (hexagonal)
Each bounded context (Payments, Ledger, Merchants/Auth, Webhooks/Outbox, Reconciliation) is a module with an isolated domain behind interfaces (ports). The API, the outbox dispatcher worker, and later the admin dashboard share the same process/solution.
- Pros: the critical "debit ledger + write outbox event" invariant fits in a single ACID transaction against one Postgres database — solving the project's hardest requirement without a distributed saga. High testability (pure domain, adapters swappable with fakes/containers). Minimal operational cost (one process, one database) for a one-person team. A clean module boundary can be extracted into its own service later if ever needed.
- Cons: module boundaries only hold with discipline + architecture tests (e.g. NetArchTest); without that it drifts into a "big ball of mud" over time. A bug in one module can in theory affect the whole process (mitigated by exception isolation).

### Option B — Microservices
Each bounded context is its own process and deployment, communicating over the network/messaging.
- Pros: real failure isolation and independent deploys; looks more impressive on paper.
- Cons: "debit + emit event" atomicity becomes a distributed saga — directly undermining the project's most critical quality attribute. Multiplies operational cost (N databases/schemas, N pipelines, distributed observability) for a one-person team running everything locally with zero budget.

### Option C — Traditional N-tier (Controllers → Services → Repositories, no explicit ports)
Horizontal technical layers, no explicit dependency inversion of the domain over infrastructure.
- Pros: faster to start, fewer files/abstractions.
- Cons: the domain ends up depending on EF Core/infrastructure details directly, making it hard to unit-test business rules (refund calculation, a payment's state machine) without a database. Swapping an adapter (e.g. simulating a different acquirer) turns into a wide refactor instead of a new interface implementation.

## Decision

We chose **Option A** because it is the only one that solves consistency/idempotency without distributing the transaction, and the cost of maintaining ports is low for a one-person team.

## Consequences

- Positive: one ACID transaction covers ledger + outbox; adapters (Pix, card, acquirer, card vault) are swappable behind ports without touching the domain; low operational cost; easy to test.
- Negative / accepted costs: requires architecture tests to enforce module boundaries over time; no independent scaling per module.
- What would make us revisit this decision: the team grows beyond one person with genuinely decoupled deploy cadences per module, or a module needs to scale independently under real load — neither applies today.
