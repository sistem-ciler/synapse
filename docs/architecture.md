# Architecture

This document covers the monorepo structure, technology decisions, tenant isolation strategy,
and key design choices for the Matrix SaaS Platform.

---

## 1. What We're Building

A **multi-tenant, subscription-based Matrix homeserver platform** — comparable to BlackBerry
Enterprise Server or Microsoft 365 for communications, but built on open standards (Matrix
protocol), licensed AGPL-3.0, and operated by autonomous AI agents.

Each customer (**tenant**) gets a fully isolated Matrix homeserver with their own Matrix server
identity (e.g. `company.platform.com`). The **Control Plane** manages provisioning, billing,
audit logging, and security policy enforcement across all tenants automatically.

The platform runs on a Hetzner VPS (`SRV-HTZNR-EU-SWS`). Phase 1 uses Docker Compose on a
single node. Phase 5 adds Kubernetes for multi-node scaling.

---

## 2. Core Technology Stack

| Layer | Technology | Rationale |
|-------|-----------|----------|
| Matrix homeserver | Synapse (Python + Rust) | Most mature, widest client compatibility, active Element HQ maintainership |
| Web client | Element Web | Reference Matrix client, white-label capable |
| Reverse proxy / TLS | Caddy 2 | Automatic Let's Encrypt TLS; zero config on Hetzner |
| Control Plane API | TypeScript / Fastify | Typed, first-class OpenAPI support, active maintainership |
| Admin Dashboard | Next.js (App Router) | SSR for audit log performance; React ecosystem |
| Database (Synapse) | PostgreSQL 16 | Required by Synapse for production |
| Database (Platform) | PostgreSQL 16 | Same cluster in dev; separate instance in prod |
| Cache / pub-sub | Redis 7 | Required by Synapse workers; platform uses it for sessions |
| Container orchestration | Docker Compose (Phase 1) → Kubernetes + Kustomize (Phase 5) | Kustomize avoids Helm complexity |
| CI/CD | GitHub Actions | No extra CI service to operate |
| Billing | Stripe | Proven, GDPR-compliant, has SCA/3DS support |

All new platform code is **TypeScript** (Control Plane API, Admin Dashboard, tenant provisioner).
The Synapse homeserver remains Python — we do not fork the core.

---

## 3. Monorepo Directory Structure

```
system-ciler/synapse/                   ← root (fork of element-hq/synapse)
│
├── platform/                           ← ALL new SaaS platform code lives here
│   ├── control-plane-api/              ← Phase 2: TypeScript/Fastify REST API
│   │   ├── src/
│   │   │   ├── tenants/                ← tenant CRUD, subscription lifecycle
│   │   │   ├── users/                  ← wraps Synapse Admin API per-tenant
│   │   │   ├── audit/                  ← append-only audit log (PG table)
│   │   │   ├── keys/                   ← signing-key rotation scheduler
│   │   │   ├── allowlist/              ← per-tenant federation allow/denylist
│   │   │   └── billing/               ← Stripe webhook handler, seat counting
│   │   ├── openapi/                    ← generated OpenAPI spec (committed)
│   │   ├── package.json
│   │   └── tsconfig.json
│   │
│   ├── admin-dashboard/                ← Phase 3: Next.js admin UI
│   │   └── src/app/
│   │       ├── tenants/                ← tenant list, create/suspend/delete
│   │       ├── users/                  ← per-tenant user management
│   │       └── audit-log/             ← searchable audit log
│   │
│   └── provisioner/                   ← Phase 4: tenant lifecycle orchestration
│       └── src/
│           ├── create.ts               ← spin up new Synapse instance
│           ├── suspend.ts              ← freeze account on trial expiry
│           └── destroy.ts             ← GDPR erasure + crypto-shredding
│
├── deploy/
│   └── k8s/                           ← Phase 5: Kubernetes manifests
│       ├── base/                       ← Kustomize base
│       └── overlays/
│           ├── development/
│           └── production/             ← Hetzner Cloud CCM + CSI driver
│
├── config/                            ← local dev configuration (checked in)
│   ├── synapse/
│   │   ├── homeserver.yaml            ← Synapse config (uses !env_var for secrets)
│   │   └── log.config.yaml
│   ├── caddy/
│   │   └── Caddyfile
│   ├── postgres/
│   │   └── init.sh                   ← creates platform DB on first PG start
│   └── element/
│       └── config.json
│
├── docs/
│   ├── architecture.md               ← this file
│   ├── deployment.md                 ← Phase 5
│   ├── security/
│   │   ├── threat-model.md           ← Phase 2: STRIDE analysis
│   │   └── incident-response.md      ← Phase 2: runbook
│   └── compliance/
│       ├── gdpr.md                   ← Phase 2
│       ├── hipaa.md                  ← Phase 2
│       ├── soc2.md                   ← Phase 2
│       └── dora.md                   ← Phase 2
│
├── scripts/
│   ├── setup-dev.sh                  ← one-command first-run bootstrap
│   └── create-admin.sh               ← HMAC admin user creation
│
├── .github/
│   └── workflows/
│       └── ci.yml                    ← Phase 5: lint, typecheck, unit, integration
│
├── docker-compose.yml                ← Phase 1 local dev + Hetzner single-node
├── .env.example
└── README.md
```

---

## 4. Tenant Isolation Strategy

### Decision: One Synapse Instance Per Tenant

Synapse has **no native multi-tenancy**. The two viable approaches are:

| Approach | Pros | Cons |
|----------|------|------|
| **Separate Synapse per tenant** (chosen) | Complete data isolation; independent upgrades; hard blast-radius boundary | Higher infra cost; more operational complexity |
| Shared Synapse | Lower cost; simpler operations | No native data isolation; HIPAA/SOC 2 auditors require hard boundaries |

**We choose one Synapse instance per tenant.** Rationale:
- HIPAA BAA and SOC 2 Type II require demonstrable data isolation boundaries.
- Per-tenant instances allow independent upgrade cadences and resource limits.
- The signing-key rotation problem (§6) is much simpler to manage per-instance.

For local dev, `docker-compose.yml` runs a single Synapse instance (one exemplar tenant).
The Phase 4 provisioner automates creating and destroying instances.

### Subscription Tier Infrastructure Mapping

| Tier | Synapse | PostgreSQL | Redis |
|------|---------|-----------|-------|
| **Start** | Dedicated pod, shared node | Shared cluster, own database | Shared, own DB index |
| **Pro** | Dedicated pod, shared node | Shared cluster, own schema | Shared, own DB index |
| **Enterprise** | Dedicated pod, dedicated node pool | Dedicated PG instance | Dedicated Redis |

### Trial Expiry (Start Tier)

At T+3 days the provisioner:
1. Disables all new message sending (Synapse rate-limit to 0).
2. Marks tenant as `frozen` in the platform DB.
3. Sends reminder emails (day 0, day 3, day 7 of grace period).
4. At T+10 days (grace period end): destroys the instance and triggers GDPR erasure.

Upgrading to Pro before T+10 immediately lifts the freeze.

---

## 5. Key Architecture Decisions

### 5.1 Caddy on Hetzner
Caddy is the reverse proxy on the Hetzner VPS. It handles:
- TLS termination with automatic Let's Encrypt certificates (no Certbot, no cron)
- Matrix well-known delegation (`/.well-known/matrix/server` and `/client`)
- OWASP security headers
- Routing `/_matrix/*` and `/_synapse/*` to the correct tenant's Synapse instance

In Phase 1 there is one Synapse instance. In Phase 4+ Caddy routes by hostname
(`tenant-a.platform.com` → Synapse-A, `tenant-b.platform.com` → Synapse-B).

### 5.2 Synapse Workers
Synapse is single-threaded (GIL-bound). Production Pro/Enterprise tenants use
[Synapse Workers](https://element-hq.github.io/synapse/latest/workers.html):
separate processes for media, federation inbound/outbound, event persister, and sync,
communicating via Redis pub/sub. Phase 1 runs the monolith (sufficient for dev and
Start-tier tenants).

### 5.3 Federation Policy
New tenants have federation **disabled** by default (`federation_domain_allowlist: []`).
The Control Plane exposes a per-tenant toggle. Enterprise tenants can configure a
full `federation_domain_allowlist` or `federation_domain_denylist`.

### 5.4 Signing Key Rotation
There is a [known Synapse issue](https://github.com/element-hq/synapse/issues/11373)
where naive key rotation breaks existing rooms. The Phase 4 key rotation service:
1. Adds the new key alongside the old one (`old_signing_keys` in homeserver.yaml).
2. Sets an `expired_ts` on the old key.
3. Waits for the key-server TTL before removing the old key reference.
4. Alerts ops if any rooms show rejoin failures after rotation.

### 5.5 GDPR Erasure (Crypto-Shredding)
True deletion is impossible in federated E2EE rooms — other servers retain ciphertext.
Our workflow:
1. Call Synapse Admin API to mark user as GDPR-erased (redacts events from new members).
2. Delete local media via Admin API.
3. Rotate the per-tenant encryption key in Vault / KMS (crypto-shredding renders
   all backups unintelligible without a corresponding key change).
4. Write an erasure record to the audit log for DSAR responses.

### 5.6 No Client-Side Analytics by Default
Element Web is configured with `"piwik": false` and `"posthog": null`.
Telemetry is opt-in only, configurable per tenant via the Control Plane.

---

## 6. Data Flow (Phase 1 Local Dev)

```
Browser
  │
  ├─[HTTP :8080]──► Element Web (nginx in Docker)
  │                      │
  │              config.json points to Caddy:80
  │
  └─[HTTP :80]───► Caddy
                      │
                      ├─ /_matrix/*  ──► Synapse:8008
                      ├─ /_synapse/* ──► Synapse:8008
                      └─ /.well-known/matrix/* (inline response)

Synapse:8008
  ├──► PostgreSQL:5432  (synapse DB)
  └──► Redis:6379        (cache + pub-sub)

[Phase 2] Caddy /api/* ──► Control Plane API:3000
                               ├──► PostgreSQL:5432 (platform DB)
                               └──► Synapse:8008 (Admin API)
```
