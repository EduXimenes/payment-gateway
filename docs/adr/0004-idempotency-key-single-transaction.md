# 0004 — Idempotency key via a single atomic transaction

- **Status**: accepted
- **Date**: 2026-12-08
- **Related**: `0001-modular-monolith-ports-and-adapters.md`, `docs/architecture/dados.mmd`, `docs/architecture/fluxo-pagamento-pix.mmd`

## Context

Idempotency is the project's single most critical correctness requirement: every write endpoint must accept a client-supplied `Idempotency-Key` and guarantee that retries — including concurrent, simultaneous retries — never duplicate or lose a financial effect.

## Design

Dedicated table `idempotency_keys`, unique constraint on `(merchant_id, idempotency_key)` (the key is scoped per merchant), with `request_hash` (hash of method + path + normalized body, to detect reuse of the same key with a different payload), `status` (`in_progress` | `completed`), `response_status_code`, `response_body` (cached response, replayed verbatim), and `created_at`.

## Options considered

### Option A — Single atomic transaction
In the same transaction that will write the business effect: `INSERT INTO idempotency_keys (..., status='in_progress') ON CONFLICT (merchant_id, idempotency_key) DO NOTHING RETURNING *`. If a row is returned, this request owns the key: it runs the business logic (ledger entries + outbox) and, in the **same transaction**, updates the row to `status='completed'` with the cached response. If no row is returned (conflict), it looks up the existing row: different `request_hash` → `409/422` (invalid reuse); same hash and `completed` → return the cached response (deterministic replay); same hash and `in_progress` → the second request blocks on Postgres's own unique-constraint lock (native MVCC behavior on conflicting inserts, no custom locking) until the first transaction commits or aborts.
- Pros: if the process crashes mid-processing, the whole transaction (insert + business logic + update) never commits — Postgres rolls it back automatically on connection loss, so an orphaned `in_progress` row can never exist. No reclaim/cleanup job needed for crash recovery. The simplest design that is correct by construction.
- Cons: a concurrent duplicate request blocks for the full duration of the first request's processing (acceptable here — it is exactly the right behavior for a financial operation; two in-flight identical calls must never race and return diverging results). Tune `lock_timeout`/`statement_timeout` so this fails fast instead of exhausting the connection pool under a retry storm.

### Option B — Two phases: commit `in_progress` immediately, process after, update at the end
- Pros: the second request gets a fast `409` instead of waiting for the first to finish processing.
- Cons: if the process crashes between committing `in_progress` and finishing, the key is permanently orphaned — requiring an extra staleness/reclaim mechanism (e.g. treat an `in_progress` row older than N seconds as abandoned) solely to compensate for a problem Option A does not have.

## Decision

We chose **Option A** because it is simpler and eliminates orphaned-key states by construction — exactly the kind of "duplicated or lost money" bug the project most needs to avoid. Applied uniformly across every write endpoint via a shared middleware/filter, not per endpoint.

## Consequences

- Positive: no orphaned state possible after a crash; one mechanism reused everywhere.
- Negative / accepted costs: concurrent duplicate requests block instead of failing fast; requires `lock_timeout`/`statement_timeout` tuning to protect the connection pool.
- What would make us revisit this decision: evidence that the blocking behavior under concurrency causes real operational pain that outweighs the correctness guarantee — unlikely for this domain.
