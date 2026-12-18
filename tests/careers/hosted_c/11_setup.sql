-- Rehearsal-only switch: replaces the body of the native-applications switch as the migration owner. Rolled back with everything else.
CREATE FUNCTION pg_temp.sw(turn_on boolean) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN EXECUTE format('CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $s$%s SELECT %s%s$s$', chr(10), CASE WHEN turn_on THEN 'true' ELSE 'false' END, chr(10)); END $f$;
SELECT set_config('r.t','setup',true);
SELECT pg_temp.x('p', $q$insert into public.careers_admin_users(user_id,role) values ('{A}','admin'),('{E}','editor'),('{L}','editor')$q$);
SELECT pg_temp.sv('C', 'aA', $q$insert into public.careers_clients(id,name,website,internal_notes) values ('{CL}','Secret Client','https://secret.example','Private note') returning id$q$);
-- Snapshot of the real records immediately before the migration.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('vac1', (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents), (SELECT count(*) FROM public.careers_download_grants))));
-- ===== MIGRATION C REVISION 2, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
