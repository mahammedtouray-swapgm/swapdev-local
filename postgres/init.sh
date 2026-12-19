#!/bin/sh
# Runs once, when the local postgres volume is first created.
# client_user is created by POSTGRES_USER; this adds the swap role the dev dump's grants refer to.
set -e
psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v pw="${SWAP_DB_PASSWORD:-swap}" <<'SQL'
SELECT 'CREATE ROLE swap LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'swap')\gexec
ALTER ROLE swap WITH PASSWORD :'pw';
SQL
