# GatewayPayment

Principles, quality bar and conventions: @docs/constitution.md

## Commands
- Fast verification (same as the hook runs): `bash .claude/verify.sh`
- Build: `dotnet build --nologo -warnaserror`
- One test class: `dotnet test --filter "FullyQualifiedName~HealthEndpointTests"`
- Integration tests (need Docker): none yet — none exist, `verify.sh` only runs unit tests.
- Run locally: `dotnet run --project src/GatewayPayment.Api`

## Pitfalls
- Packages are centrally managed in `Directory.Packages.props` (`ManagePackageVersionsCentrally`) — add new packages there, not with a `Version` on the `PackageReference`.
- `tests/Directory.Build.props` suppresses CA1707 so xUnit's `Method_Scenario_Expected` naming doesn't fail the warnings-as-errors build.
- No commercial-license libraries: MassTransit, MediatR, AutoMapper, Duende IdentityServer are banned — see `docs/adr/`. Messaging goes through `RabbitMQ.Client` directly with a hand-rolled outbox.
- Merchant auth is API key + per-request HMAC signature, not OAuth2 (`docs/adr/0005-merchant-auth-api-key-hmac.md`) — reuses the same signing primitive as outbound webhooks, with distinct secrets per direction.
- Idempotency key handling must go through the shared middleware/filter (single atomic transaction, `docs/adr/0004-idempotency-key-single-transaction.md`) — never implement it per endpoint.
- Architecture is decided: see `docs/architecture/README.md` and `docs/adr/0001`–`0006`. Read those before adding domain code.

## Flow
- Features follow `/devflow:feature`: spec in `docs/specs/`, plan and tasks in the same folder.
- Architecture decisions: `docs/adr/`. Diagrams: `docs/architecture/`.
