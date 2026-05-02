#!/usr/bin/env bash
# =============================================================================
# Synapse Admin Platform — first-run local development setup
# =============================================================================
# Run this ONCE before your first "docker compose up".
# It is safe to re-run; it skips steps that are already done.
#
# Prerequisites:
#   • Docker Engine ≥ 24 with the Compose plugin  (docker compose version)
#   • openssl  (brew install openssl / apt install openssl)
# =============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

info()  { printf '\033[0;34m[INFO]\033[0m  %s\n' "$*"; }
ok()    { printf '\033[0;32m[OK]\033[0m    %s\n' "$*"; }
warn()  { printf '\033[0;33m[WARN]\033[0m  %s\n' "$*"; }
die()   { printf '\033[0;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 0. Prerequisites check
# ---------------------------------------------------------------------------
command -v docker  >/dev/null 2>&1 || die "docker is not installed."
command -v openssl >/dev/null 2>&1 || die "openssl is not installed."
docker compose version >/dev/null 2>&1 || die "Docker Compose plugin not found. Install it via Docker Desktop or 'apt install docker-compose-plugin'."

# ---------------------------------------------------------------------------
# 1. Create .env from example if it does not exist
# ---------------------------------------------------------------------------
if [ ! -f .env ]; then
    info "Creating .env from .env.example ..."
    cp .env.example .env

    # Generate random secrets with openssl so the stack is secure out of the box.
    gen_secret() { openssl rand -hex 32; }
    gen_jwt()    { openssl rand -hex 64; }

    # Use sed with a temp file for cross-platform compatibility (BSD + GNU).
    replace_in_env() {
        local key="$1"
        local value="$2"
        local tmpfile
        tmpfile=$(mktemp)
        sed "s|^${key}=.*|${key}=${value}|" .env > "$tmpfile"
        mv "$tmpfile" .env
    }

    replace_in_env POSTGRES_PASSWORD          "$(gen_secret)"
    replace_in_env ADMIN_DB_PASSWORD          "$(gen_secret)"
    replace_in_env REDIS_PASSWORD             "$(gen_secret)"
    replace_in_env REGISTRATION_SHARED_SECRET "$(gen_secret)"
    replace_in_env MACAROON_SECRET_KEY        "$(gen_secret)"
    replace_in_env FORM_SECRET                "$(gen_secret)"
    replace_in_env ADMIN_API_JWT_SECRET       "$(gen_jwt)"
    replace_in_env SYNAPSE_SHARED_SECRET      "$(gen_secret)"

    ok ".env created with auto-generated secrets."
else
    ok ".env already exists — skipping secret generation."
fi

# Load env vars for use later in this script.
# shellcheck source=/dev/null
set -a; source .env; set +a

# ---------------------------------------------------------------------------
# 2. Generate the Synapse signing key (only if missing)
# ---------------------------------------------------------------------------
SIGNING_KEY_PATH="config/synapse/localhost.signing.key"

if [ -f "$SIGNING_KEY_PATH" ]; then
    ok "Synapse signing key already exists — skipping generation."
else
    info "Generating Synapse signing key via Docker ..."
    info "(This pulls ghcr.io/element-hq/synapse:latest if not cached — may take a moment.)"

    # The 'generate' sub-command creates homeserver.yaml AND the signing key.
    # We keep our own homeserver.yaml, so we delete the generated one.
    docker run --rm \
        --volume "$(pwd)/config/synapse:/data" \
        --env SYNAPSE_SERVER_NAME=localhost \
        --env SYNAPSE_REPORT_STATS=no \
        ghcr.io/element-hq/synapse:latest \
        generate

    # Remove the auto-generated homeserver.yaml — we manage our own.
    rm -f config/synapse/homeserver.yaml

    # The image generates the log config at localhost.log.config; we use our own.
    rm -f config/synapse/localhost.log.config

    ok "Signing key generated at $SIGNING_KEY_PATH"
fi

# ---------------------------------------------------------------------------
# 3. Verify our homeserver.yaml is in place
# ---------------------------------------------------------------------------
if [ ! -f config/synapse/homeserver.yaml ]; then
    die "config/synapse/homeserver.yaml is missing! Check git status."
fi

# ---------------------------------------------------------------------------
# 4. Summary
# ---------------------------------------------------------------------------
printf '\n'
ok "Setup complete. You can now start the stack:"
printf '\n'
printf '    docker compose up -d\n'
printf '\n'
printf 'Watch logs:\n'
printf '    docker compose logs -f synapse\n'
printf '\n'
printf 'Once Synapse is healthy, create your first admin user:\n'
printf '    ./scripts/create-admin.sh @admin:localhost "your-strong-password"\n'
printf '\n'
printf 'Matrix client endpoint:   http://localhost/_matrix/client/v3/\n'
printf 'Synapse health check:     http://localhost/_synapse/health\n'
printf 'Prometheus metrics:       http://localhost:9090/metrics  (via docker network)\n'
