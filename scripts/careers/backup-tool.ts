// Offline recovery tool for the encrypted Careers backups. Reads files only; connects to nothing; prints no key.
// The key is taken from the environment variable CAREERS_BACKUP_KEY (base64, 32 bytes), never from the command line.
//   bun scripts/careers/backup-tool.ts open   <sealed file> <name, e.g. db/2027-01-31> <out.json>        decrypt an export or inventory
//   bun scripts/careers/backup-tool.ts check  <export.json>                                              consistency checks
//   bun scripts/careers/backup-tool.ts scrub  <export.json> <ledger.json> <out.json>                     MANDATORY before any restore:
//        applies the CURRENT erasure ledger (the "erasures" list of the newest inventory, or the live careers_erasure_log) to an older export
//   bun scripts/careers/backup-tool.ts cv     <sealed file> <document id> <out.pdf> <expected sha256>    decrypt one CV copy and verify it
import { readFileSync, writeFileSync } from 'node:fs';
import { exportProblems, openExport, scrubExport, unseal, type DbExport, type LedgerEntry } from '../../supabase/staged-functions/_shared/careers/backup.ts';
import { sha256Hex } from '../../supabase/staged-functions/_shared/careers/ports.ts';

const [cmd, ...a] = process.argv.slice(2), key = process.env['CAREERS_BACKUP_KEY'] ?? '';
const need = (n: number) => { if (a.length !== n) { console.error('wrong number of arguments; see the header of this file'); process.exit(2); } };
const fail = (m: string): never => { console.error(m); process.exit(1); };
if (cmd === 'open') {
  need(3); const sealed = new Uint8Array(readFileSync(a[0]!));
  if (a[1]!.startsWith('db/')) { const o = await openExport(key, a[1]!, sealed); if (!o) fail('could not be opened: wrong key, wrong name or damaged file'); writeFileSync(a[2]!, JSON.stringify(o!.export)); console.log(`export of ${o!.export.created_at}, ${Object.values(o!.export.counts).reduce((x, y) => x + y, 0)} rows, sha256 ${o!.sha256}`); }
  else { const plain = await unseal(key, a[1]!, sealed); if (!plain) fail('could not be opened: wrong key, wrong name or damaged file'); writeFileSync(a[2]!, plain!); console.log(`${plain!.length} bytes`); }
} else if (cmd === 'check') {
  need(1); const problems = exportProblems(JSON.parse(readFileSync(a[0]!, 'utf8')) as DbExport);
  console.log(problems.length ? `PROBLEMS: ${problems.join(', ')}` : 'consistent'); process.exit(problems.length ? 1 : 0);
} else if (cmd === 'scrub') {
  need(3); const exp = JSON.parse(readFileSync(a[0]!, 'utf8')) as DbExport, raw = JSON.parse(readFileSync(a[1]!, 'utf8')) as { erasures?: LedgerEntry[] } | LedgerEntry[];
  const ledger = Array.isArray(raw) ? raw : raw.erasures ?? fail('the ledger file has no "erasures" list');
  const r = scrubExport(exp, ledger as LedgerEntry[]), problems = exportProblems(r.export);
  if (problems.length) fail(`the scrubbed export is inconsistent and was NOT written: ${problems.join(', ')}`);
  writeFileSync(a[2]!, JSON.stringify(r.export)); console.log(`erasures applied: ${r.applications} applications and ${r.candidates} candidates anonymized that the export still held; ${ledger.length} ledger entries carried forward`);
} else if (cmd === 'cv') {
  need(4); const plain = await unseal(key, a[1]!, new Uint8Array(readFileSync(a[0]!)));
  if (!plain || (await sha256Hex(plain)) !== a[3]) fail('the copy could not be opened or does not match the recorded checksum; nothing was written');
  writeFileSync(a[2]!, plain!); console.log(`${plain!.length} bytes, checksum verified`);
} else { console.error('commands: open, check, scrub, cv'); process.exit(2); }
