#!/usr/bin/env bash
set -euo pipefail
# Hard gate: always use only the synthetic CI service. Never connect to Supabase.
if [[ "${PGHOST:-}" != localhost || "${PGDATABASE:-}" != isolated_booking_qa || "${PGUSER:-}" != qa ]]; then
  echo "Refusing: isolated localhost CI database only"; exit 1
fi
psql -X -v ON_ERROR_STOP=1 -f tests/public-booking-isolated-fixture.sql
# Extract exact previous function definitions from the guarded rollback scripts.
for f in database/public-booking-event-allowlist.rollback.sql database/public-booking-slot-safety.rollback.sql; do
  sed -n '/^CREATE OR REPLACE FUNCTION/,/^end \$function\$$/p' "$f" | sed '/^end \$function\$$/s/$/;/' | psql -X -v ON_ERROR_STOP=1
done
psql -X -v ON_ERROR_STOP=1 -f database/public-booking-event-allowlist.sql
psql -X -v ON_ERROR_STOP=1 -f database/public-booking-slot-safety.sql
psql -X -v ON_ERROR_STOP=1 -f tests/public-booking-isolated-regression.sql
psql -X -v ON_ERROR_STOP=1 -f database/public-booking-slot-safety.rollback.sql
psql -X -v ON_ERROR_STOP=1 -f database/public-booking-event-allowlist.rollback.sql
# Verify restored definitions via their real server-produced hashes.
psql -X -v ON_ERROR_STOP=1 <<'SQL'
DO $$ BEGIN
 IF md5(pg_get_functiondef('public.pitch_public_availability(text,date)'::regprocedure)) <> '4ed32899e2c8d4838e32329deb5b5684'
 OR md5(pg_get_functiondef('public.pitch_public_submit_booking(text,date,integer,integer,text,text,text,text)'::regprocedure)) <> '883764c32b7572c73d1758d2d7870c98'
 OR md5(pg_get_functiondef('public.pitch_public_event(text,text,text,integer,text,text,text,text,text,text,jsonb)'::regprocedure)) <> '7073dc6cf1a99f4335ec3ada5fa64e49' THEN
  RAISE EXCEPTION 'Rollback did not restore exact baseline';
 END IF;
 RAISE NOTICE 'PASS rollback definition hashes';
END $$;
SQL
