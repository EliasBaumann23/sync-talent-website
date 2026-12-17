-- ===== BEFORE THE MIGRATION: staff roles for the temporary identities and four fictional "existing" vacancies =====
CREATE FUNCTION pg_temp.sw(turn_on boolean) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN EXECUTE format('CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $s$%s SELECT %s%s$s$', chr(10), CASE WHEN turn_on THEN 'true' ELSE 'false' END, chr(10)); END $f$;
-- bj: a complete fictional vacancy with an explicit method ('' = leave the method to the database default; url '' = no address).
CREATE FUNCTION pg_temp.bj(ru text, slug text, method text, url text) RETURNS text LANGUAGE sql AS $f$
 SELECT pg_temp.run(ru, format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description%s%s)
  values('rehearsal-%s','Fictional Role','Mexico','S','A','M','R','P','O','D'%s%s)$q$, CASE WHEN method<>'' THEN ',application_method' ELSE '' END, CASE WHEN url<>'' THEN ',application_url' ELSE '' END,
  slug, CASE WHEN method<>'' THEN ','||quote_literal(method) ELSE '' END, CASE WHEN url<>'' THEN ','||quote_literal(url) ELSE '' END), false) $f$;
CREATE FUNCTION pg_temp.jv(slug text, col text) RETURNS text LANGUAGE sql AS $f$ SELECT pg_temp.v('p', format($q$select coalesce(%s::text,'<null>') from public.careers_jobs where slug='rehearsal-%s'$q$, col, slug)) $f$;
CREATE FUNCTION pg_temp.feed(slug text) RETURNS jsonb LANGUAGE sql AS $f$ SELECT pg_temp.v('n', format($q$select public.careers_public_jobs('rehearsal-%s')$q$, slug))::jsonb $f$;
SELECT set_config('r.t','setup',true);
SELECT pg_temp.x('p', $q$insert into public.careers_admin_users(user_id,role) values ('{A}','admin'),('{E}','editor'),('{L}','editor')$q$);
SELECT pg_temp.sv('C', 'aA', $q$insert into public.careers_clients(id,name,website,internal_notes) values ('{CL}','Secret Client','https://secret.example','Private note') returning id$q$);
DO $$ DECLARE s text; BEGIN
 FOREACH s IN ARRAY ARRAY['lg-active','lg-hold','lg-draft-url'] LOOP
  PERFORM pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url) values('rehearsal-%s','Fictional Role','Mexico','S','A','M','R','P','O','D','https://example.com/apply/%s')$q$, s, s));
 END LOOP;
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title) values('rehearsal-lg-draft-nourl','Fictional Draft')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug in ('rehearsal-lg-active','rehearsal-lg-hold')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-lg-hold'$q$);
END $$;
-- Snapshot of every vacancy (real and fictional), every history event and every public copy, immediately before the migration.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('pos0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p)),
 ('apps0', (SELECT count(*)::text FROM public.careers_applications)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM pg_class WHERE relnamespace='public'::regnamespace AND relkind='r'), (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace),
   (SELECT count(*) FROM pg_policy), (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal), (SELECT count(*) FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid WHERE c.relnamespace='public'::regnamespace), (SELECT count(*) FROM pg_roles), (SELECT count(*) FROM pg_auth_members))));
-- ===== MIGRATION B REVISION 1, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
