#!/usr/bin/env bash
# =============================================================================
# Create (or promote to admin) a Synapse user via the registration shared secret
# =============================================================================
# Usage: ./scripts/create-admin.sh @alice:localhost "strong-password"
#
# Requires: curl, openssl, jq
# The stack must be running (docker compose up -d) and Synapse must be healthy.
# =============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

die() { printf '\033[0;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
MATRIX_USER="${1:-}"
PASSWORD="${2:-}"

[ -n "$MATRIX_USER" ] || die "Usage: $0 @username:localhost \"password\""
[ -n "$PASSWORD" ]    || die "Usage: $0 @username:localhost \"password\""

# Strip leading @ and split user:server
LOCALPART="${MATRIX_USER#@}"
LOCALPART="${LOCALPART%%:*}"

# Load secrets from .env
[ -f .env ] || die ".env not found. Run ./scripts/setup-dev.sh first."
# shellcheck source=/dev/null
set -a; source .env; set +a

SYNAPSE_URL="${SYNAPSE_DIRECT_URL:-http://localhost:8008}"
SHARED_SECRET="${REGISTRATION_SHARED_SECRET:?REGISTRATION_SHARED_SECRET not set in .env}"

# ---------------------------------------------------------------------------
# Step 1: Get a nonce from Synapse
# ---------------------------------------------------------------------------
NONCE=$(curl -fSs "${SYNAPSE_URL}/_synapse/admin/v1/register" | jq -r '.nonce')
[ -n "$NONCE" ] || die "Failed to get nonce from Synapse. Is the stack running?"

# ---------------------------------------------------------------------------
# Step 2: Compute HMAC-SHA1 of nonce:user:password:admin
# ---------------------------------------------------------------------------
HMAC=$(printf '%s\0%s\0%s\0admin' "$NONCE" "$LOCALPART" "$PASSWORD" \
    | openssl dgst -sha1 -hmac "$SHARED_SECRET" \
    | awk '{print $2}')

# ---------------------------------------------------------------------------
# Step 3: Register / promote the user
# ---------------------------------------------------------------------------
RESPONSE=$(curl -fSs -X POST "${SYNAPSE_URL}/_synapse/admin/v1/register" \
    -H "Content-Type: application/json" \
    -d "{
          \"nonce\":    \"${NONCE}\",
          \"username\": \"${LOCALPART}\",
          \"password\": \"${PASSWORD}\",
          \"admin\":    true,
          \"mac\":      \"${HMAC}\"
        }")

ACCESS_TOKEN=$(printf '%s' "$RESPONSE" | jq -r '.access_token // empty')

if [ -n "$ACCESS_TOKEN" ]; then
    printf '\033[0;32m[OK]\033[0m    Admin user %s created.\n' "$MATRIX_USER"
    printf 'Access token (store securely): %s\n' "$ACCESS_TOKEN"
else
    printf '%s\n' "$RESPONSE"
    die "Registration failed. Check Synapse logs: docker compose logs synapse"
fi
