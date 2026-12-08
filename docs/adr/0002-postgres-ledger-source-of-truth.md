# 0002 — Postgres as the ledger's source of truth; Kafka as a derived stream

- **Status**: accepted
- **Date**: 2026-12-08
- **Related**: `0001-modular-monolith-ports-and-adapters.md`, `docs/architecture/dados.mmd`

## Context

The gateway needs a double-entry ledger and, per the roadmap, a Kafka-based event log with replay for that ledger (phase 2, after RabbitMQ). The ledger is also the system's most sensitive data: the merchant's balance. We need to decide whether Postgres or Kafka is the source of truth for that balance.

## Options considered

### Option A — Postgres ACID ledger (append-only) as source of truth; Kafka as a derived audit/replay stream
`ledger_entries` is append-only (insert-only, never update/delete); every `transaction_group_id` posts debits and credits that sum to zero. The same outbox already required for webhooks later feeds Kafka too, purely as a downstream consumer for audit/replay/analytics.
- Pros: the append-only ledger table already *is* an event log by construction — no second event-sourcing layer is needed to get history/replay. Balance reads stay a simple, correct `SUM()` over entries (or a snapshot table maintained in the same transaction, as a future optimization). Kafka never sits on the critical consistency path.
- Cons: not "textbook" event sourcing — if demonstrating classical ES (aggregates reconstructed by replaying events) were a specific portfolio goal, this option doesn't deliver that.

### Option B — Real event sourcing: Kafka as the write-side, Postgres as a projected read-model
- Pros: audit and replay are "native" to the model; conceptually scales if the domain grows into many aggregates with rich history.
- Cons: the merchant's balance — the most sensitive data in the system — would depend on an eventually-consistent projection from Kafka, introducing exactly the kind of lag the project's critical consistency/idempotency requirement forbids. Requires extra schema-evolution discipline (Avro/schema registry) to run sustainably, more infrastructure for one person to operate locally. Domain tests would need to simulate stream replay instead of asserting rows in a transaction directly.

## Decision

We chose **Option A** because the append-only ledger is already an event log by construction; event sourcing via Kafka would duplicate an invariant the ledger already guarantees and would move eventual consistency to the worst possible place in the system — the balance.

## Consequences

- Positive: no eventual consistency on the balance; Kafka (phase 2) is a pure downstream consumer of the same outbox used for RabbitMQ webhooks, so adding it later touches nothing in the domain.
- Negative / accepted costs: this is not a demonstration of classical event sourcing.
- What would make us revisit this decision: the domain growing to need point-in-time reconstruction of many aggregates with rules richer than debit/credit — not the case for a ledger.
