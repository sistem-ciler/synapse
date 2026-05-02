#!/usr/bin/env bash
# =============================================================================
# Matrix SaaS Platform — first-run local development setup
# =============================================================================
# Run this ONCE before your first `docker compose up`.
# Safe to re-run; skips steps that are already complete.
#
# Prerequisites:
#   Docker Engine >= 24 with the Compose plugin
#   openssl
# =============================================================================

set -euo pipefail

SYNAPSE_IMAGE="ghcr.io/element-hq/synapse:v1.121.0"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.."; pwd)"
cd "$REPO_ROOT"

info()  { printf '\033[0;34m[INFO]\033[0m  %s\n' "$*"; }
ok()    { printf '\033[0;32m[OK]\033[0m    %s\n' "$*"; }
die()   { printf '\033[0;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 0. Prerequisites
# ---------------------------------------------------------------------------
command -v docker  >/dev/null 2>&1 || die "docker is not installed."
command -v openssl >/dev/null 2>&1 || die "openssl is not installed."
docker compose version >/dev/null 2>&1 \
  || die "Docker Compose plugin not found. Install via Docker Desktop or 'apt install docker-compose-plugin'."

# ---------------------------------------------------------------------------
# 1. Create .env from example, auto-generate all secrets
# ---------------------------------------------------------------------------
if [ ! -f .env ]; then
    info "Creating .env from .env.example with auto-generated secrets ..."
    cp .env.example .env

    gen32()  { openssl rand -hex 32; }
    gen64()  { openssl rand -hex 64; }

    replace_in_env() {
        local key="$1" value="$2" tmp
        tmp=$(mktemp)
        sed "s|^${key}=.*|${key}=${value}|" .env > "$tmp"
        mv "$tmp" .env
    }

    replace_in_env POSTGRES_PASSWORD          "$(gen32)"
    replace_in_env PLATFORM_DB_PASSWORD       "$(gen32)"
    replace_in_env REDIS_PASSWORD             "$(gen32)"
    replace_in_env REGISTRATION_SHARED_SECRET "$(gen32)"
    replace_in_env MACAROON_SECRET_KEY        "$(gen32)"
    replace_in_env FORM_SECRET                "$(gen32)"
    replace_in_env CONTROL_PLANE_JWT_SECRET   "$(gen64)"

    ok ".env created with auto-generated secrets."
else
    ok ".env already exists — skipping secret generation."
fi

# Load the env so we can reference variables below.
# shellcheck source=/dev/null
set -a; source .env; set +a

# ---------------------------------------------------------------------------
# 2. Generate the Synapse signing key (only if missing)
# ---------------------------------------------------------------------------
SIGNING_KEY_PATH="config/synapse/localhost.signing.key"

if [ -f "$SIGNING_KEY_PATH" ]; then
    ok "Synapse signing key already exists — skipping."
else
    info "Generating Synapse signing key (may pull Docker image on first run) ..."

    docker run --rm \
        --volume "$(pwd)/config/synapse:/data" \
        --env SYNAPSE_SERVER_NAME=localhost \
        --env SYNAPSE_REPORT_STATS=no \
        "$SYNAPSE_IMAGE" generate

    # Remove the auto-generated config files — we manage our own.
    rm -f config/synapse/homeserver.yaml
    rm -f config/synapse/localhost.log.config

    ok "Signing key generated at ${SIGNING_KEY_PATH}"
fi

# ---------------------------------------------------------------------------
# 3. Sanity check
# ---------------------------------------------------------------------------
[ -f config/synapse/homeserver.yaml ] \
  || die "config/synapse/homeserver.yaml is missing. Check git status."

# ---------------------------------------------------------------------------
# 4. Done
# ---------------------------------------------------------------------------
printf '\n'
ok "Setup complete. Start the stack:"
printf '\n'
printf '    docker compose up -d\n'
printf '\n'
printf 'Watch Synapse logs:\n'
printf '    docker compose logs -f synapse\n'
printf '\n'
printf 'Once healthy, create the first admin user:\n'
printf '    ./scripts/create-admin.sh @admin:localhost "your-strong-password"\n'
printf '\n'
printf 'Element Web:    http://localhost:8080\n'
printf 'Matrix API:     http://localhost/_matrix/client/v3/\n'
printf 'Synapse health: http://localhost/_synapse/health\n'
printf 'Direct Synapse: http://localhost:8008  (bypass Caddy for debug)\n'
