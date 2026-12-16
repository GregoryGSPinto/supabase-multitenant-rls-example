#!/usr/bin/env bash
# Runs the RLS tests against any plain Postgres (needs psql and a database URL).
# Usage: DATABASE_URL=postgres://user:pass@localhost:5432/postgres ./run_tests.sh
set -euo pipefail
: "${DATABASE_URL:?set DATABASE_URL to a Postgres you can write to}"
DB="rls_example_test_$$"
ADMIN="psql $DATABASE_URL -v ON_ERROR_STOP=1 -q"
$ADMIN -c "create database $DB"
trap '$ADMIN -c "drop database if exists $DB" >/dev/null' EXIT
URL="${DATABASE_URL%/*}/$DB"
psql "$URL" -v ON_ERROR_STOP=1 -q -f tests/00_local_stub.sql
psql "$URL" -v ON_ERROR_STOP=1 -q -f supabase/migrations/001_schema_and_rls.sql
psql "$URL" -v ON_ERROR_STOP=1 -q -f supabase/seed.sql
psql "$URL" -v ON_ERROR_STOP=1 -q -f tests/rls_test.sql
