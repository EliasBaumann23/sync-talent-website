-- ===== AFTER MIGRATION E =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION E '||(SELECT v FROM ids WHERE k='fp1'));
-- job: one complete fictional vacancy as the backend; s = slug, m = application method.
CREATE FUNCTION pg_temp.job(s text, m text, extra_cols text DEFAULT '', extra_vals text DEFAULT '') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$insert into public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,application_method,application_url%s)
  values(%L,'Fictional Rehearsal Role','Operations','Full-time','On-site','Mexico','Testville','s','a','m','r','c','o','confidential','d',%L,%s%s)$q$, extra_cols, s, m, CASE m WHEN 'external' THEN $x$'https://example.invalid/apply'$x$ ELSE 'null' END, extra_vals) $f$;
CREATE FUNCTION pg_temp.act(s text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$update public.careers_jobs set status='active' where slug=%L$q$, s) $f$;
-- feed: what a visitor receives; n = number of vacancies whose address matches the pattern.
CREATE FUNCTION pg_temp.feed(pattern text) RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select count(*) from jsonb_array_elements(public.careers_public_jobs(null,0,100)) e where e->>'slug' like %L$q$, pattern) $f$;
CREATE FUNCTION pg_temp.one(s text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$select jsonb_array_length(public.careers_public_jobs(%L,0,100))$q$, s) $f$;
-- Rehearsal-only: the native switch is turned on and off again inside this transaction, as the migration owner, so that an
-- acceptance-test vacancy can be made active. The original text is restored and the fingerprint compared. Rolled back with everything else.
CREATE FUNCTION pg_temp.switch(v text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN EXECUTE regexp_replace(pg_get_functiondef('public.careers_native_applications_enabled()'::regprocedure), 'SELECT (true|false)', 'SELECT '||v); END $f$;
