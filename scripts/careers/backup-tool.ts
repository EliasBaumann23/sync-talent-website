// Recovery tool for the encrypted Careers backups. Prints no key and writes nothing to the backup store.
// The key comes from the environment variable CAREERS_BACKUP_KEY (base64, 32 bytes), never from the command line.
// Commands that read the backup store (list, fetch, ledger) use CAREERS_R2_ENDPOINT, CAREERS_R2_BUCKET,
// CAREERS_R2_ACCESS_KEY_ID and CAREERS_R2_SECRET_ACCESS_KEY (a read-only token is enough). For the recovery DRILL
// only, CAREERS_RECOVERY_DRILL_DIR names a local directory that stands in for the store.
//
// A recovery, in this order (docs/careers/backup-and-recovery.md, section 6):
//   list   db/                                             the stored exports, newest last
//   fetch  db/2027-01-31 <sealed file>                     download one object as it is stored
//   open   <sealed file> db/2027-01-31 <export.json>       decrypt it
//   check  <export.json>                                   consistency of the export
//   ledger <export.json> <ledger.json> <notices>           ALL erasure records from the store. Complete or nothing:
//                                                          if the store cannot prove completeness, no file is written.
//                                                          <notices> is MANDATORY: a text file holding every message
//                                                          "Careers: erasure without backup record" from the team
//                                                          mailbox (saved or pasted, any order), or the exact word
//                                                          NONE-RECEIVED after the mailbox was searched and holds none.
//                                                          An erasure made during a backup outage is known only from
//                                                          its message until the store has the record.
//   scrub  <export.json> <ledger.json> <clean.json>        MANDATORY: applies every erasure to the export
//   sql    <clean.json> <load.sql> <enable-access.sql>     only for a scrubbed export: the load script and the
//                                                          script that opens staff access and the public list afterwards
//   cv     <sealed file> <document id> <out.pdf> <sha256>  decrypt one CV copy and verify it
import { randomBytes } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { EXPORT_TABLES, exportProblems, LedgerIncomplete, openExport, recoveryLedger, recoveryProblems, scrubExport, unseal, type BackupStore, type DbExport, type RecoveryLedger } from '../../supabase/staged-functions/_shared/careers/backup.ts';
import { sha256Hex } from '../../supabase/staged-functions/_shared/careers/ports.ts';
import { parseNotices } from '../../supabase/staged-functions/_shared/careers/notice.ts';
import { r2Configured, r2Store } from '../../supabase/staged-functions/_shared/careers/s3.ts';
import { dirStore } from './dir-store.ts';

const [cmd, ...a] = process.argv.slice(2), env = process.env, key = env['CAREERS_BACKUP_KEY'] ?? '';
const need = (n: number) => { if (a.length !== n) { console.error('wrong number of arguments; see the header of this file'); process.exit(2); } };
const fail = (m: string): never => { console.error(m); process.exit(1); };
const json = <T,>(file: string): T => { try { return JSON.parse(readFileSync(file, 'utf8')) as T; } catch { return fail(`${file} cannot be read`); } };
function store(): BackupStore {
  if (env['CAREERS_RECOVERY_DRILL_DIR']) { console.error('DRILL: a local directory stands in for the backup store'); return dirStore(env['CAREERS_RECOVERY_DRILL_DIR']); }
  const c = { endpoint: (env['CAREERS_R2_ENDPOINT'] ?? '').replace(/\/+$/, ''), bucket: env['CAREERS_R2_BUCKET'] ?? '', accessKeyId: env['CAREERS_R2_ACCESS_KEY_ID'] ?? '', secretAccessKey: env['CAREERS_R2_SECRET_ACCESS_KEY'] ?? '' };
  return r2Configured(c) ? r2Store(c) : fail('the backup store is not configured in the environment (CAREERS_R2_*)');
}

if (cmd === 'list') {
  need(1); let keys: string[] = []; try { keys = (await store().list(a[0]!)).sort(); } catch { fail('the backup store did not answer; nothing is known about its content'); }
  console.log(keys.join('\n'));
} else if (cmd === 'fetch') {
  need(2); let bytes: Uint8Array | null = null; try { bytes = await store().get(a[0]!); } catch { fail('the backup store did not answer'); }
  if (!bytes) fail('no such object'); writeFileSync(a[1]!, bytes!); console.log(`${bytes!.length} bytes`);
} else if (cmd === 'open') {
  need(3); const sealed = new Uint8Array(readFileSync(a[0]!));
  if (a[1]!.startsWith('db/')) { const o = await openExport(key, a[1]!, sealed); if (!o) fail('could not be opened: wrong key, wrong name or damaged file'); writeFileSync(a[2]!, JSON.stringify(o!.export)); console.log(`export of ${o!.export.created_at}, ${Object.values(o!.export.counts).reduce((x, y) => x + y, 0)} rows, sha256 ${o!.sha256}`); }
  else { const plain = await unseal(key, a[1]!, sealed); if (!plain) fail('could not be opened: wrong key, wrong name or damaged file'); writeFileSync(a[2]!, plain!); console.log(`${plain!.length} bytes`); }
} else if (cmd === 'check') {
  need(1); const problems = exportProblems(json<DbExport>(a[0]!));
  console.log(problems.length ? `PROBLEMS: ${problems.join(', ')}` : 'consistent'); process.exit(problems.length ? 1 : 0);
} else if (cmd === 'ledger') {
  if (a.length !== 3) fail('RECOVERY MUST NOT CONTINUE. No ledger file was written: the statement about emergency erasure notices is missing. Give a file with every message "Careers: erasure without backup record" from the team mailbox, or NONE-RECEIVED after searching the mailbox.');
  const exp = json<DbExport>(a[0]!);
  let emergency: 'none_received' | ReturnType<typeof parseNotices> = 'none_received';
  if (a[2] !== 'NONE-RECEIVED') {
    let text = ''; try { text = readFileSync(a[2]!, 'utf8'); } catch { fail(`RECOVERY MUST NOT CONTINUE. No ledger file was written: ${a[2]} cannot be read`); }
    try { emergency = parseNotices(text); } catch (e) { fail(`RECOVERY MUST NOT CONTINUE. No ledger file was written: ${e instanceof Error ? e.message : 'the notices could not be read'}`); }
    if (emergency.length === 0) fail('RECOVERY MUST NOT CONTINUE. No ledger file was written: the notices file holds no erasure notice. If the mailbox holds none, say NONE-RECEIVED.');
  }
  try { const l = await recoveryLedger(store(), key, exp, emergency); writeFileSync(a[1]!, JSON.stringify(l)); console.log(`complete: ${l.records} erasure records (${l.emergency.declared === 'none_received' ? 'no emergency notice, as stated' : `${l.emergency.notices} emergency notices given, ${l.emergency.added} not yet in the store`}), listed ${l.listed_at}, for the export of ${l.for_export}`); }
  catch (e) { fail(`RECOVERY MUST NOT CONTINUE. The erasure ledger is not proven complete and no ledger file was written: ${e instanceof LedgerIncomplete ? e.message : 'the records could not be read'}`); }
} else if (cmd === 'scrub') {
  need(3); const exp = json<DbExport>(a[0]!), ledger = json<RecoveryLedger>(a[1]!);
  const before = [...exportProblems(exp), ...recoveryProblems(exp, ledger)];
  if (before.length) fail(`RECOVERY MUST NOT CONTINUE. Nothing was written: ${before.join('; ')}`);
  const r = scrubExport(exp, ledger.erasures, ledger), problems = exportProblems(r.export);
  if (problems.length) fail(`the scrubbed export is inconsistent and was NOT written: ${problems.join(', ')}`);
  writeFileSync(a[2]!, JSON.stringify(r.export)); console.log(`erasures applied: ${r.applications} applications and ${r.candidates} candidates anonymized that the export still held; ${ledger.records} erasure records carried forward`);
} else if (cmd === 'sql') {
  need(3); const exp = json<DbExport>(a[0]!);
  if (!exp.scrubbed || typeof exp.scrubbed.ledger_listed_at !== 'string') fail('RECOVERY MUST NOT CONTINUE. This export was not scrubbed with a complete erasure ledger (run "ledger", then "scrub"). Nothing was written.');
  const problems = exportProblems(exp); if (problems.length) fail(`the export is inconsistent; nothing was written: ${problems.join(', ')}`);
  const { load, enable } = loadScripts(exp); writeFileSync(a[1]!, load); writeFileSync(a[2]!, enable);
  console.log(`load script: ${Object.values(exp.counts).reduce((x, y) => x + y, 0)} rows in ${EXPORT_TABLES.length} tables; staff access and the public list stay closed until ${a[2]} is executed`);
} else if (cmd === 'cv') {
  need(4); const plain = await unseal(key, a[1]!, new Uint8Array(readFileSync(a[0]!)));
  if (!plain || (await sha256Hex(plain)) !== a[3]) fail('the copy could not be opened or does not match the recorded checksum; nothing was written');
  writeFileSync(a[2]!, plain!); console.log(`${plain!.length} bytes, checksum verified`);
} else { console.error('commands: list, fetch, open, check, ledger, scrub, sql, cv'); process.exit(2); }

/** Two SQL scripts for an EMPTY database built from the same migrations. The load runs in one transaction with the
 *  record rules suspended for that transaction only (the rows are history, not new actions), checks itself before it
 *  commits, and leaves every staff member inactive and the public list empty. The second script opens both. */
function loadScripts(exp: DbExport): { load: string; enable: string } {
  const tag = `x${randomBytes(8).toString('hex')}`, q = (v: unknown) => { const t = JSON.stringify(v); if (t.includes(`$${tag}$`)) throw new Error('quote tag collision'); return `$${tag}$${t}$${tag}$::jsonb`; };
  const lit = (v: string) => `'${v.replace(/'/g, "''")}'`;
  const staff = exp.tables['careers_admin_users'] ?? [], active = staff.filter((r) => r['active'] === true).map((r) => String(r['user_id']));
  const tables = EXPORT_TABLES.map(([t]) => t).filter((t) => t !== 'careers_public_positions');
  const rows = (t: string) => (t === 'careers_admin_users' ? staff.map((r) => ({ ...r, active: false })) : exp.tables[t] ?? []);
  const loader = `CREATE FUNCTION pg_temp.load(t text, j jsonb) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE cols text; names text[]; extra text; n bigint; BEGIN
 SELECT string_agg(quote_ident(attname), ',' ORDER BY attnum), array_agg(attname::text) INTO cols, names FROM pg_attribute WHERE attrelid = ('public.'||t)::regclass AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
 SELECT string_agg(k, ',') INTO extra FROM (SELECT DISTINCT jsonb_object_keys(e) AS k FROM jsonb_array_elements(j) AS e) q WHERE k <> ALL(names);
 IF extra IS NOT NULL THEN RAISE EXCEPTION 'RECOVERY_STOPPED the export has columns that table % does not have: %', t, extra; END IF;
 IF EXISTS (SELECT 1 FROM jsonb_array_elements(j) AS e, unnest(names) AS c WHERE NOT e ? c) THEN RAISE EXCEPTION 'RECOVERY_STOPPED table % has columns that the export does not have', t; END IF;
 EXECUTE format('INSERT INTO public.%I (%s) OVERRIDING SYSTEM VALUE SELECT %s FROM jsonb_populate_recordset(NULL::public.%I, $1)', t, cols, cols, t) USING j;
 GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END $f$;`;
  const load = [`-- GENERATED by backup-tool.ts for the export of ${exp.created_at}, scrubbed with the erasure ledger listed ${exp.scrubbed!.ledger_listed_at} (${exp.scrubbed!.records} records).`,
    '-- Target: an EMPTY database built from the same migrations, native applications switched off. One transaction: any',
    '-- failed check rolls everything back. Afterwards nobody has staff access and the public list is empty.',
    'BEGIN;', "SET LOCAL lock_timeout = '10s';", loader,
    `DO $$ DECLARE t text; n bigint; BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'RECOVERY_STOPPED native applications are switched on'; END IF;
 FOREACH t IN ARRAY ARRAY[${[...tables.filter((t) => t !== 'careers_retention_settings'), 'careers_public_positions', 'careers_upload_intents', 'careers_download_grants'].map(lit).join(',')}] LOOP
  IF to_regclass('public.'||t) IS NULL THEN RAISE EXCEPTION 'RECOVERY_STOPPED table % does not exist: the migrations are not installed', t; END IF;
  EXECUTE format('SELECT count(*) FROM public.%I', t) INTO n; IF n <> 0 THEN RAISE EXCEPTION 'RECOVERY_STOPPED table % is not empty (% rows): this is not a fresh database', t, n; END IF;
 END LOOP;
END $$;`,
    'SET LOCAL session_replication_role = replica;   -- for this transaction only',
    'DELETE FROM public.careers_retention_settings;   -- the settings row created by the migrations is replaced by the exported one',
    ...tables.map((t) => `DO $$ BEGIN IF pg_temp.load(${lit(t)}, ${q(rows(t))}) <> ${rows(t).length} THEN RAISE EXCEPTION 'RECOVERY_STOPPED row count of ${t}'; END IF; END $$;`),
    'SET LOCAL session_replication_role = origin;',
    `DO $$ DECLARE r record; n bigint; BEGIN
 -- every link of every loaded row points at an existing row (this also proves that the staff sign-in identities exist)
 FOR r IN SELECT c.conrelid::regclass AS child, a.attname AS col, c.confrelid::regclass AS parent, fa.attname AS pcol FROM pg_constraint AS c
   JOIN pg_attribute AS a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1] JOIN pg_attribute AS fa ON fa.attrelid = c.confrelid AND fa.attnum = c.confkey[1]
   WHERE c.contype = 'f' AND c.connamespace = 'public'::regnamespace AND c.conrelid::regclass::text LIKE 'careers\\_%' AND array_length(c.conkey, 1) = 1 LOOP
  EXECUTE format('SELECT count(*) FROM %s AS c WHERE c.%I IS NOT NULL AND NOT EXISTS (SELECT 1 FROM %s AS p WHERE p.%I = c.%I)', r.child, r.col, r.parent, r.pcol, r.col) INTO n;
  IF n <> 0 THEN RAISE EXCEPTION 'RECOVERY_STOPPED % rows of %.% point at a missing row of % (staff sign-in identities must be recreated with their original ids first)', n, r.child, r.col, r.parent; END IF;
 END LOOP;
 IF EXISTS (SELECT 1 FROM public.careers_erasure_log AS e JOIN public.careers_applications AS a ON a.id = e.application_id WHERE e.scope IN ('anonymized','full') AND a.anonymized_at IS NULL) THEN RAISE EXCEPTION 'RECOVERY_STOPPED an erased application is not anonymized'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_erasure_log AS e JOIN public.careers_candidates AS c ON c.id = e.candidate_id WHERE e.scope = 'full' AND c.anonymized_at IS NULL) THEN RAISE EXCEPTION 'RECOVERY_STOPPED an erased person is not anonymized'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_applications WHERE anonymized_at IS NOT NULL AND (submitted_first_name IS NOT NULL OR submitted_last_name IS NOT NULL OR submitted_email IS NOT NULL OR submitted_phone IS NOT NULL OR comments IS NOT NULL)) THEN RAISE EXCEPTION 'RECOVERY_STOPPED an anonymized application carries personal data'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_application_documents AS d JOIN public.careers_applications AS a ON a.id = d.application_id WHERE a.anonymized_at IS NOT NULL AND d.deleted_at IS NULL) THEN RAISE EXCEPTION 'RECOVERY_STOPPED an anonymized application has a live document'; END IF;
 IF (SELECT count(*) FROM public.careers_erasure_log) < ${exp.scrubbed!.records} THEN RAISE EXCEPTION 'RECOVERY_STOPPED the erasure ledger is shorter than the records it was scrubbed with'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users WHERE active) OR EXISTS (SELECT 1 FROM public.careers_public_positions) THEN RAISE EXCEPTION 'RECOVERY_STOPPED access is open before verification'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'RECOVERY_STOPPED native applications are switched on'; END IF;
END $$;`,
    'COMMIT;', `SELECT 'loaded' AS result, ${tables.map((t) => `(SELECT count(*) FROM public.${t}) AS ${t.replace('careers_', '')}`).join(', ')};`, ''].join('\n');
  const enable = [`-- GENERATED. Run ONLY after the restored system passed its checks (documents restored and verified, erasures confirmed).`,
    '-- Opens staff access for the people who had it, and restores the public vacancy list. One transaction.',
    'BEGIN;', "SET LOCAL lock_timeout = '10s';", loader,
    `DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_admin_users WHERE active) OR EXISTS (SELECT 1 FROM public.careers_public_positions) THEN RAISE EXCEPTION 'RECOVERY_STOPPED access is already open'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_application_documents AS d JOIN public.careers_applications AS a ON a.id = d.application_id WHERE a.anonymized_at IS NOT NULL AND d.deleted_at IS NULL) THEN RAISE EXCEPTION 'RECOVERY_STOPPED an anonymized application has a live document'; END IF;
END $$;`,
    'SET LOCAL session_replication_role = replica;',
    `DO $$ BEGIN IF pg_temp.load('careers_public_positions', ${q(exp.tables['careers_public_positions'] ?? [])}) <> ${(exp.tables['careers_public_positions'] ?? []).length} THEN RAISE EXCEPTION 'RECOVERY_STOPPED row count of the public list'; END IF; END $$;`,
    `UPDATE public.careers_admin_users SET active = true WHERE user_id::text = ANY (ARRAY[${active.map(lit).join(',')}]::text[]);`,
    'SET LOCAL session_replication_role = origin;',
    `DO $$ BEGIN
 IF (SELECT count(*) FROM public.careers_admin_users WHERE active) <> ${active.length} THEN RAISE EXCEPTION 'RECOVERY_STOPPED staff count'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_public_positions AS p WHERE NOT EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.slug = p.slug AND j.status = 'active') OR left(p.slug, 16) = 'acceptance-test-') THEN RAISE EXCEPTION 'RECOVERY_STOPPED the public list holds a vacancy that is not active'; END IF;
END $$;`,
    'COMMIT;', "SELECT 'access enabled' AS result, (SELECT count(*) FROM public.careers_admin_users WHERE active) AS active_staff, (SELECT count(*) FROM public.careers_public_positions) AS public_vacancies;", ''].join('\n');
  return { load, enable };
}
