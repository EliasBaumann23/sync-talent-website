-- Snapshot of the real records immediately before the migration, then one fictional draft vacancy for the fixtures.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_application_events), (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_download_grants))));
SELECT set_config('r.t','setup',true);
-- ===== MIGRATION D REVISION 1, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
