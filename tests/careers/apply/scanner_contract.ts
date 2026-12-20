// Focused test of the Stage 4.2B review corrections in the staged backend (ATLAS-SCN-01, -03, -04, caller address,
// reuse of stored results). No database, no network: the database, file store and transport are stand-ins [MOCK].
//   bun run tests/careers/apply/scanner_contract.ts
import { createHash, randomUUID } from 'node:crypto';
import { limitIdentity, trustedCallerAddress } from '../../../supabase/staged-functions/_shared/careers/address.ts';
import { DOCUMENT_LEASE_MS, FUNCTION_BUDGET_MS, SCAN_LOCK_SECONDS, inspectPendingDocuments } from '../../../supabase/staged-functions/_shared/careers/housekeeping.ts';
import type { Db, Store } from '../../../supabase/staged-functions/_shared/careers/ports.ts';
import * as S from '../../../supabase/staged-functions/_shared/careers/scanner.ts';

const results: Array<[string, boolean, string]> = [];
const eq = (a: unknown, b: unknown, what: string) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${what}: got ${JSON.stringify(a)}, expected ${JSON.stringify(b)}`); };
async function check(name: string, fn: () => Promise<void> | void) { try { await fn(); results.push([name, true, '']); } catch (e) { results.push([name, false, (e as Error).message]); } }

const NOW = Date.parse('2026-12-19T12:00:00Z'), iso = (ms: number) => new Date(ms).toISOString().replace(/\.\d+Z$/, 'Z'), H = 3600_000;
const bytes = new TextEncoder().encode('%PDF-1.4 fictional'), sha = createHash('sha256').update(bytes).digest('hex');
const req: S.InspectionRequest = { request_id: randomUUID(), document_id: randomUUID(), sha256: sha, size_bytes: bytes.length, bytes };
type J = Record<string, unknown>;
const good = (over: J = {}, pdf: J = {}, scan: J = {}, sig: J | null = {}): J => ({ request_id: req.request_id, document_id: req.document_id, sha256: sha, size_bytes: bytes.length, processed_at: iso(NOW), policy_version: '1.1.0', retryable: false,
  pdf_inspection: { result: 'passed', engine: 'sync-pdf-policy/1.1.0 qpdf/12.2.0 pikepdf/10.18.5', reasons: [], ...pdf },
  malware_scan: { result: 'clean', engine: 'ClamAV/1.5.5', ...(sig ? { signatures: { version: '28215', built_at: iso(NOW - 19 * H), age_hours: 19, ...sig } } : {}), ...scan }, ...over });
const p = (raw: unknown) => { const c = S.parseInspectionResponse(raw, req, NOW); return `${c.inspection}|${c.scan}`; };

await check('C01 a complete, consistent answer is accepted; the recorded engines name policy and signature versions', () => {
  eq(S.parseInspectionResponse(good(), req, NOW), { inspection: 'passed', inspectionEngine: 'sync-pdf-policy/1.1.0 qpdf/12.2.0 pikepdf/10.18.5', scan: 'clean', scanEngine: 'ClamAV/1.5.5/28215' }, 'accepted');
  eq(p(good({}, { result: 'rejected', reasons: ['javascript', 'embedded_file'] })), 'rejected|clean', 'a rejection with reasons');
  eq(p(good({ retryable: true }, { result: 'error', reasons: ['inspection_timeout'] })), 'error|clean', 'one half failed, stated as retryable');
});
await check('C02 policy version: an answer from any other policy version, or without one, is refused entirely', () => {
  for (const [name, raw] of [['older policy', good({ policy_version: '1.0.0' })], ['newer policy', good({ policy_version: '1.2.0' })], ['missing', good({ policy_version: undefined })], ['not text', good({ policy_version: 1.1 })]] as Array<[string, J]>) eq(p(raw), 'error|error', name);
  eq(p(good({}, { engine: 'sync-pdf-policy/1.0.0 qpdf/12.2.0' })), 'error|clean', 'engine text names another policy version');
  eq(p(good({}, { engine: 'other-inspector/1.1.0' })), 'error|clean', 'another inspector');
});
await check('C03 signature age is calculated here from the build time; the service\'s own figure cannot make old signatures look fresh', () => {
  eq(p(good({}, {}, {}, { built_at: iso(NOW - 47.9 * H), age_hours: 47.9 })), 'passed|clean', '47.9 hours');
  const refused: Array<[string, J | null]> = [['built 49 h ago, service says 2 h', { built_at: iso(NOW - 49 * H), age_hours: 2 }], ['built 49 h ago, service says 49 h', { built_at: iso(NOW - 49 * H), age_hours: 49 }],
    ['built 30 h ago, service says 3 h (figures disagree)', { built_at: iso(NOW - 30 * H), age_hours: 3 }], ['no build time', { built_at: undefined }], ['unreadable build time', { built_at: 'yesterday' }], ['build time as a number', { built_at: NOW - H }],
    ['build time without time zone', { built_at: '2026-12-18T17:00:00' }], ['built one hour in the future', { built_at: iso(NOW + H), age_hours: 0 }], ['no age figure', { age_hours: undefined }], ['age not a number', { age_hours: '19' }], ['negative age', { age_hours: -1 }],
    ['no version', { version: undefined }], ['version not a number', { version: 'latest' }], ['no signature information at all', null]];
  for (const [name, sig] of refused) eq(p(good({}, {}, {}, sig)), 'passed|error', name);
  eq(p(good({}, {}, { result: 'infected' }, { built_at: iso(NOW - 90 * H), age_hours: 90 })), 'passed|infected', 'a detection stands whatever the signature age');
});
await check('C04 consistency: results that contradict their own details are not accepted', () => {
  const cases: Array<[string, J, string]> = [['passed with reasons', good({}, { reasons: ['javascript'] }), 'error|clean'], ['passed without a reasons list', good({}, { reasons: undefined }), 'error|clean'],
    ['rejected without a reason', good({}, { result: 'rejected', reasons: [] }), 'error|clean'], ['reasons that are not codes', good({}, { result: 'rejected', reasons: ['<script>alert(1)</script>'] }), 'error|clean'],
    ['reasons not a list', good({}, { result: 'rejected', reasons: 'javascript' }), 'error|clean'], ['clean together with an error code', good({}, {}, { code: 'scan_incomplete' }), 'passed|error'],
    ['passed + clean but marked retryable', good({ retryable: true }), 'error|error'], ['an error not marked retryable', good({ retryable: false }, { result: 'error', reasons: [] }), 'error|error'], ['retryable missing', good({ retryable: undefined }), 'error|error'],
    ['unknown inspection result', good({}, { result: 'ok' }), 'error|error'], ['unknown scan result', good({}, {}, { result: 'safe' }), 'error|error'], ['a list instead of an object', [good()] as unknown as J, 'error|error'],
    ['for another document', good({ document_id: randomUUID() }), 'error|error'], ['for another checksum', good({ sha256: 'a'.repeat(64) }), 'error|error'], ['for another size', good({ size_bytes: bytes.length + 1 }), 'error|error'],
    ['produced an hour ago', good({ processed_at: iso(NOW - H) }), 'error|error'], ['processing time not a timestamp', good({ processed_at: '19 Dec 2026' }), 'error|error']];
  for (const [name, raw, expected] of cases) eq(p(raw), expected, name);
});
const reply = (body: string | ReadableStream<Uint8Array>, init: ResponseInit = {}) => (async () => new Response(body, init)) as unknown as typeof fetch;
await check('C05 [MOCK transport] the answer is read up to 16,384 bytes and no further: a declared or an undeclared oversized answer is refused', async () => {
  const ok = await S.httpScanner('https://x.run.app', async () => 't', reply(JSON.stringify(good()))).inspect(req); eq(p(ok), 'passed|clean', 'normal answer');
  let pulled = 0; const endless = () => new ReadableStream<Uint8Array>({ pull(c) { pulled += 1; if (pulled > 5000) c.close(); else c.enqueue(new Uint8Array(1024).fill(32)); } });
  for (const [name, f] of [['declared 5 MB', reply('{}', { headers: { 'content-length': '5000000' } })], ['undeclared, endless', reply(endless())], ['20,000 bytes of valid JSON', reply(JSON.stringify({ ...good(), pad: 'x'.repeat(20_000) }))],
    ['not JSON', reply('<html>')], ['invalid text encoding', reply(new ReadableStream<Uint8Array>({ start(c) { c.enqueue(new Uint8Array([0x7b, 0xff, 0xfe, 0x7d])); c.close(); } }))]] as Array<[string, typeof fetch]>) {
    let msg = 'accepted'; try { await S.httpScanner('https://x.run.app', async () => 't', f).inspect(req); } catch (e) { msg = e instanceof S.ScannerUnavailable ? 'unavailable' : 'error'; } eq(msg, 'error', name);
  }
  if (pulled > 40) throw new Error(`an endless answer was read for ${pulled} KB`);
});

// ---- stand-ins for the database and file store
function world(docs: Array<Partial<S.PendingDoc> & { id: string }>, opt: { answer?: J; refuseRelease?: boolean } = {}) {
  const rpc: string[] = [], updates: string[] = [], objects = new Map<string, Uint8Array>(docs.map((d) => [`careers-cv-quarantine/${d.storage_path}`, bytes]));
  const db: Db = {
    async rpc<T>(name: string, args: Record<string, unknown>) { rpc.push(name === 'careers_record_document_checks' ? `record ${args['p_inspection']}|${args['p_scan']}` : name);
      return (name === 'careers_job_start' ? 'run-1' : name === 'careers_record_document_checks' ? { ok: true, inspection_status: args['p_inspection'], scan_status: args['p_scan'], releasable: args['p_inspection'] === 'passed' && args['p_scan'] === 'clean', ...(opt.answer ?? {}) } : true) as T; },
    async select<T>(table: string) { return (table === 'careers_job_runs' ? [{ id: 'run-1' }] : docs.map((d) => ({ scan_attempts: 0, inspection_status: 'pending', scan_status: 'pending', inspected_at: null, scanned_at: null, sha256: sha, size_bytes: bytes.length, ...d }))) as T[]; },
    async update(_t: string, filter: string, patch: Record<string, unknown>) { updates.push(`${Object.keys(patch).join(',')} ${filter.slice(0, 46)}`); if (opt.refuseRelease && 'released_at' in patch) throw new Error('database request failed (400)'); return 1; },
  } as unknown as Db;
  const store: Store = { async signUpload() { throw new Error('no'); }, async download(b, path) { return objects.get(`${b}/${path}`) ?? null; }, async put(b, path, data) { objects.set(`${b}/${path}`, data); }, async remove(b, paths) { for (const x of paths) objects.delete(`${b}/${x}`); } };
  return { db, store, rpc, updates, objects };
}
const deps = (w: ReturnType<typeof world>, scanner: S.Scanner, over: Partial<S.DocDeps> = {}) => ({ db: w.db, store: w.store, scanner, quarantineBucket: 'careers-cv-quarantine', releasedBucket: 'careers-cv', maxBytes: 10_485_760, log: () => {}, uuid: () => randomUUID(), nowMs: () => NOW, ...over });
const answering = (make: (q: S.InspectionRequest) => unknown, ready = true): S.Scanner => ({ inspect: async (q) => make(q), warm: async () => ready });
const fresh = (q: S.InspectionRequest) => ({ ...good(), request_id: q.request_id, document_id: q.document_id });
const doc = (n: number, over: Partial<S.PendingDoc> = {}) => ({ id: randomUUID(), storage_path: `a/${n}`, sha256: sha, size_bytes: bytes.length, ...over });
const status = (code: number, body: string) => S.httpScanner('https://x.run.app', async () => 't', (async (u: string | URL | Request) => String(u).endsWith('/readyz') ? new Response('{}', { status: 200 }) : new Response(body, { status: code })) as typeof fetch);

await check('C06 [MOCK] the service says it cannot work (signatures unusable 503, busy 429): nothing is recorded, no attempt is counted, the file stays in quarantine', async () => {
  for (const [code, body] of [[503, '{"error":"signatures_stale","retryable":true}'], [503, '{"error":"warming","retryable":true}'], [429, '{"error":"busy","retryable":true}']] as Array<[number, string]>) {
    const d = doc(1), w = world([d]); eq([await S.processDocument(deps(w, status(code, body)), d), w.rpc, [...w.objects.keys()]], ['deferred', [], ['careers-cv-quarantine/a/1']], `${code} ${body}`);
  }
  const d = doc(2), w = world([d]); eq([await S.processDocument(deps(w, status(500, '{"error":"internal"}')), d), w.rpc], ['retry', ['record error|error']], 'an unexplained failure still counts as an attempt');
});
await check('C07 [MOCK] the queue: signatures not usable at the readiness check -> no document is leased; unusable during the run -> the run stops and the remaining documents are not leased', async () => {
  const docs = [doc(1), doc(2), doc(3)]; let w = world(docs), asked = 0;
  let r = await inspectPendingDocuments({ ...deps(w, answering((q) => { asked += 1; return fresh(q); }, false)), nowMs: () => NOW });
  eq([r, asked, w.updates.filter((u) => u.startsWith('scan_locked_until')).length, w.rpc.filter((x) => x.startsWith('record'))], [{ ran: true, processed: 0, failed: 0 }, 0, 0, []], 'not ready');
  w = world(docs); const flaky: S.Scanner = { warm: async () => true, inspect: async (q) => { asked += 1; if (asked > 1) throw new S.ScannerUnavailable(503); return fresh(q); } }; asked = 0;
  r = await inspectPendingDocuments({ ...deps(w, flaky), nowMs: () => NOW });
  eq([r.processed, r.failed, asked, w.updates.filter((u) => u.startsWith('scan_locked_until')).length, w.rpc.filter((x) => x.startsWith('record'))], [1, 0, 2, 2, ['record passed|clean']], 'first released, second deferred, third untouched');
});
await check('C08 [MOCK] deadlines: a document is not started unless a whole inspection fits, a release is not started unless it fits, and the queue starts nothing late', async () => {
  let d = doc(1), w = world([d]), asked = 0; const sc = answering((q) => { asked += 1; return fresh(q); });
  eq([await S.processDocument(deps(w, sc, { deadlineMs: NOW + S.INSPECT_RESERVE_MS }), d), asked, w.rpc], ['deferred', 0, []], 'not enough time for an inspection');
  d = doc(2); w = world([d]); let t = NOW; const slow = answering((q) => { t += 40_000; return { ...fresh(q), processed_at: iso(t) }; });
  eq([await S.processDocument(deps(w, slow, { deadlineMs: NOW + 80_000, nowMs: () => t }), d), w.rpc, [...w.objects.keys()]], ['retry', ['record passed|clean'], ['careers-cv-quarantine/a/2']], 'results stored, release left to the next run');
  const docs = [doc(1), doc(2)]; w = world(docs); let clock = NOW; asked = 0;
  const r = await inspectPendingDocuments({ ...deps(w, answering((q) => { asked += 1; clock += 70_000; return { ...fresh(q), processed_at: iso(clock) }; })), nowMs: () => clock, startedMs: NOW });
  eq([asked, r.processed + r.failed, w.updates.filter((u) => u.startsWith('scan_locked_until')).length], [1, 1, 1], 'after a 70-second document the second one is not leased (135 s budget)');
  eq([S.SERVICE_REQUEST_BUDGET_MS < S.INSPECT_TIMEOUT_MS, S.INSPECT_TIMEOUT_MS < 60_000, S.WARM_TIMEOUT_MS + S.TOKEN_TIMEOUT_MS + S.STORE_TIMEOUT_MS + S.INSPECT_RESERVE_MS + S.RELEASE_RESERVE_MS + 2 * S.DB_TIMEOUT_MS > FUNCTION_BUDGET_MS,
    S.WARM_TIMEOUT_MS + S.TOKEN_TIMEOUT_MS + S.STORE_TIMEOUT_MS + S.INSPECT_RESERVE_MS <= FUNCTION_BUDGET_MS, FUNCTION_BUDGET_MS + S.DB_TIMEOUT_MS < 150_000, SCAN_LOCK_SECONDS * 1000 > 150_000, DOCUMENT_LEASE_MS > 150_000],
    [true, true, true, true, true, true, true], 'service 45 s < call 50 s < platform 60 s; a cold start still leaves room for one inspection; work ends before the 150 s platform limit; lock and lease outlive it');
});
await check('C09 [MOCK] a stored pair is reused for an interrupted release only up to 24 hours; an older or undated pair is inspected again, never released as it is', async () => {
  let asked = 0; const sc = answering((q) => { asked += 1; return fresh(q); }); const stored = { inspection_status: 'passed', scan_status: 'clean' };
  eq(S.MAX_REUSED_RESULT_AGE_MS, 24 * H, 'the reuse period');
  for (const [name, times, inspections] of [['both 23 h old', { inspected_at: iso(NOW - 23 * H), scanned_at: iso(NOW - 23 * H) }, 0], ['both 25 h old', { inspected_at: iso(NOW - 25 * H), scanned_at: iso(NOW - 25 * H) }, 1],
    ['scan 25 h old', { inspected_at: iso(NOW - H), scanned_at: iso(NOW - 25 * H) }, 1], ['inspection 25 h old', { inspected_at: iso(NOW - 25 * H), scanned_at: iso(NOW - H) }, 1], ['no result times', {}, 1],
    ['one time missing', { inspected_at: iso(NOW - H), scanned_at: null }, 1]] as Array<[string, Partial<S.PendingDoc>, number]>) {
    asked = 0; const d = doc(1, { ...stored, ...times }), w = world([d]);
    eq([await S.processDocument(deps(w, sc), d), asked, w.rpc, w.objects.has('careers-cv/a/1')], ['released', inspections, inspections ? ['record passed|clean'] : [], true], name);
  }
  // an expired pair whose fresh inspection is negative or incomplete is not released
  for (const [name, raw, outcome, recorded] of [['fresh inspection rejects', good({}, { result: 'rejected', reasons: ['javascript'] }), 'blocked', 'record rejected|clean'],
    ['fresh inspection incomplete', good({ retryable: true }, {}, { result: 'error', code: 'scan_timeout' }, null), 'retry', 'record error|error']] as Array<[string, J, string, string]>) {
    const d = doc(1, { ...stored, inspected_at: iso(NOW - 30 * H), scanned_at: iso(NOW - 30 * H) }), w = world([d]);
    eq([await S.processDocument(deps(w, answering((q) => ({ ...raw, request_id: q.request_id, document_id: q.document_id }))), d), w.rpc, w.objects.has('careers-cv/a/1')], [outcome, [recorded], false], name);
  }
  // the database refuses the release (pair expired or replaced meanwhile, document erased): nothing stays in the staff bucket
  const d = doc(1, { ...stored, inspected_at: iso(NOW - H), scanned_at: iso(NOW - H) }), w = world([d], { refuseRelease: true });
  eq([await S.processDocument(deps(w, sc), d), [...w.objects.keys()]], ['retry', ['careers-cv-quarantine/a/1']], 'release refused by the database');
});
await check('C11 [MOCK] positive results are submitted only as the pair of one inspection; negative results always; the database answer must agree with the verdict', async () => {
  const with_ = (raw: J) => answering((q) => ({ ...raw, request_id: q.request_id, document_id: q.document_id }));
  const half1 = good({ retryable: true }, {}, { result: 'error', code: 'scan_timeout' }, null), half2 = good({ retryable: true }, { result: 'error', reasons: ['inspection_timeout'] });
  const rejected = good({}, { result: 'rejected', reasons: ['javascript'] }), infected = good({}, {}, { result: 'infected' });
  const rejectedHalf = good({ retryable: true }, { result: 'rejected', reasons: ['javascript'] }, { result: 'error', code: 'scan_timeout' }, null);
  eq([S.pairOnly({ inspection: 'passed', inspectionEngine: 'a', scan: 'error', scanEngine: null }), S.pairOnly({ inspection: 'error', inspectionEngine: null, scan: 'clean', scanEngine: 'b' })],
    [{ inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null }, { inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null }], 'a lone positive result is withheld');
  for (const [name, raw, outcome, recorded] of [['passed + error', half1, 'retry', 'record error|error'], ['error + clean', half2, 'retry', 'record error|error'], ['rejected + clean', rejected, 'blocked', 'record rejected|clean'],
    ['passed + infected', infected, 'blocked', 'record passed|infected'], ['rejected + error', rejectedHalf, 'blocked', 'record rejected|error'], ['passed + clean', good(), 'released', 'record passed|clean']] as Array<[string, J, string, string]>) {
    const d = doc(1), w = world([d]); eq([await S.processDocument(deps(w, with_(raw)), d), w.rpc, w.objects.has('careers-cv/a/1')], [outcome, [recorded], outcome === 'released'], name);
  }
  // the database stored something else than this inspection's verdict: never released
  for (const [name, raw, answer, outcome] of [
    ['verdict passed + clean, database holds a rejection', good(), { inspection_status: 'rejected', scan_status: 'clean', releasable: false }, 'blocked'],
    ['verdict passed + clean, database holds an infection', good(), { inspection_status: 'passed', scan_status: 'infected', releasable: false }, 'blocked'],
    ['verdict passed + clean, database stored nothing', good(), { inspection_status: 'pending', scan_status: 'failed', releasable: false }, 'retry'],
    ['verdict passed + clean, pair stored but not releasable', good(), { inspection_status: 'passed', scan_status: 'clean', releasable: false }, 'retry'],
    ['verdict passed + clean, answer without statuses', good(), { inspection_status: undefined, scan_status: undefined, releasable: true }, 'retry'],
    ['verdict rejected, database still reports a releasable pair', rejected, { inspection_status: 'passed', scan_status: 'clean', releasable: true }, 'retry'],
    ['verdict infected, database still reports a releasable pair', infected, { inspection_status: 'passed', scan_status: 'clean', releasable: true }, 'retry'],
    ['incomplete verdict, database reports a releasable pair of an earlier inspection', half1, { inspection_status: 'passed', scan_status: 'clean', releasable: true }, 'retry'],
    ['database refused the record', good(), { ok: false, code: 'malformed_result' }, 'retry']] as Array<[string, J, J, string]>) {
    const d = doc(1), w = world([d], { answer }); eq([await S.processDocument(deps(w, with_(raw)), d), w.objects.has('careers-cv/a/1'), w.updates.filter((u) => u.startsWith('bucket'))], [outcome, false, []], name);
  }
});
await check('C10 caller address: complete IPv6 parsing, one canonical spelling per address, IPv4-mapped addresses folded, limits per IPv6 /64', () => {
  const a = (v: string) => trustedCallerAddress((n) => (n === 'cf-connecting-ip' ? v : null));
  const same = ['2001:db8::1', '2001:DB8:0:0:0:0:0:1', '2001:0db8:0000:0000:0000:0000:0000:0001', ' 2001:db8:0::0:1 ', '2001:db8::0.0.0.1'];
  eq([...new Set(same.map(a))], ['2001:db8:0:0:0:0:0:1'], 'five spellings of one address');
  eq([a('::ffff:203.0.113.7'), a('::FFFF:CB00:7107'), a('0:0:0:0:0:ffff:203.0.113.7'), a('203.0.113.7')], ['203.0.113.7', '203.0.113.7', '203.0.113.7', '203.0.113.7'], 'IPv4-mapped is the IPv4 address');
  eq([a('1:2:3:4:5:6:7::'), a('::2:3:4:5:6:7:8'), a('1::8'), a('::1'), a('fe80::1')], ['1:2:3:4:5:6:7:0', '0:2:3:4:5:6:7:8', '1:0:0:0:0:0:0:8', '0:0:0:0:0:0:0:1', 'fe80:0:0:0:0:0:0:1'], 'valid forms the earlier check refused or left ambiguous');
  for (const bad of [':1:2:3:4:5:6:7', '1:2:3:4:5:6:7:', '1:2:3:4:5:6:7', '1:2:3:4:5:6:7:8:9', '1::2::3', ':::', '::', '0:0:0:0:0:0:0:0', '1:2:3:4:5:6:7::8', '12345::1', 'g::1', 'fe80::1%eth0', '[2001:db8::1]', '[2001:db8::1]:443', '2001:db8::/64',
    '2001:db8::1, 2001:db8::2', '::ffff:203.0.113.700', '::ffff:203.0.113', '1.2.3.4:5', '1:2:3:4:5:6:7:1.2.3.4', ':1.2.3.4', '01.2.3.4', '1.2.3', '2001:db8::1\n::2', '2001:db8::1 x', '']) eq(a(bad), null, `refused: ${JSON.stringify(bad)}`);
  eq([limitIdentity('203.0.113.7'), limitIdentity(a('2001:db8:aa:bb:1:2:3:4')!), limitIdentity(a('2001:db8:aa:bb:ffff:ffff:ffff:ffff')!), limitIdentity(a('2001:db8:aa:bc::1')!)],
    ['203.0.113.7', '2001:db8:aa:bb::/64', '2001:db8:aa:bb::/64', '2001:db8:aa:bc::/64'], 'one network, one identity; another network, another identity');
});

for (const [name, ok, detail] of results) console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `\n      ${detail}`}`);
const failed = results.filter((r) => !r[1]); console.log(`\n${results.length - failed.length} of ${results.length} passed`); process.exit(failed.length ? 1 : 0);
