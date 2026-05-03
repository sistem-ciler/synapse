# Matrix SaaS Platform

> Autonomous-AI-operated, over-the-air-manageable, secure private communication — delivered as a subscription SaaS.

## Vision

This platform is the **secure communication backbone** of a Jarvis-like autonomous AI system. The goal is to give every organisation a fully isolated, end-to-end-encrypted Matrix homeserver — provisioned, monitored, updated, and managed automatically by AI agents — without requiring any internal IT expertise.

The commercial model is equivalent to **BlackBerry Enterprise Server** or **Microsoft 365 for communications**, but built on open standards (the Matrix protocol), licensed under AGPL-3.0, and operated by autonomous agents instead of a DevOps team.

### System Components

| Component | Repository | Role |
|-----------|-----------|------|
| **Matrix SaaS** (this repo) | `sistem-ciler/synapse` | Per-tenant Matrix homeserver |
| **AutoAgent** | `sistem-ciler/autoagent` | AI autopilot agents (Jarvis brain) |
| **CUA** | `sistem-ciler/cua` | Computer-use agents, CCTV-as-a-service |
| **Trend Radar** | `sistem-ciler/trend-radar` | Intelligence & data gathering |
| **X-Studio** | `sistem-ciler/x-studio` | Growth operator tools & playbooks |
| **PureOS-CPC** | `sistem-ciler/pureos-cpc` | One-time-code secure communication |

All components run on a Hetzner VPS (EU, `SRV-HTZNR-EU-SWS`). Phase 1 uses Docker Compose. Kubernetes manifests are added in Phase 5.

---

## Subscription Tiers

| Tier | Price | Max Users | Storage | Trial |
|------|-------|-----------|---------|-------|
| **Start** | Free | 25 | 5 GB media | 3 days, then payment required |
| **Pro** | Contact us | 500 | 100 GB media | — |
| **Enterprise** | Custom | Unlimited | Custom (S3) | — |

### Start (Free Trial)
- 3-day free trial — no credit card required at signup
- 1 isolated Synapse instance, dedicated to your organisation
- Federation **disabled** by default
- E2EE available, not enforced
- Community support
- After 3 days: account **frozen** (no new messages). Data retained for 7-day grace period. Upgrade to Pro to resume immediately.

### Pro
- Dedicated Synapse instance (own Matrix server identity, e.g. `yourcompany.platform.com`)
- Federation available (opt-in, configurable allowlist/denylist)
- E2EE enforcement configurable per room or tenant-wide
- Automated signing-key rotation
- 100 GB media storage
- Email support, 48-hour SLA
- Shared PostgreSQL cluster (isolated schema)

### Enterprise
- Everything in Pro, plus:
- Dedicated PostgreSQL instance + dedicated Redis
- HIPAA Business Associate Agreement (BAA)
- SOC 2 Type II audit trail
- GDPR: data subject access requests + crypto-shredding erasure workflow
- EU DORA controls for financial-services tenants
- White-label / custom domain
- Over-the-Air (OTA) managed updates via AutoAgent
- UEM/MDM device policy enforcement
- Dedicated onboarding + support, 4-hour SLA

---

## Prerequisites

| Tool | Minimum version | Check |
|------|----------------|-------|
| Docker | 24.x | `docker --version` |
| Docker Compose plugin | 2.20.x | `docker compose version` |
| `openssl` | any | `openssl version` |
| `curl` | any | `curl --version` |
| `jq` | any | `jq --version` |

> **Linux / macOS only.** Windows users should use WSL 2 with Docker Desktop.

---

## Quick Start (Local Dev)

```bash
# 1. Clone and switch to the platform branch
git clone https://github.com/sistem-ciler/synapse.git matrix-saas-platform
cd matrix-saas-platform
git checkout claude/ai-bot-saas-design-92j4g

# 2. First-time setup (generates secrets, signing key, copies .env)
./scripts/setup-dev.sh

# 3. Review the generated .env — defaults are safe for local dev only
$EDITOR .env

# 4. Start the stack
docker compose up -d

# 5. Wait for all services to become healthy (~60 s on first boot)
docker compose ps
# All services should show: Status = running, Health = healthy

# 6. Create your first platform admin user
./scripts/create-admin.sh @admin:localhost "your-strong-password"
```

### Service URLs (local dev)

| Service | URL | Notes |
|---------|-----|-------|
| Element Web | http://localhost:8080 | Log in with the admin user you created |
| Matrix Client API (via Caddy) | http://localhost/_matrix/client/v3/ | |
| Synapse Admin API (via Caddy) | http://localhost/_synapse/admin/v1/ | Requires admin Bearer token |
| Synapse direct (debug only) | http://localhost:8008 | Bypass Caddy |
| PostgreSQL | localhost:5432 | User: `synapse`, DB: `synapse` |

### Getting an Admin Access Token

```bash
curl -s -X POST http://localhost/_matrix/client/v3/login \
  -H 'Content-Type: application/json' \
  -d '{"type":"m.login.password","user":"admin","password":"your-strong-password"}' \
  | jq -r .access_token
```

Use the returned token as `Authorization: Bearer <token>` on Admin API requests.

---

## Stopping and Resetting

```bash
# Stop, keep data
docker compose down

# Full reset (destroys all volumes — all messages and users are lost)
docker compose down -v
rm -f config/synapse/localhost.signing.key .env
./scripts/setup-dev.sh
```

---

## Hetzner VPS Deployment

Phase 1 runs on a single Hetzner VPS using the same `docker compose up -d`.
The only difference from local dev is the `CADDY_HOST` value:

```bash
# In .env on the Hetzner server:
CADDY_HOST=your-domain.com   # Caddy auto-provisions a Let's Encrypt TLS cert
```

Caddy handles HTTPS automatically — no nginx, no load balancer, no Certbot needed.
Kubernetes manifests and a Hetzner-specific deployment guide are added in Phase 5.

---

## Configuration

All required variables are in [`.env.example`](.env.example).
`./scripts/setup-dev.sh` copies it to `.env` and generates strong random values
for every secret automatically.

Variables marked `# REQUIRED IN PRODUCTION` must be replaced with real values
before any non-local deployment.

---

## Architecture

See [`docs/architecture.md`](docs/architecture.md) for:
- Full monorepo directory structure
- Per-tenant Synapse isolation decision and rationale
- Subscription tier infrastructure mapping
- GDPR crypto-shredding design
- Signing-key rotation strategy
- Technology selection rationale

---

## Phase Roadmap

| Phase | Scope | Status |
|-------|-------|--------|
| **1** | Local dev stack — Synapse + PG + Redis + Caddy + Element Web, README, architecture doc | ✅ Done — awaiting review |
| **2** | Control Plane API (TypeScript/Fastify), OpenAPI spec, Synapse Admin API proxy, audit log, STRIDE threat model | Pending review |
| **3** | Admin Dashboard (Next.js) — tenant list, user management, audit log pages | Pending Phase 2 |
| **4** | Tenant provisioner — automated Synapse spin-up/teardown, allowlist/denylist, key rotation | Pending Phase 3 |
| **5** | Kubernetes manifests (Hetzner), CI/CD (GitHub Actions), compliance docs (GDPR, HIPAA, SOC 2, DORA) | Pending Phase 4 |
| **6** | Billing integration (Stripe), white-label, OTA update management, AutoAgent integration | Pending Phase 5 |

---

## License

Core platform code is **AGPL-3.0**, mirroring Matrix's licensing approach.
Commercial features (billing, white-label, tenant provisioner, OTA management)
are proprietary. See `LICENSE-AGPL-3.0` and `LICENSE-COMMERCIAL`.

The upstream Synapse homeserver code is copyright Element HQ and its contributors,
licensed under AGPL-3.0. See the original [`README.rst`](README.rst).
