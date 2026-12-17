-- PROPOSAL ONLY: Migration B, revision 1 (application method on vacancies). NOT EXECUTED.
-- Submit through the Supabase migration tool only after explicit approval. One transaction; any failure undoes everything.
-- Adds one column, two constraints and one function; replaces the body of three existing functions (owners, permissions and
-- signatures untouched). No DROP, no data change, no new table, role, policy, trigger or index. Fails if already applied.
BEGIN;
SET LOCAL lock_timeout = '5s';

-- 0. State before, kept only for the end-state assertions below.
CREATE TEMP TABLE careers_b_before ON COMMIT DROP AS
 SELECT p.proname AS name, p.proowner AS owner, coalesce(p.proacl::text,'') AS acl, p.prosecdef AS secdef, coalesce(p.proconfig::text,'') AS config, p.provolatile AS vol
 FROM pg_catalog.pg_proc AS p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('careers_validate_job','careers_public_payload','careers_validate_application')
 UNION ALL SELECT 'table careers_jobs', c.relowner, coalesce(c.relacl::text,''), c.relforcerowsecurity, c.relrowsecurity::text, 'x' FROM pg_catalog.pg_class AS c WHERE c.oid = 'public.careers_jobs'::regclass
 UNION ALL SELECT 'jobs', 0, count(*)::text, false, '', 'x' FROM public.careers_jobs;

-- 1. The application method. Adding the column with a fixed default fills every existing vacancy with 'external' without
--    firing a trigger, so no existing row is rewritten by a rule, no history event is produced and no date changes.
--    The default is then changed, so that vacancies created from now on are native unless stated otherwise.
ALTER TABLE public.careers_jobs ADD COLUMN application_method text NOT NULL DEFAULT 'external';
ALTER TABLE public.careers_jobs ALTER COLUMN application_method SET DEFAULT 'native';
ALTER TABLE public.careers_jobs ADD CONSTRAINT careers_jobs_application_method_check CHECK (application_method IN ('native','external'));
ALTER TABLE public.careers_jobs ADD CONSTRAINT careers_jobs_native_without_url_check CHECK (application_method = 'external' OR application_url IS NULL);

-- 2. The switch for native applications. It is a function that returns a fixed value, not a stored setting: no table,
--    no policy and no API request can change it. Turning native applications on needs a later, separately approved migration.
CREATE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT false
$$;
REVOKE ALL ON FUNCTION public.careers_native_applications_enabled() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.careers_native_applications_enabled() TO authenticated, service_role;

-- 3. Public allowlist: adds the method; shows the external address only for an external vacancy.
CREATE OR REPLACE FUNCTION public.careers_public_payload(j public.careers_jobs) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
 SELECT jsonb_build_object(
  'slug',j.slug,'reference',j.reference,'title',j.title,'function',j.function,'industry',j.industry,'employment_type',j.employment_type,'work_model',j.work_model,'seniority',j.seniority,
  'city',j.city,'state_region',j.state_region,'country',j.country,'location_display',j.location_display,'remote_eligibility',j.remote_eligibility,
  'summary',j.summary,'about_opportunity',j.about_opportunity,'mandate',j.mandate,'responsibilities',j.responsibilities,'candidate_profile',j.candidate_profile,'opportunity_offers',j.opportunity_offers,
  'public_company_description',j.public_company_description,
  'public_company_name',CASE WHEN j.client_visibility='named' AND j.client_publication_approved THEN j.public_company_name END,
  'public_company_website',CASE WHEN j.client_visibility='named' AND j.client_publication_approved THEN j.public_company_website END,
  'public_company_logo_url',CASE WHEN j.client_visibility='named' AND j.client_publication_approved THEN j.public_company_logo_url END,
  'salary_min',CASE WHEN j.salary_visibility THEN j.salary_min END,'salary_max',CASE WHEN j.salary_visibility THEN j.salary_max END,'salary_currency',CASE WHEN j.salary_visibility THEN j.salary_currency END,'salary_period',CASE WHEN j.salary_visibility THEN j.salary_period END,'salary_notes',CASE WHEN j.salary_visibility THEN j.salary_notes END,
  'application_method',j.application_method,'application_url',CASE WHEN j.application_method='external' THEN j.application_url END,'application_instructions',j.application_instructions,'published_at',j.published_at,'expires_at',j.expires_at)
$$;

-- 4. Vacancy rules. Identical to the installed function except for the two passages marked "Migration B".
CREATE OR REPLACE FUNCTION public.careers_validate_job() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
 actor_role text := public.careers_role(); old_sensitive jsonb; new_sensitive jsonb; internal_client public.careers_clients; public_text text; private_value text;
BEGIN
 -- Trusted maintenance may bypass via service_role only; normal identities must hold a role.
 IF actor_role IS NULL AND current_user<>'service_role' THEN RAISE EXCEPTION 'Authorized Careers role required'; END IF;
 IF NEW.slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' THEN RAISE EXCEPTION 'Use a lowercase slug with hyphens'; END IF;
 NEW.title=btrim(NEW.title);
 IF NEW.title='' THEN RAISE EXCEPTION 'Job title required'; END IF;
 -- Migration B: one destination per vacancy. A native vacancy never stores an external address.
 IF NEW.application_method='native' AND NEW.application_url IS NOT NULL THEN RAISE EXCEPTION 'A native vacancy cannot carry an external application URL'; END IF;
 IF TG_OP='INSERT' THEN
  -- Database generates identity/reference; duplicate rows cannot preserve old references/dates.
  NEW.id=gen_random_uuid(); NEW.reference='ST-'||extract(year FROM now())::text||'-'||upper(substr(replace(NEW.id::text,'-',''),1,12));
  NEW.created_at=now(); NEW.created_by=auth.uid(); NEW.published_at=NULL;
  IF NEW.status<>'draft' THEN RAISE EXCEPTION 'Create as Draft, then publish explicitly'; END IF;
 ELSE
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.reference IS DISTINCT FROM OLD.reference OR (OLD.published_at IS NOT NULL AND NEW.slug IS DISTINCT FROM OLD.slug) THEN RAISE EXCEPTION 'IDs, references and published slugs are permanent'; END IF;
  NEW.created_at=OLD.created_at; NEW.created_by=OLD.created_by; NEW.published_at=OLD.published_at;
  IF OLD.status='archived' AND NEW.status NOT IN ('archived','draft') THEN RAISE EXCEPTION 'Restore archived jobs to Draft before publishing'; END IF;
 END IF;
 new_sensitive=jsonb_build_array(NEW.client_id,NEW.client_visibility,NEW.public_company_name,NEW.public_company_website,NEW.public_company_logo_url,NEW.client_publication_approved,NEW.salary_visibility);
 IF TG_OP='UPDATE' THEN old_sensitive=jsonb_build_array(OLD.client_id,OLD.client_visibility,OLD.public_company_name,OLD.public_company_website,OLD.public_company_logo_url,OLD.client_publication_approved,OLD.salary_visibility); END IF;
 IF actor_role='editor' THEN
  IF NEW.status<>'draft' OR (TG_OP='UPDATE' AND OLD.status<>'draft') THEN RAISE EXCEPTION 'Editors can only manage Draft content'; END IF;
  IF TG_OP='INSERT' THEN
   IF NEW.client_visibility<>'confidential' OR NEW.client_publication_approved OR NEW.salary_visibility OR NEW.public_company_name IS NOT NULL OR NEW.public_company_website IS NOT NULL OR NEW.public_company_logo_url IS NOT NULL THEN RAISE EXCEPTION 'Admin approval required for identifying fields and public salary'; END IF;
  ELSIF new_sensitive IS DISTINCT FROM old_sensitive THEN RAISE EXCEPTION 'Only Admin may change sensitive confidentiality settings'; END IF;
 END IF;
 -- Named approvals never survive a client identity/visibility change.
 IF TG_OP='UPDATE' AND jsonb_build_array(NEW.client_id,NEW.client_visibility,NEW.public_company_name,NEW.public_company_website,NEW.public_company_logo_url) IS DISTINCT FROM jsonb_build_array(OLD.client_id,OLD.client_visibility,OLD.public_company_name,OLD.public_company_website,OLD.public_company_logo_url) THEN
  NEW.client_publication_approved=false;
 END IF;
 IF NEW.client_visibility='confidential' THEN NEW.client_publication_approved=false; END IF;
 IF NEW.salary_min::text IN ('NaN','Infinity','-Infinity') OR NEW.salary_max::text IN ('NaN','Infinity','-Infinity') OR NEW.salary_min<0 OR NEW.salary_max<0 THEN RAISE EXCEPTION 'Salary values must be finite and nonnegative'; END IF;
 IF (NEW.salary_min IS NULL)<>(NEW.salary_max IS NULL) THEN RAISE EXCEPTION 'Provide both salary bounds or neither'; END IF;
 IF NEW.salary_min IS NOT NULL THEN
  IF NEW.salary_max<NEW.salary_min THEN RAISE EXCEPTION 'Salary maximum cannot be below minimum'; END IF;
  IF coalesce(NEW.salary_currency,'') !~ '^[A-Z]{3}$' OR coalesce(NEW.salary_period,'') NOT IN ('HOUR','DAY','WEEK','MONTH','YEAR') THEN RAISE EXCEPTION 'Salary requires a currency and supported period'; END IF;
 END IF;
 IF NEW.salary_visibility AND NEW.salary_min IS NULL THEN RAISE EXCEPTION 'Public salary requires a complete range'; END IF;
 IF NEW.status='active' THEN
  IF actor_role IS DISTINCT FROM 'admin' AND current_user<>'service_role' THEN RAISE EXCEPTION 'Only Admin may publish'; END IF;
  -- Migration B: the destination rule depends on the application method. The external rule is unchanged.
  IF NEW.application_method='external' THEN
   IF NEW.application_url IS NULL OR NEW.application_url !~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}(:[0-9]+)?([/?#][^[:space:]]*)?$' THEN RAISE EXCEPTION 'A valid HTTPS application URL is required'; END IF;
  ELSIF NOT public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are not available yet; this vacancy cannot be active';
  END IF;
  IF btrim(NEW.location_display)='' OR btrim(NEW.summary)='' OR btrim(NEW.about_opportunity)='' OR btrim(NEW.mandate)='' OR btrim(NEW.responsibilities)='' OR btrim(NEW.candidate_profile)='' OR btrim(NEW.opportunity_offers)='' OR btrim(NEW.public_company_description)='' THEN RAISE EXCEPTION 'Complete all public descriptions'; END IF;
  IF NEW.client_visibility='named' AND (NOT NEW.client_publication_approved OR coalesce(btrim(NEW.public_company_name),'')='') THEN RAISE EXCEPTION 'Named clients require separate Admin publication approval'; END IF;
  IF NEW.expires_at IS NOT NULL AND NEW.expires_at<=now() THEN RAISE EXCEPTION 'Expiration must be in the future when publishing'; END IF;
  -- All projected fields are checked for verbatim private identifiers, not just body copy.
  -- Human review is still required for aliases, paraphrases and inferential disclosures.
  IF NEW.client_visibility='confidential' AND NEW.client_id IS NOT NULL THEN
   SELECT c.* INTO internal_client FROM public.careers_clients AS c WHERE c.id=NEW.client_id;
   public_text=lower(public.careers_public_payload(NEW)::text);
   FOREACH private_value IN ARRAY ARRAY[internal_client.name,internal_client.website,internal_client.internal_notes,NEW.client_id::text,NEW.public_company_name,NEW.public_company_website,NEW.public_company_logo_url] LOOP
    IF coalesce(btrim(private_value),'')<>'' AND strpos(public_text,lower(btrim(private_value)))>0 THEN RAISE EXCEPTION 'Private client information found in approved public content or destination'; END IF;
   END LOOP;
  END IF;
  NEW.published_at=coalesce(NEW.published_at,now());
 END IF;
 NEW.updated_at=now(); NEW.updated_by=auth.uid(); RETURN NEW;
END $$;

-- 5. Application rules (Migration A). Identical to the installed function except for the passage marked "Migration B".
CREATE OR REPLACE FUNCTION public.careers_validate_application() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE actor_role text := public.careers_role(); open_set text[] := ARRAY['new','in_review','shortlisted','interview'];
BEGIN
 IF actor_role IS NULL AND current_user <> 'service_role' THEN RAISE EXCEPTION 'Authorized Careers role required'; END IF;
 NEW.submitted_email_normalized = nullif(lower(btrim(NEW.submitted_email)), '');
 IF TG_OP = 'INSERT' THEN
  IF current_user <> 'service_role' THEN RAISE EXCEPTION 'Applications are created by the application service only'; END IF;
  NEW.id = gen_random_uuid();
  NEW.reference = 'APP-' || extract(year FROM now())::text || '-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
  NEW.status = 'new'; NEW.submitted_at = now(); NEW.status_changed_at = now(); NEW.anonymized_at = NULL;
  -- Only active, non-expired vacancies accept web applications, whatever the calling code believes.
  -- Migration B: and only vacancies set to the native method, and only while native applications are switched on.
  IF NEW.source = 'web_form' AND NOT EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.id = NEW.job_id AND j.status = 'active' AND (j.expires_at IS NULL OR j.expires_at > now())
     AND j.application_method = 'native' AND public.careers_native_applications_enabled()) THEN
   RAISE EXCEPTION 'This vacancy is not accepting applications';
  END IF;
 ELSE
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.reference IS DISTINCT FROM OLD.reference OR NEW.job_id IS DISTINCT FROM OLD.job_id
     OR NEW.submitted_at IS DISTINCT FROM OLD.submitted_at OR NEW.source IS DISTINCT FROM OLD.source OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key THEN
   RAISE EXCEPTION 'Application identity, reference, vacancy and submission date are permanent';
  END IF;
  IF current_user <> 'service_role' THEN
   IF OLD.anonymized_at IS NOT NULL THEN RAISE EXCEPTION 'Anonymized applications cannot be changed'; END IF;
   IF NEW.status IS DISTINCT FROM OLD.status AND actor_role = 'editor' AND NOT (OLD.status = ANY(open_set) AND NEW.status = ANY(open_set)) THEN
    RAISE EXCEPTION 'Only Admin may set or reopen Rejected, Hired or Withdrawn';
   END IF;
   IF NEW.candidate_id IS DISTINCT FROM OLD.candidate_id OR NEW.match_status IS DISTINCT FROM OLD.match_status THEN
    IF actor_role IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Only Admin may confirm or reject a candidate match'; END IF;
    IF OLD.match_status <> 'suggested' THEN RAISE EXCEPTION 'Only a suggested match can be decided'; END IF;
    IF NEW.match_status = 'confirmed' AND NEW.candidate_id IS DISTINCT FROM OLD.matched_candidate_id THEN RAISE EXCEPTION 'A confirmed match must use the suggested candidate'; END IF;
    IF NEW.match_status NOT IN ('confirmed','rejected') THEN RAISE EXCEPTION 'A match is either confirmed or rejected'; END IF;
    -- A rejected match keeps candidate_id empty here; the application service then creates a separate candidate.
    IF NEW.match_status = 'rejected' AND NEW.candidate_id IS NOT NULL THEN RAISE EXCEPTION 'A rejected match cannot be linked by staff'; END IF;
   END IF;
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status THEN NEW.status_changed_at = now(); END IF;
 END IF;
 NEW.updated_at = now(); NEW.updated_by = public.careers_actor(); RETURN NEW;
END $$;

-- 6. Stored public copies of active vacancies are rebuilt with the new allowlist (none exist on hosted today).
UPDATE public.careers_public_positions AS p SET payload = public.careers_public_payload(j) FROM public.careers_jobs AS j WHERE j.slug = p.slug AND j.status = 'active';

-- 7. Prove the end state inside the same transaction.
DO $$ DECLARE f oid := 'public.careers_native_applications_enabled()'::regprocedure; BEGIN
 IF (SELECT count(*) FROM public.careers_jobs) <> (SELECT acl::bigint FROM careers_b_before WHERE name = 'jobs')
    OR EXISTS (SELECT 1 FROM public.careers_jobs WHERE application_method <> 'external') THEN
  RAISE EXCEPTION 'An existing vacancy did not keep the external method';
 END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must be switched off'; END IF;
 IF pg_catalog.has_function_privilege('anon', f, 'EXECUTE') OR pg_catalog.has_function_privilege('public', f, 'EXECUTE')
    OR NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE') OR NOT pg_catalog.has_function_privilege('service_role', f, 'EXECUTE')
    OR (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p WHERE p.oid = f) THEN
  RAISE EXCEPTION 'Unexpected permissions on the native applications switch';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_proc AS p JOIN careers_b_before AS b ON b.name = p.proname
     WHERE p.pronamespace = 'public'::regnamespace AND p.proowner = b.owner AND coalesce(p.proacl::text,'') = b.acl
       AND p.prosecdef = b.secdef AND coalesce(p.proconfig::text,'') = b.config AND p.provolatile = b.vol) <> 3 THEN
  RAISE EXCEPTION 'Owner, permissions or settings of a replaced function changed';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class AS c JOIN careers_b_before AS b ON b.name = 'table careers_jobs'
     WHERE c.oid = 'public.careers_jobs'::regclass AND c.relowner = b.owner AND coalesce(c.relacl::text,'') = b.acl AND c.relforcerowsecurity AND c.relrowsecurity) THEN
  RAISE EXCEPTION 'Owner, permissions or row security of careers_jobs changed';
 END IF;
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_attribute AS a WHERE a.attrelid = 'public.careers_jobs'::regclass AND a.attname = 'application_method' AND a.attacl IS NOT NULL) THEN
  RAISE EXCEPTION 'Unexpected column permission on application_method';
 END IF;
 IF EXISTS (SELECT 1 FROM public.careers_public_positions AS p WHERE NOT (p.payload ? 'application_method')) THEN
  RAISE EXCEPTION 'A public vacancy copy was not rebuilt';
 END IF;
END $$;
COMMIT;
