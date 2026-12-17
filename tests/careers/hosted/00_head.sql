-- HOSTED ROLLBACK REHEARSAL of Migration A revision 4. Never commits: there is no COMMIT in this script, the last
-- statement always raises REHEARSAL_RESULT, and a ROLLBACK follows it. Fictional data only.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '170s';
CREATE TEMP TABLE res(i serial, t text, ok boolean, note text) ON COMMIT DROP;
CREATE TEMP TABLE ids(k text PRIMARY KEY, v text) ON COMMIT DROP;
-- Fingerprint of everything that exists before Migration A (structure, owners, grants, policies, triggers, roles).
CREATE FUNCTION pg_temp.fp(tn text[], fn text[], roles boolean) RETURNS text LANGUAGE sql AS $f$
 WITH t AS (SELECT c.oid FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname = ANY(tn))
 SELECT md5(string_agg(x, E'\n' ORDER BY x)) FROM (
  SELECT 'f '||p.oid::regprocedure||' '||pg_get_userbyid(p.proowner)||' '||coalesce(p.proacl::text,'')||' '||p.prosecdef||' '||coalesce(p.proconfig::text,'')||' '||md5(p.prosrc) AS x FROM pg_proc p
   WHERE p.pronamespace='public'::regnamespace AND p.proname = ANY(fn)
  UNION ALL SELECT 't '||c.relname||' '||pg_get_userbyid(c.relowner)||' '||coalesce(c.relacl::text,'')||' '||c.relrowsecurity||c.relforcerowsecurity FROM pg_class c WHERE c.oid IN (SELECT oid FROM t)
  UNION ALL SELECT 'c '||a.attrelid::regclass||' '||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' '||a.attnotnull||' '||coalesce(a.attacl::text,'')||' '||coalesce(pg_get_expr(d.adbin,d.adrelid),'')
   FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attrelid IN (SELECT oid FROM t) AND a.attnum>0 AND NOT a.attisdropped
  UNION ALL SELECT 'p '||p.polrelid::regclass||' '||p.polname||' '||p.polcmd::text||' '||p.polroles::regrole[]::text||' '||coalesce(pg_get_expr(p.polqual,p.polrelid),'')||' '||coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'') FROM pg_policy p WHERE p.polrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'g '||g.tgrelid::regclass||' '||g.tgname||' '||g.tgenabled::text||' '||pg_get_triggerdef(g.oid) FROM pg_trigger g WHERE g.tgrelid IN (SELECT oid FROM t) AND NOT g.tgisinternal
  UNION ALL SELECT 'k '||k.conrelid::regclass||' '||k.conname||' '||pg_get_constraintdef(k.oid) FROM pg_constraint k WHERE k.conrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'i '||pg_get_indexdef(i.indexrelid) FROM pg_index i WHERE i.indrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'r '||r.rolname||r.rolcanlogin||r.rolsuper||r.rolbypassrls||r.rolcreaterole||r.rolcreatedb||r.rolinherit FROM pg_roles r WHERE roles AND r.rolname IN ('sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer','anon','authenticated','service_role','authenticator','postgres')
  UNION ALL SELECT 'm '||m.roleid::regrole||' '||m.member::regrole||' '||m.admin_option||m.inherit_option||m.set_option FROM pg_auth_members m
   WHERE roles AND m.roleid::regrole::text IN ('sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer','anon','authenticated','service_role')
  UNION ALL SELECT 'd '||d.defaclrole::regrole||' '||d.defaclnamespace::regnamespace||' '||d.defaclobjtype::text||' '||d.defaclacl::text FROM pg_default_acl d WHERE roles
 ) q $f$;
CREATE FUNCTION pg_temp.fp0() RETURNS text LANGUAGE sql AS $f$ SELECT pg_temp.fp(ARRAY['careers_admin_users','careers_clients','careers_job_events','careers_jobs','careers_public_positions'],
 ARRAY['careers_public_jobs','careers_public_payload','careers_role','careers_sync_public_and_audit','careers_touch','careers_validate_job'], true) $f$;
INSERT INTO ids VALUES ('fp0', pg_temp.fp0()), ('nsacl0', (SELECT coalesce(nspacl::text,'') FROM pg_namespace WHERE nspname='public'));
-- ===== MIGRATION A REVISION 4, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
