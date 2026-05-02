# Synapse Admin Platform

A secure, multi-tenant administration layer for [Matrix Synapse](https://github.com/element-hq/synapse) homeservers. Built to be compliance-ready from day one (GDPR, HIPAA, SOC 2 Type II, DORA) and licensed under [AGPL-3.0](LICENSE).

> **Status: Phase 1 — Local dev stack only.**
> The admin API backend and web dashboard are under active development (Phase 2).
> See [Roadmap](#roadmap) for what is coming next.

---

## Understanding the Foundation

Before running anything, here is a brief summary of the Matrix primitives this platform sits on top of.

### Federation

Matrix is a decentralised protocol. Each homeserver has a unique `server_name` (e.g. `matrix.example.com`). Servers communicate over the **Server-Server (Federation) API**. Rooms are shared across federated servers: when Alice on `server-a.com` joins a room hosted on `server-b.com`, both servers store a copy of the room's event DAG.

Synapse controls federation via:
- `federation_domain_allowlist` — restrict which remote servers can federate.
- Per-room federation settings via the Admin API (`PUT /_synapse/admin/v1/rooms/<room_id>`).
- The `.well-known/matrix/server` delegation record, which tells other servers where your federation port is.

This platform adds **per-tenant** federation allowlists and denylists managed through the admin dashboard.

### End-to-End Encryption (E2EE)

E2EE in Matrix is entirely **client-side**. The Synapse server only ever stores opaque ciphertext — it has no access to message content in encrypted rooms. The cryptographic primitives are:

- **Olm** — Double Ratchet-based session protocol (1:1 messages).
- **Megolm** — Shared group session protocol (room messages). Each sender holds a ratchet; other devices decrypt with shared session keys.
- **Key Backup** — Encrypted key backup stored server-side, protected by a recovery key held only by the user.

The admin platform cannot and does not attempt to decrypt E2EE messages. Audit logging covers metadata (who joined/left, when, from which IP) not content.

### Synapse Admin API

Synapse exposes a rich Admin API at `/_synapse/admin/v1/` and `/_synapse/admin/v2/`. It requires an admin user's access token. Key endpoints used by this platform:

| Capability | Endpoint |
|---|---|
| List / create / deactivate users | `GET/PUT /_synapse/admin/v2/users` |
| Shadow-ban a user | `POST /_synapse/admin/v1/users/<id>/shadow_ban` |
| List / delete rooms | `GET/DELETE /_synapse/admin/v1/rooms` |
| Per-room federation | `PUT /_synapse/admin/v1/rooms/<id>` |
| Purge message history | `POST /_synapse/admin/v1/purge_history` |
| User media quota | `POST /_synapse/admin/v1/users/<id>/media` |
| Server statistics | `GET /_synapse/admin/v1/server_version` |

Full reference: https://element-hq.github.io/synapse/latest/usage/administration/admin_api/

---

## Proposed Monorepo Structure

```
synapse/                            ← This repo (Synapse source + admin overlay)
│
├── admin/                          ← Admin platform TypeScript monorepo
│   ├── apps/
│   │   ├── api/                    ← Fastify backend + OpenAPI spec (Phase 2)
│   │   └── web/                    ← Next.js admin dashboard (Phase 2)
│   └── packages/
│       ├── types/                  ← Shared TypeScript types (Phase 2)
│       └── audit/                  ← Audit log client library (Phase 2)
│
├── config/                         ← Runtime configuration (gitignored secrets)
│   ├── caddy/Caddyfile             ← Reverse proxy rules
│   ├── postgres/init.sql           ← DB bootstrap
│   └── synapse/
│       ├── homeserver.yaml         ← Synapse config (local dev)
│       └── log.config.yaml         ← Structured JSON logging
│
├── deploy/
│   └── k8s/                        ← Kubernetes manifests (Phase 3)
│       ├── namespace.yaml
│       ├── synapse/
│       ├── admin-api/
│       ├── admin-web/
│       └── monitoring/
│
├── docs/
│   └── admin-platform/
│       ├── architecture.md         ← System design + data flows (Phase 2)
│       ├── deployment.md           ← Production deployment guide (Phase 3)
│       ├── security/
│       │   ├── threat-model.md     ← STRIDE analysis (Phase 2)
│       │   └── incident-response.md ← Runbook (Phase 2)
│       └── compliance/
│           ├── gdpr.md             ← Data subject rights implementation
│           ├── hipaa.md            ← BAA-ready configuration guide
│           ├── soc2.md             ← Audit trail completeness
│           └── dora.md             ← Financial services resilience
│
├── scripts/
│   ├── setup-dev.sh               ← ✅ First-time local dev setup
│   └── create-admin.sh            ← ✅ Provision first admin user
│
├── .github/workflows/             ← CI/CD (Phase 2)
│
├── .env.example                   ← ✅ Environment variable template
├── docker-compose.yml             ← ✅ Local dev stack
└── README.md                      ← ✅ This file
```

Items marked ✅ are delivered in Phase 1. Everything else is upcoming.

---

## Prerequisites

| Tool | Minimum version | Check |
|---|---|---|
| Docker Engine | 24.x | `docker version` |
| Docker Compose plugin | 2.20 | `docker compose version` |
| openssl | any recent | `openssl version` |
| curl + jq | any recent | `curl --version && jq --version` |

No other local tooling is required for Phase 1. The TypeScript build environment (Node.js, pnpm) will be added in Phase 2.

---

## Quick Start

### Step 1 — First-time setup

Generates all cryptographic secrets and the Synapse signing key. Safe to re-run.

```bash
./scripts/setup-dev.sh
```

What it does:
1. Copies `.env.example` → `.env` and generates random secrets with `openssl rand`.
2. Patches `config/postgres/init.sql` with the admin DB password.
3. Runs `docker run ghcr.io/element-hq/synapse:latest generate` to create `config/synapse/localhost.signing.key`. The auto-generated `homeserver.yaml` is discarded; we use our own.

> **Security note**: `config/synapse/localhost.signing.key` is a long-term identity key for your homeserver. Back it up. If you lose it and run a federated server, other homeservers will reject your events permanently.

### Step 2 — Start the stack

```bash
docker compose up -d
```

Services started:

| Service | Role | Internal address |
|---|---|---|
| `postgres` | PostgreSQL 16 (two databases) | `postgres:5432` |
| `redis` | Redis 7 (worker pub/sub, caching) | `redis:6379` |
| `synapse` | Matrix homeserver | `synapse:8008` |
| `caddy` | TLS termination + reverse proxy | `:80` / `:443` |

### Step 3 — Verify health

```bash
# All four containers should show "healthy" or "running"
docker compose ps

# Synapse health endpoint (via Caddy)
curl http://localhost/_synapse/health
# → {"status": "OK"}

# Federation well-known record
curl http://localhost/.well-known/matrix/server
# → {"m.server":"localhost:443"}
```

### Step 4 — Create your first admin user

```bash
./scripts/create-admin.sh @admin:localhost "your-strong-password"
```

This uses the `REGISTRATION_SHARED_SECRET` HMAC protocol to create a server admin account without needing an existing access token. The script prints the access token — store it securely. You will need it to call the Admin API directly until the admin dashboard is ready.

### Verify with a Matrix client

Point any Matrix client (Element Web, Cinny, FluffyChat) at:

```
Homeserver URL: http://localhost
```

Log in as `@admin:localhost` with the password you set above.

---

## Environment Variables

All runtime secrets live in `.env` (gitignored). The template is `.env.example`.

| Variable | Required | Description |
|---|---|---|
| `SYNAPSE_SERVER_NAME` | Yes | Matrix server name. Default: `localhost`. Cannot change after first run. |
| `POSTGRES_PASSWORD` | Yes | Synapse database password. Auto-generated by setup script. |
| `ADMIN_DB_PASSWORD` | Yes | Admin platform database password. Auto-generated. |
| `REDIS_PASSWORD` | Yes | Redis auth password. Auto-generated. |
| `REGISTRATION_SHARED_SECRET` | Yes | HMAC secret for admin user bootstrap. Auto-generated. |
| `MACAROON_SECRET_KEY` | Yes | Synapse token signing key. Auto-generated. |
| `FORM_SECRET` | Yes | CSRF protection. Auto-generated. |
| `ADMIN_API_JWT_SECRET` | Phase 2 | JWT signing secret for admin dashboard sessions. |
| `CADDY_HOST` | No | Hostname Caddy serves. Default: `localhost`. Set to FQDN for production TLS. |
| `PUBLIC_BASE_URL` | Phase 2 | Public URL for the admin dashboard. |

---

## Logs

```bash
# All services
docker compose logs -f

# Synapse only
docker compose logs -f synapse

# Structured JSON — pipe through jq
docker compose logs -f synapse | jq -R 'fromjson? // .'
```

---

## Stopping and resetting

```bash
# Stop without deleting data
docker compose down

# Stop and wipe all volumes (destroys all Matrix data — local dev only)
docker compose down -v
```

---

## Architecture Decisions (Phase 1)

### Why PostgreSQL, not SQLite?

SQLite is supported by Synapse but is explicitly not recommended for production. Starting with PostgreSQL from day one means zero data migration cost when you move to production. The two-database layout (one for Synapse, one for the admin platform) gives us a clean separation of concerns and lets each service be scaled or migrated independently.

### Why Redis?

Synapse's worker mode (which you will want for any production deployment) requires Redis for inter-process pub/sub. Starting Redis now means enabling workers is a config-only change, not an infrastructure change.

### Why Caddy instead of nginx?

Caddy issues and renews Let's Encrypt TLS certificates automatically when `CADDY_HOST` is set to a real FQDN — no certbot cron job, no manual renewal. For local dev it serves plain HTTP with zero config. The same `Caddyfile` works in both environments, which removes an entire class of "works locally, broken in prod" bugs.

### Why keep Synapse as the source repo root?

The admin platform is an overlay: it adds services and tooling alongside Synapse without forking it. Keeping everything in one repo makes it easy to pin to a specific Synapse version, cherry-pick upstream fixes, and run integration tests against the actual homeserver binary.

---

## Roadmap

### Phase 1 (current) — Local dev stack ✅
- `docker-compose.yml` for the full local stack (Synapse, PostgreSQL, Redis, Caddy)
- Synapse configuration template with per-environment env var injection
- First-run setup script with auto-generated secrets
- Admin user bootstrap script

### Phase 2 — Admin backend + dashboard
- TypeScript/Fastify admin API with full OpenAPI 3.1 spec
- Next.js admin dashboard: user management + audit log pages working end-to-end
- JWT-based session management with refresh tokens
- Per-tenant federation allowlist/denylist via the Synapse Admin API
- Structured audit log (immutable, append-only, PostgreSQL)
- GitHub Actions CI: lint, typecheck, unit tests, integration tests

### Phase 3 — Production hardening + Kubernetes
- Kubernetes manifests (`deploy/k8s/`) for all services
- Service account key rotation (automated, zero-downtime)
- Prometheus + Grafana dashboards
- Threat model (STRIDE) in `docs/admin-platform/security/threat-model.md`
- Incident response runbook in `docs/admin-platform/security/incident-response.md`
- Compliance documentation: GDPR, HIPAA, SOC 2 Type II, DORA

### Phase 4 — Compliance + commercial features
- GDPR data subject access request (DSAR) workflow
- Right-to-erasure with crypto-shredding
- SOC 2 audit trail export
- HIPAA BAA-ready deployment guide
- Commercial feature boundary (proprietary, not AGPL)

---

## Contributing

Core admin platform code is licensed under **AGPL-3.0** (same as Synapse). Commercial features will be maintained in a separate, proprietary repository. See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines — to be written in Phase 2.

## Security Issues

Do not open a public GitHub issue for security vulnerabilities. Email `security@[your-domain]` with a description and reproduction steps. We aim to respond within 72 hours. See `docs/admin-platform/security/incident-response.md` (Phase 3) for the full disclosure policy.
