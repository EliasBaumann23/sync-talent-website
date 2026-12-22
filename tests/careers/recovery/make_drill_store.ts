// LOCAL ONLY. Fills a directory that stands in for the backup store with what the hosted store holds after a backup
// run: the encrypted export of the local test database (db/<day>) and one encrypted record per erasure (erasure/...).
//   bun tests/careers/recovery/make_drill_store.ts <directory>        key: CAREERS_BACKUP_KEY; DRILL_SKIP_RECORDS=1 leaves the records out
import { erasureRecords, exportName, readExport, recordKey, sealExport } from '../../../supabase/staged-functions/_shared/careers/backup.ts';
import type { ErasureRecord } from '../../../supabase/staged-functions/_shared/careers/erasure.ts';
import type { Db } from '../../../supabase/staged-functions/_shared/careers/ports.ts';
import { dirStore } from '../../../scripts/careers/dir-store.ts';

const dir = process.argv[2] ?? '', key = process.env['CAREERS_BACKUP_KEY'] ?? '';
if (!dir || !key) { console.error('directory and CAREERS_BACKUP_KEY are required'); process.exit(2); }
const sql = (q: string) => { const r = Bun.spawnSync(['psql', '-h', process.env['CAREERS_DB_DIR'] ?? '/tmp/careers-sql', '-p', process.env['CAREERS_DB_PORT'] ?? '5499', '-U', 'postgres', '-d', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1', '-c', q]); if (r.exitCode !== 0) throw new Error(r.stderr.toString().slice(0, 300)); return r.stdout.toString().trim(); };
const db = { rpc: async () => JSON.parse(sql('set role service_role; select public.careers_export_snapshot()')) } as unknown as Db;
const exp = await readExport({ db }), store = dirStore(dir), name = exportName(exp.created_at.slice(0, 10));
await store.put(name, (await sealExport(key, name, exp)).sealed);
let records = 0;
if (process.env['DRILL_SKIP_RECORDS'] !== '1') for (const e of (exp.tables['careers_erasure_log'] ?? []) as unknown as ErasureRecord[]) { if (!recordKey(e)) continue; await erasureRecords(store, key)!.record(e); records += 1; }
console.log(`${name}: ${Object.values(exp.counts).reduce((a, b) => a + b, 0)} rows; ${records} erasure records`);
