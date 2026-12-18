-- HOSTED ROLLBACK REHEARSAL of Migration C revision 2. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Never commits: there is no COMMIT in this script, the last statement always raises REHEARSAL_RESULT, and a ROLLBACK
-- follows it. Fictional data only. Existing triggers and row security are never switched off.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '170s';
CREATE TEMP TABLE res(i serial, t text, ok boolean, note text) ON COMMIT DROP;
CREATE TEMP TABLE ids(k text PRIMARY KEY, v text) ON COMMIT DROP;
-- Deterministic fingerprint: one line per object, function text with carriage returns removed, byte-order sorting.
CREATE FUNCTION pg_temp.fpl() RETURNS SETOF text LANGUAGE sql AS $f$
@@FINGERPRINT_LINES@@
$f$;
CREATE FUNCTION pg_temp.fp() RETURNS text LANGUAGE sql AS $f$ SELECT md5(string_agg(x, E'\n' ORDER BY x COLLATE "C"))||' ('||count(*)||' lines)' FROM pg_temp.fpl() AS x $f$;
CREATE TEMP TABLE fp_pre ON COMMIT DROP AS SELECT x FROM pg_temp.fpl() AS x;
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '@@FPRE@@'), ('vac0', '@@VACANCY@@'), ('sp', current_setting('search_path')),
 ('A','@@ADMIN@@'), ('E','@@EDITOR@@'), ('O','@@OUTSIDER@@'), ('L','@@LEAVER@@');
-- Refuse to start on an unexpected state (nothing has been written yet).
DO $$ BEGIN
 IF (SELECT count(*) FROM auth.users u JOIN ids i ON i.v = u.id::text WHERE i.k IN ('A','E','O','L')) <> 4 THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED the four temporary identities do not exist'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN ids i ON i.v = r.user_id::text) THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a temporary identity already holds a Careers role'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a rehearsal vacancy already exists'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.careers_jobs'::regclass AND attname='application_method') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration B is not installed'; END IF;
 IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.careers_upload_intents'::regclass AND attname='token_sha256') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration C is already installed'; END IF;
 IF (SELECT v FROM ids WHERE k='fp0') <> (SELECT v FROM ids WHERE k='fpre') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED fingerprint % differs from the accepted baseline', (SELECT v FROM ids WHERE k='fp0'); END IF;
END $$;
