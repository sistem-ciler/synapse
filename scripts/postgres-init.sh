#!/bin/bash
# postgres-init.sh — runs inside the PostgreSQL container on first startup.
# Creates the databases required by each platform service.
#
# Synapse requires UTF-8 with C locale (LC_COLLATE=C, LC_CTYPE=C).
# This is documented in the Synapse PostgreSQL setup guide:
# https://element-hq.github.io/synapse/latest/postgres.html

set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" <<-EOSQL
    -- Synapse homeserver database.
    -- The C locale is mandatory — Synapse will refuse to start otherwise.
    CREATE DATABASE synapse
        ENCODING 'UTF8'
        LC_COLLATE 'C'
        LC_CTYPE 'C'
        TEMPLATE template0
        OWNER $POSTGRES_USER;

    -- Admin platform database (used by the admin-api service, Phase 2).
    CREATE DATABASE platform_admin
        ENCODING 'UTF8'
        LC_CTYPE 'C'
        LC_COLLATE 'C'
        TEMPLATE template0
        OWNER $POSTGRES_USER;
EOSQL

echo "Databases 'synapse' and 'platform_admin' created successfully."
