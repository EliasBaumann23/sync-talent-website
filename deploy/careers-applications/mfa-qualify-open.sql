-- HOSTED QUALIFICATION of two-step enforcement, step 2 of 4. PREPARED, NOT AUTHORIZED.
-- Registers the ONE temporary identity created by "mfa-qualify.ts prepare" as an Editor (least privilege).
-- It refuses unless enforcement (Migration G) is installed, applications are off and no native vacancy is active.
-- Under enforcement this person has no access at all until an authenticator code is entered; that is what is tested.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ DECLARE n int; BEGIN
 IF position('aal2' in pg_get_functiondef('public.careers_role()'::regprocedure)) = 0 THEN RAISE EXCEPTION 'Two-step enforcement (Migration G) is not installed'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are on'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native') THEN RAISE EXCEPTION 'A native vacancy is active'; END IF;
 SELECT count(*) INTO n FROM auth.users WHERE email LIKE 'atlas-mfa-check%@example.invalid';
 IF n <> 1 OR NOT EXISTS (SELECT 1 FROM auth.users WHERE email = 'atlas-mfa-check@example.invalid') THEN RAISE EXCEPTION 'Expected exactly the temporary identity, found %: run "mfa-qualify.ts prepare" first', n; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-mfa-check%@example.invalid') THEN RAISE EXCEPTION 'The temporary identity is already staff'; END IF;
 IF EXISTS (SELECT 1 FROM auth.mfa_factors f JOIN auth.users u ON u.id = f.user_id WHERE u.email = 'atlas-mfa-check@example.invalid') THEN RAISE EXCEPTION 'The temporary identity already has an authenticator'; END IF;
END $$;
INSERT INTO public.careers_admin_users(user_id, role, active) SELECT id, 'editor', true FROM auth.users WHERE email = 'atlas-mfa-check@example.invalid';
COMMIT;
SELECT 'qualification identity registered as Editor' AS result, (SELECT string_agg(r.role||':'||r.active, ', ' ORDER BY r.role) FROM public.careers_admin_users r) AS staff_register;
