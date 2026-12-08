# 0003 — RabbitMQ retry/DLQ topology: TTL + Dead Letter Exchange ladder

- **Status**: accepted
- **Date**: 2026-12-08
- **Related**: `0001-modular-monolith-ports-and-adapters.md`, `docs/architecture/fluxo-webhook-retry-dlq.mmd`

## Context

Webhook delivery to merchants must survive transient failures with exponential backoff, a dead-letter queue (DLQ), and manual replay — using only RabbitMQ self-hosted via Docker, with no commercial messaging library (MassTransit is out) and no custom broker image if avoidable, since this is meant to be a reusable base for a real system later.

## Options considered

### Option A — `rabbitmq-delayed-message-exchange` plugin
An exchange with a per-message `x-delay` header, giving arbitrary delay per message instead of a fixed ladder.
- Pros: simpler topology — one exchange, arbitrary delay per message.
- Cons: the plugin's official repository was archived as "no longer maintained" in April 2026. It also requires a custom RabbitMQ Docker image instead of the official one, increasing deploy surface. Betting delivery reliability — and future RabbitMQ/Erlang compatibility — on an abandoned plugin is an unnecessary risk for a project meant to seed a real e-commerce system.

### Option B — Retry ladder: TTL + Dead Letter Exchange (native, no plugin)
Main exchange `webhooks.dispatch` → queue `webhooks.deliver`, consumed by a worker that POSTs the HMAC-signed webhook. On failure, the message is republished to a waiting queue with a fixed `x-message-ttl` and `x-dead-letter-exchange` pointing back to `webhooks.dispatch` once the TTL expires: `webhooks.retry.10s` → `webhooks.retry.1m` → `webhooks.retry.5m` → `webhooks.retry.30m` → `webhooks.retry.2h`. After the ladder is exhausted, the message lands in the terminal `webhooks.dlq`, never auto-consumed.
- Pros: 100% native to RabbitMQ, runs on the official `rabbitmq:management` image, no custom build. Attempt count comes for free from the `x-death[0].count` header RabbitMQ itself populates on every dead-letter — no custom counter needed. An admin tool/script that reads `webhooks.dlq` and republishes to `webhooks.dispatch` gives exactly the "DLQ + replay" requirement.
- Cons: fixed backoff steps instead of continuous delay (acceptable — it also bounds queue cardinality); more queues declared (one per rung).

## Decision

We chose **Option B** because Option A depends on a plugin that has been officially unmaintained since April 2026, which is unacceptable for a base meant to support a real e-commerce system later.

## Consequences

- Positive: no plugin dependency, documented native pattern, runs on the official image.
- Negative / accepted costs: fixed backoff rungs instead of arbitrary delay; a small, bounded set of extra queues to declare and monitor.
- Cross-cutting note: RabbitMQ delivery is at-least-once, never exactly-once — the merchant can receive the same webhook twice even without a visible failure. The signed payload must carry a stable event id so the merchant can deduplicate on their side; this is a shared contract, not an implementation detail.
- What would make us revisit this decision: the plugin becoming actively maintained again with a compatibility guarantee, or a need for truly arbitrary per-message delay that the fixed ladder cannot approximate.
