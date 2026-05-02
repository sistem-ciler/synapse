#!/usr/bin/env bash
# =============================================================================
# PostgreSQL initialisation script
# Runs ONCE on first container start (when the data volume is empty).
# Creates the admin platform database and its owner role.
# The main 'synapse' database is created automatically by POSTGRES_DB env var.
# =============================================================================

set -euo pipefail

# These env vars are passed into the postgres container from docker-compose.yml.
: "${ADMIN_DB_USER:?ADMIN_DB_USER environment variable not set}"
: "${ADMIN_DB_PASSWORD:?ADMIN_DB_PASSWORD environment variable not set}"
: "${ADMIN_DB:?ADMIN_DB environment variable not set}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${ADMIN_DB_USER}') THEN
    CREATE ROLE ${ADMIN_DB_USER} WITH LOGIN PASSWORD '${ADMIN_DB_PASSWORD}';
  END IF;
END
\$\$;

CREATE DATABASE ${ADMIN_DB}
  WITH OWNER     = ${ADMIN_DB_USER}
       ENCODING  = 'UTF8'
       LC_COLLATE = 'C'
       LC_CTYPE   = 'C'
       TEMPLATE   = template0;

GRANT ALL PRIVILEGES ON DATABASE ${ADMIN_DB} TO ${ADMIN_DB_USER};
SQL

echo "[init.sh] Database '${ADMIN_DB}' created for role '${ADMIN_DB_USER}'."
