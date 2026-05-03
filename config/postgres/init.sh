#!/usr/bin/env bash
# =============================================================================
# Creates the platform control-plane database alongside the Synapse database.
# Runs automatically on first PostgreSQL container start via
# docker-entrypoint-initdb.d.
# =============================================================================
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    CREATE USER "${PLATFORM_DB_USER}" WITH PASSWORD '${PLATFORM_DB_PASSWORD}';

    CREATE DATABASE "${PLATFORM_DB}"
        OWNER       "${PLATFORM_DB_USER}"
        ENCODING    'UTF8'
        LC_COLLATE  'C'
        LC_CTYPE    'C'
        TEMPLATE    template0;

    GRANT ALL PRIVILEGES ON DATABASE "${PLATFORM_DB}" TO "${PLATFORM_DB_USER}";
EOSQL

echo "[init] Platform control-plane database '${PLATFORM_DB}' created."
