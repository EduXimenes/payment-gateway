# Constitution — GatewayPayment

> Principles and quality bar for this project. Every devflow agent reads this file.
> Keep it short. Change it via PR, like code.

## Context

- **What it is**: an open-source payment gateway simulator (Pix, then card), domain-agnostic of the payment method, built as a senior portfolio project and designed to double as a reusable base for a real e-commerce system later.
- **Goal**: portfolio, with decisions defensible as real production, not just a demo.
- **Rigor**: production-grade.
- **Language**: documentation in English; code (names, comments, commits) in English.

## Principles

1. **Spec before code.** Every feature starts in `docs/specs/NNN-slug/spec.md` with verifiable acceptance criteria.
2. **Tests before implementation.** Every acceptance criterion has a test that failed before it passed.
3. **Simplicity.** The simplest solution that satisfies current requirements. Abstraction only with two real usages or a reason recorded in an ADR.
4. **Decisions recorded.** Hard-to-reverse decisions become an ADR in `docs/adr/`.
5. **Done = verified.** `.claude/verify.sh` green, review done, affected documentation updated.

## Architecture

- Style: modular monolith with ports & adapters (hexagonal). See `docs/architecture/README.md` and `docs/adr/0001`–`0006` for the full rationale.
- Architecture rules enforced by tests (e.g. NetArchTest): Domain does not reference Infrastructure; payment methods and the acquirer are only reachable through their ports.
- External integrations (acquirer/PSP, card vault) always sit behind a port (interface) with a replaceable adapter — simulated today, swappable for a real one later without touching the domain.
- No commercial-license libraries: MassTransit, MediatR, AutoMapper, Duende IdentityServer are out. Messaging via `RabbitMQ.Client` directly with a hand-rolled outbox.
- Deployment: local-only via Docker Compose / .NET Aspire; CI (GitHub Actions) builds and tests only, no deploy (`docs/adr/0006`).

## Quality bar

- Build with no warnings (warnings as errors).
- Automatic formatting and lint; no style debate in review.
- Tests: unit tests for domain rules; integration tests with real dependencies (containers) for persistence, messaging and HTTP; names that describe behavior.
- Coverage is not a goal; covered acceptance criteria and failure scenarios are.
- Errors: domain exceptions/Result pattern; ProblemDetails on the API; never swallow an exception.
- Structured logs, no sensitive data. Traces/metrics on I/O operations.
- Security: external input always validated; secrets never in the repository. This is a payment gateway — never log card numbers, CVV, or full PANs; treat all payment and personal data as sensitive by default.

## Workflow

- Commits: Conventional Commits, one per task. Automatic commit by the agent: yes, local only. Push and merge: always by the human.
- Branches: `feat/NNN-slug`, `fix/...`.
- Review: spec-reviewer + quality-reviewer on every feature; security-reviewer whenever external input, authentication, money, or personal data is touched.

## Out of scope / forbidden

- No real card networks, acquirers, or PSPs are integrated — this is a portfolio simulation, not a PCI-DSS production system.
