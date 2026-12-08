# 0006 — Local-only deployment: Docker Compose / .NET Aspire, no cloud

- **Status**: accepted
- **Date**: 2026-12-08
- **Related**: `0001-modular-monolith-ports-and-adapters.md`, `0003-rabbitmq-retry-ladder-ttl-dlx.md`

## Context

The project has a strict zero-budget constraint: no paid cloud, and no reliance on a commercial "free tier" either. Research into current free-tier offerings (Fly.io, Render, Railway, Oracle Cloud, CloudAMQP) as of December 2026 found conflicting and recently-shrinking terms across the board — none of them are a stable foundation for a project meant to keep running indefinitely.

## Decision

The entire stack (API, PostgreSQL, RabbitMQ, and Kafka later) runs locally via Docker Compose / .NET Aspire orchestration. GitHub Actions CI (public repository) only builds and runs tests — there is no deploy step and no public URL.

## Consequences

- Positive: removes any dependency on volatile free-tier offerings and their hidden billing risk; full control over the environment; RabbitMQ self-hosted via Docker has no host-availability contingency to design around, since everything is local already (see `0003`).
- Negative / accepted costs: there is no public link to share as a live demo; showing the project means a README walkthrough/recording, or the viewer cloning the repo and running `docker compose up` themselves.
- What would make us revisit this decision: willingness to pay for hosting, or a genuinely stable always-free compute option appearing — at that point, a reverse-proxied single instance could be adopted without touching application code, since ports & adapters (`0001`) keeps broker/database access behind interfaces.
