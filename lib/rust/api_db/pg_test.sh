#!/usr/bin/env bash
# Runs the crate's tests against a throwaway PostgreSQL.
#
# Invoked as: pg_test.sh <fixture.sh> <pg_shims> <musl_runtime> <test> <out>
set -euo pipefail

fixture="$1"
export PG_BIN="$2/bin"
export PG_ICU_DATA="$3"

# shellcheck source=../../../infra/postgres/pg_fixture.sh
. "$fixture"
pg_start

# sqlx requires the URL to name a host; the socket directory replaces it.
DATABASE_URL="postgres://$PGUSER@localhost:$PGPORT/$PGDATABASE?host=$PGHOST" "$4"
echo ok >"$5"
