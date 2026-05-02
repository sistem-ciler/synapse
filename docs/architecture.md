# Architecture

This document covers the monorepo structure, technology choices, tenant isolation strategy, and key architectural decisions for the Matrix SaaS Platform.

---

## 1. What We're Building

A **multi-tenant, subscription-based Matrix homeserver platform** — analogous to BlackBerry Enterprise Server or Microsoft 365 for communications, but built on open standards (Matrix) with E2EE by default. Each customer (tenant) gets an isolated Matrix homeserver. The SaaS control plane manages provisioning, billing, audit logging, and security policy enforcement across all tenants.

### Core Components

| Layer | Technology | Rationale |
|-------|-----------|----------|
| Matrix homeserver | [Synapse](https://github.com/element-hq/synapse) (Python + Rust) | Most mature, widest client compatibility, active Element HQ maintainers |
| Web client | [Element Web](https://github.com/element-hq/element-web) | Reference Matrix client, white-label capable |
| Admin API | TypeScript / [Fastify](https://fastify.dev/) | Typed, fast, first-class OpenAPI support via `@fastify/swagger` |
| Admin Dashboard | [Next.js](https://nextjs.org/) (App Router) | SSR for audit log perf, React ecosystem |
| Database (Synapse) | PostgreSQL 16 | Required by Synapse for production |
| Database (Platform) | PostgreSQL 16 | Same cluster in dev; separate RDS instance in prod |
| Cache / pub-sub | Redis 7 | Required by Synapse workers; platform uses it for sessions |
| Container orchestration | Kubernetes (k8s) + Kustomize | Production; Kustomize avoids Helm complexity for this use case |
| CI/CD | GitHub Actions | Proximity to source; no extra CI service to operate |

---

## 2. Monorepo Directory Structure

```
matrix-saas-platform/           ← root (fork of element-hq/synapse)
│
├── platform/                   ← SaaS control plane (ALL new code lives here)
│   ├── admin-api/              ← Phase 2: TypeScript REST API
│   │   ├── src/
│   │   │   ├── tenants/        ← tenant CRUD, provisioning lifecycle
│   │   │   ├── users/          ← wraps Synapse Admin API; per-tenant user mgmt
│   │   │   ├── audit/          ← immutable audit log (append-only PG table)
│   │   │   ├── keys/           ← service-account key rotation scheduler
│   │   │   ├── allowlist/      ← per-tenant federation allowlist/denylist
│   │   │   ├── billing/        ← Stripe webhook handler, seat counting
│   │   │   └── auth/           ← platform auth: JWT (ops) + API keys (tenants)
│   │   ├── openapi/            ← generated OpenAPI spec (committed)
│   │   ├── package.json
│   │   ├── tsconfig.json
│   │   └── Dockerfile
│   │
│   ├── admin-dashboard/        ← Phase 3: Next.js admin UI
│   │   ├── src/
│   │   │   ├── app/
│   │   │   │   ├── tenants/    ← tenant list, create/suspend/delete
│   │   │   │   ├── users/      ← per-tenant user management page
│   │   │   │   └── audit-log/  ← searchable, filterable audit log page
│   │   │   └── components/
│   │   ├── package.json
│   │   └── tsconfig.json
│   │
│   └── provisioner/            ← Phase 4: tenant lifecycle orchestration
│       └── src/
│           ├── create.ts       ← spin up new Synapse instance (k8s Job)
│           ├── suspend.ts      ← disable registration, revoke tokens
│           └── destroy.ts      ← GDPR erasure + crypto-shredding workflow
│
├── deploy/
│   └── k8s/                   ← Phase 5: Kubernetes manifests
│       ├── base/               ← Kustomize base
│       │   ├── synapse/
│       │   ├── postgres/
│       │   ├── redis/
│       │   └── admin-api/
│       └── overlays/
│           ├── development/
│           └── production/
│
├── config/                    ← local dev configs (gitignored runtime files)
│   ├── synapse/
│   │   ├── homeserver.yaml.template
│   │   └── log.config.yaml
│   └── element/
│       └── config.json
│
├── docs/
│   ├── architecture.md        ← this file
│   ├── deployment.md          ← Phase 5
│   ├── security/
│   │   ├── threat-model.md    ← Phase 2: STRIDE analysis
│   │   └── incident-response.md  ← Phase 2: runbook
│   └── compliance/
│       ├── gdpr.md            ← Phase 2
│       ├── hipaa.md           ← Phase 2
│       └── soc2.md            ← Phase 2
│
├── scripts/
│   ├── setup-dev.sh           ← one-time local dev bootstrap
│   └── postgres-init.sh       ← creates synapse + platform_admin databases
│
├── .github/
│   └── workflows/
│       └── ci.yml             ← Phase 5: lint, typecheck, unit, integration
│
├── docker-compose.yml         ← local dev (Phase 1)
├── .env.example
└── README.md
```

---

## 3. Tenant Isolation Strategy

### Decision: One Synapse Instance Per Tenant

Synapse has **no native multi-tenancy support**. The two viable approaches are:

| Approach | Pros | Cons |
|----------|------|------|
| **Separate Synapse per tenant** | Complete data isolation; independent upgrades; clear blast radius | Higher infra cost; more operational overhead |
| Shared Synapse (single instance) | Lower cost; simpler operations | No native isolation; shared DB means single mis-configured admin can access all tenants; customisation is per-instance not per-tenant |

**We choose one instance per tenant.** Rationale:
- HIPAA BAA and SOC 2 Type II auditors expect hard data isolation boundaries — shared-instance isolation is too hard to prove.
- The Synapse signing key rotation issue (see §6 below) is much easier to manage per-instance.
- At scale, dedicated instances also allows per-tenant resource limits and QoS.

For local dev, the `docker-compose.yml` runs a single Synapse instance representing a single tenant. The `platform/provisioner` (Phase 4) will automate creating/destroying instances via Kubernetes Jobs.

### Subscription Tiers

| Tier | Infra model |
|------|------------|
| Starter | Shared PostgreSQL cluster, shared Redis, dedicated Synapse Pod |
| Business | Dedicated PostgreSQL schema + Redis DB, dedicated Synapse Workers set |
| Enterprise | Dedicated PostgreSQL instance, dedicated Redis, dedicated node pool |

---

## 4. Key Architecture Decisions

### 4.1 Synapse Workers
Synapse is single-threaded Python (GIL-bound). For production loads, horizontal scaling uses [Synapse Workers](https://element-hq.github.io/synapse/latest/workers.html): separate processes for media, federation inbound, federation outbound, event persister, and sync. Workers communicate via Redis pub/sub replication streams. **Phase 1 does not run workers** — the monolith is sufficient for dev and small tenants.

### 4.2 Federation by Default = Closed
New tenants have federation disabled. Ops enables it on request and configures a per-tenant `federation_domain_whitelist`. This is the safest default for enterprise customers with data residency requirements.

### 4.3 Signing Key Rotation Risk
There is a [known Synapse issue](https://github.com/element-hq/synapse/issues/11373) where rotating a server signing key can cause the server to be unable to rejoin rooms without manual DB intervention. The platform key rotation service (Phase 4) will:
1. Add the new key alongside the old key (`old_signing_keys` in homeserver.yaml) with an expiry timestamp.
2. Wait for the key server TTL to expire before removing the old key.
3. Alert ops if any rooms show rejoin failures after rotation.

### 4.4 GDPR Erasure (Crypto-Shredding)
For E2EE rooms, true deletion is impossible — federated servers may retain ciphertext. Our GDPR erasure workflow:
1. Call Synapse Admin API to mark user as GDPR-erased (redacts all events from new room members).
2. Delete local media uploads via Admin API.
3. Rotate the per-tenant encryption key in AWS KMS / HashiCorp Vault (crypto-shredding renders historical backups unintelligible).
4. Write an erasure record to the audit log for data subject access request (DSAR) responses.

### 4.5 TypeScript Everywhere (Where Possible)
All new platform code is TypeScript (admin-api, admin-dashboard, provisioner). The Synapse homeserver itself remains Python — we do not fork the core. Python changes are limited to upstream patches and Synapse modules (e.g. custom auth providers).

### 4.6 No Client-Side Analytics by Default
Element Web is configured with `"piwik": false` and `"posthog": null`. Telemetry is opt-in only and must be explicitly configured per tenant. The `admin-api` will expose a tenant setting to enable/disable analytics.

---

## 5. Data Flow Diagram (Local Dev)

```
Browser
  │
  ├──[HTTP:8080]──► Element Web (static files served by nginx in Docker)
  │                    │
  │                    └──[HTTP:8008]──► Synapse homeserver
  │                                          │
  │                                          ├──► PostgreSQL:5432 (synapse DB)
  │                                          └──► Redis:6379 (cache + pub/sub)
  │
  └──[HTTP:3000]──► Admin API (Phase 2)
                        │
                        ├──► PostgreSQL:5432 (platform_admin DB)
                        └──[HTTP:8008]──► Synapse Admin API
```

---

## 6. What's Not Here Yet

- Kubernetes manifests (`deploy/k8s/`) — Phase 5
- CI/CD pipeline (`.github/workflows/ci.yml`) — Phase 5
- Threat model (`docs/security/threat-model.md`) — Phase 2
- Compliance docs — Phase 2
- Billing integration — Phase 6
