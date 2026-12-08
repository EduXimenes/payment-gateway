# Architecture — GatewayPayment

## Overview

GatewayPayment is a payment gateway simulator built as a senior portfolio project, designed to double as a reusable base for a real e-commerce system later. It exposes a merchant-facing API that accepts charges (Pix first, card later), routes them to a simulated acquirer behind a replaceable port, keeps a double-entry ledger, and delivers reliable signed webhooks back to the merchant.

## Quality requirements driving the design

- **Consistency / idempotency (critical)**: money must never be duplicated or lost. Every write endpoint accepts an `Idempotency-Key`; the ledger is append-only and ACID.
- **Reusable base for a real system**: decisions must be defensible as "real production", not just a demo — payment methods and the acquirer sit behind ports so a real PSP/acquirer can replace the simulated one without touching the domain.
- **Zero budget, self-operated**: no paid cloud, no reliance on commercial "free tier" offerings (research found these unstable as of Dec 2026). Everything runs locally via Docker Compose / .NET Aspire.
- **No commercial-license dependencies**: MassTransit, MediatR and AutoMapper are excluded; messaging goes through `RabbitMQ.Client` directly with a hand-rolled outbox.
- **Observability**: OpenTelemetry from the start — queue depth and outbox lag are first-class signals, not an afterthought.

## Decisions

| ADR | Decision |
|---|---|
| [0001](../adr/0001-modular-monolith-ports-and-adapters.md) | Modular monolith with ports & adapters (hexagonal) |
| [0002](../adr/0002-postgres-ledger-source-of-truth.md) | PostgreSQL is the ledger's source of truth; Kafka (phase 2) is a derived audit/replay stream |
| [0003](../adr/0003-rabbitmq-retry-ladder-ttl-dlx.md) | RabbitMQ retry/DLQ topology: TTL + Dead Letter Exchange ladder, no plugin |
| [0004](../adr/0004-idempotency-key-single-transaction.md) | Idempotency key enforced via a single atomic transaction |
| [0005](../adr/0005-merchant-auth-api-key-hmac.md) | Merchant authentication: API key + per-request HMAC signature, not OAuth2 |
| [0006](../adr/0006-local-only-deployment.md) | Local-only deployment: Docker Compose / .NET Aspire, no cloud |

## Diagrams

### System context
Who talks to GatewayPayment, and which external systems it depends on (all simulated today, real behind the same ports tomorrow).

![Context](img/c4-1-contexto.svg)

```mermaid
flowchart LR
  merchant["👤 Merchant<br/><small>store/app integrating via API</small>"]:::person
  operator["👤 Operator<br/><small>internal staff</small>"]:::person
  sys["GatewayPayment<br/><small>payment gateway simulator</small>"]:::system
  psp["Acquirer / PSP<br/><small>simulated external system</small>"]:::external
  vault["Card Vault<br/><small>simulated tokenizer</small>"]:::external

  merchant -- "creates charges, reads balance [HTTPS/JSON, API key+HMAC]" --> sys
  sys -- "delivers status webhooks [HTTPS, HMAC-signed]" --> merchant
  operator -- "views transactions, reconciliation [HTTPS]" --> sys
  sys -- "authorizes/captures payment [HTTPS, simulated]" --> psp
  psp -- "confirms payment [HTTPS webhook, simulated]" --> sys
  sys -- "tokenizes/detokenizes card [HTTPS, simulated]" --> vault

  classDef person fill:#08427b,color:#fff,stroke:#052e56
  classDef system fill:#1168bd,color:#fff,stroke:#0b4884
  classDef external fill:#999,color:#fff,stroke:#6b6b6b
```

### Containers
The whole system is a single Docker Compose / .NET Aspire stack — one process for the API, one worker for the outbox dispatcher, one admin dashboard, Postgres, and RabbitMQ (Kafka joins later, purely as a downstream consumer).

![Containers](img/c4-2-conteineres.svg)

```mermaid
flowchart LR
  merchant["👤 Merchant"]:::person
  operator["👤 Operator"]:::person

  subgraph sys["GatewayPayment (single Docker Compose / .NET Aspire stack)"]
    api["API<br/><small>.NET 10 / ASP.NET Core</small><br/>Payments, Merchants/Auth, Reconciliation modules"]:::container
    dispatcher["Outbox Dispatcher<br/><small>.NET 10 BackgroundService</small><br/>publishes events, delivers webhooks with retry"]:::container
    dashboard["Admin Dashboard<br/><small>web app</small><br/>transactions, refunds, balance"]:::container
    db[("PostgreSQL<br/><small>ledger, accounts, outbox,<br/>idempotency keys, merchants</small>")]:::db
    mq[["RabbitMQ<br/><small>webhooks.dispatch + retry ladder + DLQ</small>"]]:::queue
    kafka[["Kafka<br/><small>phase 2 — ledger audit/replay stream</small>"]]:::future
  end

  psp["Acquirer / PSP simulado"]:::external
  vault["Card Vault simulado"]:::external

  merchant -- "REST [HTTPS/JSON, API key+HMAC]" --> api
  operator -- "HTTPS" --> dashboard
  dashboard -- "REST [HTTPS/JSON]" --> api
  api -- "reads/writes [SQL]" --> db
  api -- "calls [in-process]" --> psp
  api -- "calls [in-process]" --> vault
  dispatcher -- "reads outbox [SQL]" --> db
  dispatcher -- "publishes [AMQP]" --> mq
  mq -- "delivers [AMQP]" --> dispatcher
  dispatcher -- "POST signed webhook [HTTPS, HMAC]" --> merchant
  dispatcher -. "feeds (phase 2) [AMQP]" .-> kafka

  classDef person fill:#08427b,color:#fff,stroke:#052e56
  classDef container fill:#1168bd,color:#fff,stroke:#0b4884
  classDef db fill:#1168bd,color:#fff,stroke:#0b4884
  classDef queue fill:#1168bd,color:#fff,stroke:#0b4884
  classDef future fill:none,color:#1168bd,stroke:#1168bd,stroke-dasharray:4 4
  classDef external fill:#999,color:#fff,stroke:#6b6b6b
  style sys fill:none,stroke:#0b4884,stroke-dasharray:5 5
```

### Components — API container
The API is a modular monolith: each module owns its domain behind a port, so a payment method or the acquirer can be swapped without touching the others.

![Components](img/c4-3-componentes-api.svg)

```mermaid
flowchart TB
  merchant["👤 Merchant"]:::person

  subgraph api["API"]
    auth["Merchants/Auth<br/><small>module</small><br/>API key + HMAC verification"]:::component
    idem["Idempotency<br/><small>module</small><br/>middleware, idempotency_keys"]:::component
    payments["Payments<br/><small>module</small><br/>charge lifecycle, Pix/card ports"]:::component
    ledger["Ledger<br/><small>module</small><br/>double-entry accounting"]:::component
    webhooks["Webhooks/Outbox<br/><small>module</small><br/>writes outbox transactionally"]:::component
    reconciliation["Reconciliation<br/><small>module</small><br/>read side for dashboard"]:::component
    acquirer["Acquirer Simulator<br/><small>PSP port adapter</small><br/>artificial latency/failure"]:::component
    cardvault["Card Vault Adapter<br/><small>tokenization port adapter</small>"]:::component
  end

  merchant -- "REST [HTTPS/JSON]" --> auth
  auth -- "verifies, forwards" --> idem
  idem -- "same transaction" --> payments
  payments -- "posts entries" --> ledger
  payments -- "writes event (same tx)" --> webhooks
  payments -- "Pix/card [in-process port]" --> acquirer
  payments -- "tokenize/detokenize [in-process port]" --> cardvault
  reconciliation -- "reads" --> ledger

  classDef person fill:#08427b,color:#fff,stroke:#052e56
  classDef component fill:#85bbf0,color:#000,stroke:#5d82a8
  style api fill:none,stroke:#0b4884,stroke-dasharray:5 5
```

### Flow — Pix charge (happy path + idempotent retry)
![Pix flow](img/fluxo-pagamento-pix.svg)

```mermaid
sequenceDiagram
  autonumber
  participant M as Merchant
  participant API
  participant DB as PostgreSQL
  participant PSP as Acquirer simulado
  participant D as Outbox Dispatcher
  participant MQ as RabbitMQ

  M->>API: POST /charges (Idempotency-Key, method=pix) [HTTPS/JSON, API key+HMAC]
  API->>DB: INSERT idempotency_keys ON CONFLICT DO NOTHING [SQL]
  alt chave nova
    API->>DB: INSERT charge (pending) + BR Code [SQL, mesma transação]
    API-->>M: 201 Created { br_code } [HTTPS/JSON]
  else chave repetida (retry do merchant)
    API-->>M: 200 OK (resposta cacheada) [HTTPS/JSON]
  end

  PSP->>API: POST /webhooks/psp (pagamento confirmado) [HTTPS, assinado, simulado]
  API->>API: valida assinatura do PSP + idempotência do evento
  alt evento novo
    API->>DB: UPDATE charge=confirmed + lançamentos no ledger + INSERT outbox [SQL, mesma transação]
    API-->>PSP: 200 [HTTPS]
    D->>DB: lê outbox pendente [SQL]
    D-)MQ: publica webhooks.dispatch [AMQP]
    MQ-)D: entrega para consumo [AMQP]
    D->>M: POST webhook assinado (pagamento confirmado) [HTTPS, HMAC]
  else evento repetido
    API-->>PSP: 200 (sem efeito) [HTTPS]
  end
```

### Flow — Card charge (tokenized, simulated 3DS, failure path)
![Card flow](img/fluxo-pagamento-cartao.svg)

```mermaid
sequenceDiagram
  autonumber
  participant M as Merchant
  participant API
  participant V as Card Vault simulado
  participant PSP as Acquirer simulado
  participant DB as PostgreSQL

  M->>API: POST /charges (Idempotency-Key, method=card, card_token, installments) [HTTPS/JSON]
  API->>DB: INSERT idempotency_keys ON CONFLICT DO NOTHING [SQL]
  API->>V: detokenize for routing [HTTPS, simulado]
  V-->>API: token de roteamento (nunca o PAN) [HTTPS]
  API->>PSP: autoriza + 3DS simulado [HTTPS, simulado]
  alt autorizado
    PSP-->>API: aprovado + authorization_code [HTTPS]
    API->>PSP: captura [HTTPS, simulado]
    PSP-->>API: capturado [HTTPS]
    API->>DB: UPDATE charge=captured + lançamentos no ledger + INSERT outbox [SQL, mesma transação]
    API-->>M: 201 Created { status: captured } [HTTPS/JSON]
  else recusado (saldo/fraude/3DS falhou)
    PSP-->>API: recusado + motivo [HTTPS]
    API->>DB: UPDATE charge=failed + INSERT outbox (evento de falha) [SQL, mesma transação]
    API-->>M: 402 Payment Required { reason } [HTTPS/JSON]
  end
```

### Flow — Webhook delivery failure (retry ladder, DLQ, replay)
The dedicated failure path: see [ADR 0003](../adr/0003-rabbitmq-retry-ladder-ttl-dlx.md) for why this is TTL+DLX rather than the delayed-message plugin.

![Webhook retry/DLQ flow](img/fluxo-webhook-retry-dlq.svg)

```mermaid
sequenceDiagram
  autonumber
  participant D as Outbox Dispatcher
  participant MQ as RabbitMQ (webhooks.dispatch)
  participant M as Merchant endpoint
  participant DLQ as webhooks.dlq
  participant Op as Operator (replay tool)

  D-)MQ: publica evento [AMQP]
  MQ-)D: entrega de webhooks.deliver [AMQP]
  loop até N tentativas (ladder 10s/1m/5m/30m/2h)
    D->>M: POST webhook assinado [HTTPS, HMAC]
    alt falha (timeout ou não-2xx)
      M-->>D: erro / timeout [HTTPS]
      D-)MQ: publica em webhooks.retry.<rung> [AMQP, x-message-ttl]
      MQ-)MQ: TTL expira, DLX reencaminha para webhooks.dispatch [AMQP]
    else sucesso
      M-->>D: 2xx [HTTPS]
    end
  end
  alt tentativas esgotadas (x-death.count = N)
    MQ-)DLQ: roteia para fila terminal [AMQP]
    Op->>DLQ: investiga mensagem [inspeção manual]
    Op-)MQ: republica em webhooks.dispatch [AMQP, replay]
  end
```

### Data model
See [ADR 0002](../adr/0002-postgres-ledger-source-of-truth.md) and [ADR 0004](../adr/0004-idempotency-key-single-transaction.md) for the reasoning behind the ledger and idempotency design. Method-specific details (Pix BR Code, card token/installments) live in `charges.method_details` (jsonb) rather than per-method tables — the domain core doesn't need to know their shape, only the adapter behind the port does.

![Data model](img/dados.svg)

```mermaid
erDiagram
  MERCHANTS {
    uuid id PK
    string name
    timestamptz created_at
  }
  MERCHANT_API_KEYS {
    uuid id PK
    uuid merchant_id FK
    string secret_hash
    string status "active or revoked"
    timestamptz created_at
  }
  ACCOUNTS {
    uuid id PK
    uuid merchant_id FK "null for platform accounts"
    string type "merchant_balance, platform_fee, reserve"
  }
  LEDGER_ENTRIES {
    uuid id PK
    uuid transaction_group_id
    uuid account_id FK
    string direction "debit or credit"
    bigint amount_cents
    string currency
    timestamptz created_at
  }
  CHARGES {
    uuid id PK
    uuid merchant_id FK
    string method "pix or card"
    string status "pending, confirmed, captured, failed, refunded"
    bigint amount_cents
    string currency
    jsonb method_details "BR Code, card token/installments"
    timestamptz created_at
  }
  OUTBOX_EVENTS {
    uuid id PK
    string event_type
    jsonb payload
    string status "pending or published"
    timestamptz created_at
  }
  IDEMPOTENCY_KEYS {
    uuid merchant_id FK
    string idempotency_key
    string request_hash
    string status "in_progress or completed"
    int response_status_code
    jsonb response_body
    timestamptz created_at
  }

  MERCHANTS ||--o{ MERCHANT_API_KEYS : has
  MERCHANTS ||--o{ ACCOUNTS : owns
  MERCHANTS ||--o{ CHARGES : requests
  ACCOUNTS ||--o{ LEDGER_ENTRIES : posts
  CHARGES ||--|| LEDGER_ENTRIES : "same transaction_group_id"
  CHARGES ||--|| OUTBOX_EVENTS : "same DB transaction"
  MERCHANTS ||--o{ IDEMPOTENCY_KEYS : scopes
```

## Open risks

- **Single point of failure**: everything runs on one local stack. Acceptable for a portfolio; mitigate with scheduled `pg_dump` backups and versioned `docker-compose`/Aspire config to rebuild fast.
- **At-least-once webhook delivery**: the merchant can receive the same event twice even without a visible failure — the signed payload must carry a stable event id for the merchant to deduplicate.
- **DLQ as a silent failure signal**: a growing `webhooks.dlq` is lost trust, silently — expose its depth as an OpenTelemetry metric from day one.
- **Connection pool pressure under idempotency contention**: concurrent duplicate requests block on Postgres's unique constraint — tune `lock_timeout`/`statement_timeout` so a retry storm fails fast instead of exhausting the pool.
- **Idempotency key retention**: rows grow unbounded without a TTL/cleanup job — not urgent for the MVP, tracked as technical debt.
- **Free-tier/offering volatility**: the research behind ADR 0006 found conflicting, shrinking terms across every cloud free tier checked in Dec 2026 — this is exactly why deployment stays local-only; revisit only with a genuine budget or a verified stable option.
