-- DRAFT FOR SEPARATE APPROVAL — DO NOT RUN. Untested: it depends on Edge Functions that do not exist yet,
-- and on two database extensions that are available on the hosted project but not installed (checked read-only, 17 Dec 2026).
-- Candidate applications, Migration C: schedules only. Changes no table, function, policy or role.
--
-- Preconditions, each needing Elias's approval:
--   1. Migration A executed; functions careers-email, careers-scan and careers-housekeeping deployed.
--   2. Two secrets stored in the database vault (never in this file):
--        careers_functions_base_url  e.g. https://<project>.supabase.co/functions/v1
--        careers_cron_secret         random value; each function refuses scheduled calls without it
--   3. Supabase upgraded as decided for launch.
--
-- REQUIRED BEFORE APPROVAL (review of 17 Dec 2026): a lock can expire while its worker still runs. This migration must add
-- a lock-ownership check, and the functions must use bounded execution, per-item leases and idempotent steps, as listed
-- in docs/careers/applications-acceptance-requirements.md, section B. Not yet drafted.
-- Every scheduled function starts by calling careers_job_start(); if another run of the same process is active it exits
-- at once, so overlapping or repeated triggers are harmless. Times are UTC.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- Helper: one outbound call to a function, with the shared secret, 10-second timeout, no payload beyond the task name.
CREATE FUNCTION public.careers_cron_call(p_function text, p_task text) RETURNS bigint LANGUAGE sql SET search_path = pg_catalog AS $$
 SELECT net.http_post(
  url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'careers_functions_base_url') || '/' || p_function,
  headers := jsonb_build_object('Content-Type', 'application/json',
             'x-careers-cron', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'careers_cron_secret')),
  body := jsonb_build_object('task', p_task), timeout_milliseconds := 10000)
$$;
REVOKE ALL ON FUNCTION public.careers_cron_call(text, text) FROM PUBLIC, anon, authenticated, service_role;

SELECT cron.schedule('careers-email-retry',     '*/15 * * * *',    $$SELECT public.careers_cron_call('careers-email', 'email_retry')$$);
SELECT cron.schedule('careers-scan-retry',      '5-59/15 * * * *', $$SELECT public.careers_cron_call('careers-scan', 'scan_retry')$$);
SELECT cron.schedule('careers-upload-cleanup',  '20 * * * *',      $$SELECT public.careers_cron_call('careers-housekeeping', 'upload_cleanup')$$);
SELECT cron.schedule('careers-retention-check', '30 3 * * *',      $$SELECT public.careers_cron_call('careers-housekeeping', 'retention_check')$$);
SELECT cron.schedule('careers-cv-backup',       '0 4 * * *',       $$SELECT public.careers_cron_call('careers-housekeeping', 'cv_backup')$$);
SELECT cron.schedule('careers-backup-verify',   '0 5 * * 0',       $$SELECT public.careers_cron_call('careers-housekeeping', 'backup_verify')$$);

-- Limit-record cleanup needs no function: it runs in the database, under the same lock and run register.
SELECT cron.schedule('careers-limits-purge', '10 3 * * *', $$
 WITH r AS (SELECT public.careers_job_start('limits_purge', interval '1 minute') AS id)
 SELECT public.careers_job_finish(r.id, true, public.careers_apply_limits_purge(), 0, NULL) FROM r WHERE r.id IS NOT NULL$$);

-- Keep the scheduler's own history from growing without limit.
SELECT cron.schedule('careers-cron-history-trim', '40 3 * * *', $$DELETE FROM cron.job_run_details WHERE end_time < now() - interval '14 days'$$);
COMMIT;

-- To remove every schedule again (reversal):
--   SELECT cron.unschedule(jobname) FROM cron.job WHERE jobname LIKE 'careers-%';
--   DROP FUNCTION public.careers_cron_call(text, text);
