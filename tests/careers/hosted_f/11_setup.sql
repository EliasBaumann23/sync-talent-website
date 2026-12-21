-- Snapshot of the real records immediately before the migration.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('pub0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_upload_intents), (SELECT count(*) FROM public.careers_consents))));
INSERT INTO ids VALUES ('grants0', (SELECT count(*)::text FROM information_schema.role_table_grants WHERE grantee IN ('anon','authenticated','service_role') AND table_schema='public' AND table_name LIKE 'careers\_%'));
SELECT set_config('r.t','setup',true);
-- ===== MIGRATION F, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
