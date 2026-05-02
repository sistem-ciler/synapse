# Matrix SaaS Platform

A production-grade, multi-tenant communication platform built on [Matrix](https://matrix.org/) / [Synapse](https://github.com/element-hq/synapse) and [Element Web](https://github.com/element-hq/element-web), delivered as a subscription SaaS product.

This repository is a fork of upstream Synapse with a `platform/` directory layer added on top. The upstream Python/Rust homeserver code is untouched; all SaaS-specific code lives in `platform/`, `deploy/`, `docs/`, and `config/`.

> **License:** Core platform code is AGPL-3.0 (mirroring Matrix's licensing). Commercial features (billing, white-label, dedicated-instance provisioning) are proprietary. See `LICENSE-AGPL-3.0` and `LICENSE-COMMERCIAL`.

---

## Prerequisites

| Tool | Minimum version | Notes |
|------|----------------|-------|
| Docker | 24.x | `docker --version` |
| Docker Compose v2 | 2.20.x | bundled with Docker Desktop |
| `openssl` | any | for signing-key generation |
| `curl` | any | used in healthchecks |

> **macOS / Linux only.** Windows users should use WSL 2 with Docker Desktop.

---

## Quick Start (Local Dev)

```bash
# 1. Clone
git clone https://github.com/sistem-ciler/synapse.git matrix-saas-platform
cd matrix-saas-platform
git checkout claude/matrix-saas-platform-5tv4F

# 2. One-time setup (generates signing key, copies .env, pulls images)
./scripts/setup-dev.sh

# 3. Review secrets in .env  (the defaults are safe for local dev only)
$EDITOR .env

# 4. Start the stack
docker-compose up -d

# 5. Wait for Synapse to be healthy (~30-60 s on first boot while it runs DB migrations)
docker-compose ps          # all services should show "healthy"
docker-compose logs -f synapse   # watch for "Synapse now listening on ..."

# 6. Create your first admin user
docker-compose exec synapse \
  register_new_matrix_user \
  -c /data/homeserver.yaml \
  -u admin \
  -p changeme123 \
  --admin \
  http://localhost:8008
```

### Service URLs

| Service | URL | Notes |
|---------|-----|-------|
| Element Web (client) | http://localhost:8080 | Log in with the admin user you just created |
| Synapse Client API | http://localhost:8008 | Direct homeserver API |
| Synapse Admin API | http://localhost:8008/_synapse/admin/v1/ | Requires admin access token |
| PostgreSQL | localhost:5432 | User: `matrix`, DB: `synapse` or `platform_admin` |
| Redis | localhost:6379 | No auth in dev |

### Getting an Admin Access Token

```bash
# Exchange credentials for a token (use this in Authorization: Bearer <token> headers)
curl -s -X POST http://localhost:8008/_matrix/client/v3/login \
  -H 'Content-Type: application/json' \
  -d '{"type":"m.login.password","user":"admin","password":"changeme123"}' \
  | jq .access_token
```

---

## Configuration

### Environment Variables

All required variables are documented in [`.env.example`](.env.example). Copy it to `.env` before starting:

```bash
cp .env.example .env
```

Variables marked `# REQUIRED IN PRODUCTION` **must** be replaced with strong random values before any non-local deployment.

### Synapse Config

`config/synapse/homeserver.yaml` is the active Synapse configuration. It is generated from `config/synapse/homeserver.yaml.template` by `setup-dev.sh` and is gitignored so per-developer overrides don't pollute the repo.

The signing key at `config/synapse/homeserver.signing.key` is also gitignored. **Never commit signing keys.**

---

## Stopping and Resetting

```bash
# Stop without destroying data
docker-compose down

# Full reset (destroys all volumes — loses all messages and users)
docker-compose down -v
rm -f config/synapse/homeserver.yaml config/synapse/homeserver.signing.key .env
./scripts/setup-dev.sh    # re-run setup from scratch
```

---

## Architecture

See [`docs/architecture.md`](docs/architecture.md) for the full monorepo structure, technology decisions, and tenant isolation strategy.

---

## Phase Roadmap

| Phase | Scope | Status |
|-------|-------|--------|
| **1** | Local dev stack (this PR) — Synapse + PG + Redis + Element Web, README, architecture doc | ✅ Complete |
| **2** | Admin API (TypeScript/Fastify), OpenAPI spec, Synapse Admin API proxy, audit log, STRIDE threat model | Pending review |
| **3** | Admin Dashboard (Next.js) — user management and audit log pages end-to-end | Pending Phase 2 |
| **4** | Tenant provisioner, automated key rotation, allowlist/denylist per tenant | Pending Phase 3 |
| **5** | Kubernetes manifests, CI/CD (GitHub Actions), compliance docs (GDPR, HIPAA, SOC 2) | Pending Phase 4 |
| **6** | Billing integration, white-label, DORA controls | Pending Phase 5 |

---

## Upstream Synapse

This repo is a fork of [element-hq/synapse](https://github.com/element-hq/synapse). The upstream Python homeserver documentation lives in `docs/` (upstream) and the original README is preserved as `README.rst`. Upstream changes are merged into the `develop` branch and cherry-picked to platform branches as needed.

---

## Contributing

Before raising a PR:
1. `./scripts/setup-dev.sh && docker-compose up -d` — confirm the stack starts cleanly.
2. TypeScript: `cd platform/<service> && npm run lint && npm run typecheck`.
3. Python (Synapse changes only): `tox -e linting`.

See `CONTRIBUTING.md` for the upstream Synapse contribution guide.
