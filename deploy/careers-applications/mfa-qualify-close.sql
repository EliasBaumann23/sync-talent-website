-- HOSTED QUALIFICATION of two-step enforcement, step 4 of 4, and its emergency stop. Never refuses.
-- Removes the temporary identity from the staff register. "mfa-qualify.ts finish" then deletes the identity itself.
BEGIN;
SET LOCAL lock_timeout = '5s';
DELETE FROM public.careers_admin_users r USING auth.users u WHERE u.id = r.user_id AND u.email LIKE 'atlas-mfa-check%@example.invalid';
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-mfa-check%@example.invalid') THEN RAISE EXCEPTION 'A temporary staff registration remains'; END IF;
END $$;
COMMIT;
SELECT 'qualification identity removed from the staff register' AS result, (SELECT string_agg(r.role||':'||r.active, ', ' ORDER BY r.role) FROM public.careers_admin_users r) AS staff_register, public.careers_native_applications_enabled() AS applications_on;
