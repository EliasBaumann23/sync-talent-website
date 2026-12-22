-- READ-ONLY post-check of Migration G. Run after the permanent execution, then run migration-b-fingerprint.sql:
-- its value must equal "with enforcement" of the hosted rehearsal.
SELECT position('aal2' in pg_get_functiondef(p.oid)) > 0 AS two_step_enforced, pg_get_userbyid(p.proowner) AS owner, p.prosecdef AS definer,
 has_function_privilege('authenticated', p.oid, 'execute') AS signed_in_may_call, has_function_privilege('anon', p.oid, 'execute') AS anonymous_may_call,
 NOT EXISTS (SELECT 1 FROM pg_auth_members m WHERE m.roleid = 'sync_careers_role_reader'::regrole AND (m.inherit_option OR m.set_option)) AS no_temporary_membership,
 (SELECT count(*) FROM public.careers_admin_users r WHERE r.active) AS active_staff,
 (SELECT count(*) FROM public.careers_admin_users r WHERE r.active AND NOT EXISTS (SELECT 1 FROM auth.mfa_factors f WHERE f.user_id = r.user_id AND f.factor_type = 'totp' AND f.status = 'verified')) AS staff_without_authenticator
FROM pg_proc p WHERE p.oid = 'public.careers_role()'::regprocedure;
-- Expected: true, sync_careers_role_reader, true, true, anonymous_may_call as before the migration (the fingerprint covers it), true, 1, 0.
