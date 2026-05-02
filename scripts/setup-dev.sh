#!/usr/bin/env bash
# setup-dev.sh — one-time local development environment setup.
# Run this once before the first `docker-compose up`.
# It is safe to re-run; existing files are not overwritten.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"

log()  { echo "  ==> $*"; }
info() { echo "      $*"; }

echo ""
echo "Matrix SaaS Platform — Local Dev Setup"
echo "───────────────────────────────────────"

# ── 1. Check dependencies ──────────────────────────────────────────────────
for cmd in docker openssl curl; do
  if ! command -v "$cmd" &>/dev/null; then
    echo "ERROR: '$cmd' is required but not found in PATH." >&2
    exit 1
  fi
done

if ! docker compose version &>/dev/null && ! docker-compose version &>/dev/null; then
  echo "ERROR: Docker Compose v2 (or docker-compose) is required." >&2
  exit 1
fi

# Prefer `docker compose` (v2 plugin) over `docker-compose` (standalone)
DC="docker compose"
docker compose version &>/dev/null || DC="docker-compose"

# ── 2. Create .env ────────────────────────────────────────────────────────
if [[ ! -f "$ROOT/.env" ]]; then
  cp "$ROOT/.env.example" "$ROOT/.env"
  log "Created .env from .env.example"
  info "Review $ROOT/.env and update secrets before deploying outside localhost."
else
  info ".env already exists — skipping"
fi

# ── 3. Create config/synapse/homeserver.yaml from template ────────────────
HOMESERVER="$ROOT/config/synapse/homeserver.yaml"
TEMPLATE="$ROOT/config/synapse/homeserver.yaml.template"

if [[ ! -f "$HOMESERVER" ]]; then
  cp "$TEMPLATE" "$HOMESERVER"
  log "Created config/synapse/homeserver.yaml"
  info "Edit this file to change Synapse settings for your local environment."
else
  info "config/synapse/homeserver.yaml already exists — skipping"
fi

# ── 4. Generate Synapse signing key ───────────────────────────────────────
# Synapse signing key format: ed25519 <key_id> <base64-encoded-32-byte-seed>
# The 32-byte seed is what nacl/libsodium uses to derive the Ed25519 keypair.
SIGNING_KEY="$ROOT/config/synapse/homeserver.signing.key"

if [[ ! -f "$SIGNING_KEY" ]]; then
  log "Generating Synapse Ed25519 signing key..."
  KEY_SEED=$(openssl rand -base64 32 | tr -d '\n')
  printf 'ed25519 initial %s\n' "$KEY_SEED" > "$SIGNING_KEY"
  chmod 600 "$SIGNING_KEY"
  info "Written to config/synapse/homeserver.signing.key (gitignored)"
  info "NEVER commit this file. Back it up securely — losing it breaks federation."
else
  info "Signing key already exists — skipping"
fi

# ── 5. Pull Docker images ─────────────────────────────────────────────────
log "Pulling Docker images (this may take a few minutes on first run)..."
$DC -f "$ROOT/docker-compose.yml" pull --quiet

echo ""
echo "Setup complete."
echo ""
echo "Next steps:"
echo ""
echo "  1. Start the stack:"
echo "       docker-compose up -d"
echo ""
echo "  2. Wait for Synapse to finish DB migrations (~30-60 s):"
echo "       docker-compose logs -f synapse"
echo "     Look for: 'Synapse now listening on ...' or check health:"
echo "       docker-compose ps"
echo ""
echo "  3. Create your first admin user:"
echo "       docker-compose exec synapse \\"
echo "         register_new_matrix_user \\"
echo "         -c /data/homeserver.yaml \\"
echo "         -u admin -p changeme123 --admin \\"
echo "         http://localhost:8008"
echo ""
echo "  4. Open Element Web: http://localhost:8080"
echo "  5. See README.md for the full quickstart guide."
echo ""
