-- FICTIONAL data for the isolated local database only (socket /tmp/careers-sql). Never run against the hosted project.
\set ON_ERROR_STOP 1
INSERT INTO auth.users(id) VALUES ('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222'),('33333333-3333-4333-8333-333333333333');
INSERT INTO public.careers_admin_users(user_id, role, active) VALUES ('11111111-1111-4111-8111-111111111111','admin',true),('22222222-2222-4222-8222-222222222222','editor',true);
-- LOCAL ONLY: native applications switched on, which on the hosted project needs a separately approved migration.
CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$ SELECT true $$;
INSERT INTO public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url) VALUES ('TEST-1','en',now() - interval '1 day',repeat('a',64),'https://example.invalid/privacy');
SET ROLE service_role;
INSERT INTO public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method,application_url)
 SELECT s, 'Fictional Role', 'Testville','s','a','m','r','c','o','d', CASE WHEN s = 'fictional-external' THEN 'external' ELSE 'native' END, CASE WHEN s = 'fictional-external' THEN 'https://example.invalid/apply' END
 FROM unnest(ARRAY['fictional-open','fictional-closing','fictional-expiring','fictional-busy','fictional-external','fictional-draft','fictional-many']) s;
UPDATE public.careers_jobs SET status = 'active' WHERE slug <> 'fictional-draft';
