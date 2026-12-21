// A backup store kept in a local directory. For the recovery DRILL and the local tests only: it stands in for
// Cloudflare R2 so that the recovery procedure can be exercised end to end without the real store.
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import type { BackupStore } from '../../supabase/staged-functions/_shared/careers/backup.ts';

export function dirStore(dir: string): BackupStore {
  const walk = (d: string, prefix: string): string[] => (existsSync(d) ? readdirSync(d).flatMap((n) => (statSync(join(d, n)).isDirectory() ? walk(join(d, n), `${prefix}${n}/`) : [`${prefix}${n}`])) : []);
  const up = () => { if (existsSync(join(dir, 'DOWN'))) throw new Error('backup store unavailable (drill)'); };
  return {
    async put(key, bytes) { up(); mkdirSync(dirname(join(dir, key)), { recursive: true }); writeFileSync(join(dir, key), bytes); },
    async get(key) { up(); return existsSync(join(dir, key)) ? new Uint8Array(readFileSync(join(dir, key))) : null; },
    async remove(key) { up(); rmSync(join(dir, key), { force: true }); },
    async list(prefix) { up(); return walk(dir, '').filter((k) => k.startsWith(prefix) && k !== 'DOWN').sort(); },
  };
}
