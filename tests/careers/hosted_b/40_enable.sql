-- ===== SIMULATED ENABLEMENT, REHEARSAL ONLY =====
-- Everything below needs native applications switched on. The rehearsal does this as the migration owner, the only route
-- that exists, and it is rolled back with everything else. In production this is a later, separately approved migration.
SELECT set_config('r.t','setup',true);
SELECT pg_temp.sw(true);
-- Shared fixtures of the Migration A tests: the same three fictional vacancies, now native (they receive web applications).
CREATE FUNCTION pg_temp.mj(slug text) RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,client_id,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method,application_url,public_company_name,public_company_website,public_company_logo_url,salary_min,salary_max,salary_currency,salary_period,salary_notes)
 values('rehearsal-%s','Industrial Leader','{CL}','Mexico','Public summary','Context','Mandate','Responsibilities','Profile','Offers','Industrial company','external','https://example.com/apply','Secret Client','https://secret.example','https://secret.example/logo.png',100,200,'MXN','MONTH','Hidden note')$q$, slug)) $f$;
DO $$ DECLARE s text; BEGIN
 FOREACH s IN ARRAY ARRAY['open','closed','draft'] LOOP
  PERFORM pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description) values('rehearsal-%s-role','Fictional Role','Mexico','S','A','M','R','P','O','D')$q$, s));
  IF s <> 'draft' THEN PERFORM pg_temp.x('aA', format($q$update public.careers_jobs set status='active' where slug='rehearsal-%s-role'$q$, s)); END IF;
  PERFORM pg_temp.sv('j'||left(s,1), 'p', format($q$select id from public.careers_jobs where slug='rehearsal-%s-role'$q$, s));
 END LOOP;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where id='{jc}'$q$);
 PERFORM pg_temp.sv('N', 'aA', $q$insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('test-1','en',now(),repeat('b',64),'https://example.com/privacy') returning id$q$);
END $$;
-- ===== MIGRATION A TESTS 01-42, EXISTING CAREERS TESTS E01-E12 AND HOSTED CHECKS X1-X3, UNCHANGED =====
