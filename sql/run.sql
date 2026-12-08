\set ON_ERROR_STOP on
BEGIN;
SET LOCAL datestyle TO 'ISO, YMD';
SELECT pg_advisory_xact_lock(hashtext('olist_phase2'));

\ir 01_import.sql
\ir 02_model.sql
\ir 03_kpi.sql
\ir 04_reconcile.sql
\ir 05_export.sql
COMMIT;
