-- READ-ONLY. Deterministic fingerprint of every Careers object (structure, owners, permissions, policies, triggers,
-- constraints, indexes, roles, memberships, default privileges). Function text is hashed with carriage returns removed
-- and lines are sorted in byte order, so the value does not depend on line endings or locale. Run with the default
-- search_path ("$user", public); the result reports it. Used before the rehearsal, before and after the permanent run.
SELECT md5(string_agg(x, E'\n' ORDER BY x COLLATE "C"))||' ('||count(*)||' lines)' AS fingerprint, current_setting('search_path') AS search_path, current_user FROM (
 WITH t AS (SELECT c.oid, c.relname FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='r' AND c.relname LIKE 'careers\_%')
 SELECT 'f public.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||') returns '||pg_get_function_result(p.oid)||' owner='||pg_get_userbyid(p.proowner)||' acl='||coalesce(p.proacl::text,'')||' definer='||p.prosecdef||' volatility='||p.provolatile::text||' config='||coalesce(p.proconfig::text,'')||' src='||md5(replace(p.prosrc, chr(13), '')) AS x
  FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname LIKE 'careers\_%'
 UNION ALL SELECT 't '||c.relname||' owner='||pg_get_userbyid(c.relowner)||' acl='||coalesce(c.relacl::text,'')||' rls='||c.relrowsecurity||' forced='||c.relforcerowsecurity FROM pg_class c WHERE c.oid IN (SELECT oid FROM t)
 UNION ALL SELECT 'c '||t.relname||' '||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' notnull='||a.attnotnull||' acl='||coalesce(a.attacl::text,'')||' default='||coalesce(pg_get_expr(d.adbin,d.adrelid),'')
  FROM pg_attribute a JOIN t ON t.oid=a.attrelid LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attnum>0 AND NOT a.attisdropped
 UNION ALL SELECT 'p '||t.relname||' '||p.polname||' '||p.polcmd::text||' '||p.polpermissive||' '||p.polroles::regrole[]::text||' using='||coalesce(pg_get_expr(p.polqual,p.polrelid),'')||' check='||coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'') FROM pg_policy p JOIN t ON t.oid=p.polrelid
 UNION ALL SELECT 'g '||t.relname||' '||g.tgname||' '||g.tgenabled::text||' '||pg_get_triggerdef(g.oid) FROM pg_trigger g JOIN t ON t.oid=g.tgrelid WHERE NOT g.tgisinternal
 UNION ALL SELECT 'k '||t.relname||' '||k.conname||' '||k.convalidated||' '||pg_get_constraintdef(k.oid) FROM pg_constraint k JOIN t ON t.oid=k.conrelid
 UNION ALL SELECT 'i '||t.relname||' '||i.indisvalid||' '||pg_get_indexdef(i.indexrelid) FROM pg_index i JOIN t ON t.oid=i.indrelid
 UNION ALL SELECT 'r '||r.rolname||' login='||r.rolcanlogin||' super='||r.rolsuper||' bypassrls='||r.rolbypassrls||' createrole='||r.rolcreaterole||' createdb='||r.rolcreatedb||' inherit='||r.rolinherit FROM pg_roles r WHERE r.rolname LIKE 'sync\_careers\_%' OR r.rolname IN ('anon','authenticated','service_role','authenticator','postgres')
 UNION ALL SELECT 'm '||m.roleid::regrole||' member='||m.member::regrole||' admin='||m.admin_option||' inherit='||m.inherit_option||' set='||m.set_option FROM pg_auth_members m
  WHERE m.roleid::regrole::text LIKE 'sync\_careers\_%' OR m.member::regrole::text LIKE 'sync\_careers\_%' OR m.roleid::regrole::text IN ('anon','authenticated','service_role')
 UNION ALL SELECT 'd '||d.defaclrole::regrole||' '||d.defaclnamespace::regnamespace||' '||d.defaclobjtype::text||' '||d.defaclacl::text FROM pg_default_acl d
 UNION ALL SELECT 'n public acl='||coalesce(n.nspacl::text,'') FROM pg_namespace n WHERE n.nspname='public'
) q;
