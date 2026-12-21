// Focused test of the staged backend without a database or network: answer contract (ATLAS-SCN-01, -03), caller address,
// and Revision 3: verification of Google identity tokens and the lease ticket. Stand-ins are marked [MOCK].
//   bun run tests/careers/apply/scanner_contract.ts
import { createHash, randomUUID } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { limitIdentity, trustedCallerAddress } from '../../../supabase/staged-functions/_shared/careers/address.ts';
import * as G from '../../../supabase/staged-functions/_shared/careers/google-identity.ts';
import * as P from '../../../supabase/staged-functions/_shared/careers/pull.ts';
import * as S from '../../../supabase/staged-functions/_shared/careers/scanner.ts';

const results: Array<[string, boolean, string]> = [];
const eq = (a: unknown, b: unknown, what: string) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${what}: got ${JSON.stringify(a)}, expected ${JSON.stringify(b)}`); };
async function check(name: string, fn: () => Promise<void> | void) { try { await fn(); results.push([name, true, '']); } catch (e) { results.push([name, false, (e as Error).message]); } }

const NOW = Date.parse('2026-12-19T12:00:00Z'), iso = (ms: number) => new Date(ms).toISOString().replace(/\.\d+Z$/, 'Z'), H = 3600_000;
const bytes = new TextEncoder().encode('%PDF-1.4 fictional'), sha = createHash('sha256').update(bytes).digest('hex');
const req: S.InspectionRequest = { request_id: randomUUID(), document_id: randomUUID(), sha256: sha, size_bytes: bytes.length };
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
await check('C05 input is read up to 16,384 bytes and no further: a declared or an undeclared oversized request, non-JSON and invalid text are refused', async () => {
  const msg = (body: string | ReadableStream<Uint8Array>, init: ResponseInit = {}) => new Response(body, init);
  eq(p(await S.readBoundedJson(msg(JSON.stringify(good())))), 'passed|clean', 'normal input');
  let pulled = 0; const endless = () => new ReadableStream<Uint8Array>({ pull(c) { pulled += 1; if (pulled > 5000) c.close(); else c.enqueue(new Uint8Array(1024).fill(32)); } });
  for (const [name, m] of [['declared 5 MB', msg('{}', { headers: { 'content-length': '5000000' } })], ['undeclared, endless', msg(endless())], ['20,000 bytes of valid JSON', msg(JSON.stringify({ ...good(), pad: 'x'.repeat(20_000) }))],
    ['not JSON', msg('<html>')], ['invalid text encoding', msg(new ReadableStream<Uint8Array>({ start(c) { c.enqueue(new Uint8Array([0x7b, 0xff, 0xfe, 0x7d])); c.close(); } }))]] as Array<[string, Response]>) {
    let out = 'accepted'; try { await S.readBoundedJson(m); } catch { out = 'refused'; } eq(out, 'refused', name);
  }
  if (pulled > 40) throw new Error(`an endless input was read for ${pulled} KB`);
});
await check('C06 a lone positive result is withheld: positive results are submitted only as the pair of one inspection', () => {
  eq([S.pairOnly({ inspection: 'passed', inspectionEngine: 'a', scan: 'error', scanEngine: null }), S.pairOnly({ inspection: 'error', inspectionEngine: null, scan: 'clean', scanEngine: 'b' }), S.pairOnly({ inspection: 'rejected', inspectionEngine: 'a', scan: 'error', scanEngine: null })],
    [{ inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null }, { inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null }, { inspection: 'rejected', inspectionEngine: 'a', scan: 'error', scanEngine: null }], 'pairOnly');
});

// ---- Google identity tokens. REAL: RS256 signatures and their verification. MOCK: Google itself. The keys are made for
//      this run and the key endpoint is a local stand-in; whether real Google tokens carry exactly these claims can only
//      be verified on the hosted platform.
const CFG = { audience: 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/careers-scanner', subject: '112233445566778899001', email: 'careers-scanner-runtime@fictional-project.iam.gserviceaccount.com' };
const b64u = (v: string | Uint8Array) => Buffer.from(v as never).toString('base64url');
const rsa = async (bits = 2048) => { const k = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: bits, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']); return { priv: k.privateKey, jwk: await crypto.subtle.exportKey('jwk', k.publicKey) }; };
const k1 = await rsa(), k2 = await rsa(), stranger = await rsa(), weak = await rsa(1024);
let clock = Date.parse('2026-12-21T18:00:00Z'), fetched = 0, up = true, published: Array<Record<string, unknown>> = [{ ...k1.jwk, kid: 'kid-1', use: 'sig' }], maxAge = 3600;
const endpoint = (async (u: string | URL | Request) => { fetched += 1; if (String(u) !== G.GOOGLE_JWKS_URL) throw new Error('wrong address'); if (!up) return new Response('down', { status: 503 });
  return new Response(JSON.stringify({ keys: published }), { headers: { 'cache-control': `public, max-age=${maxAge}, must-revalidate` } }); }) as unknown as typeof fetch;
const claims = (over: J = {}): J => ({ iss: 'https://accounts.google.com', aud: CFG.audience, azp: CFG.subject, sub: CFG.subject, email: CFG.email, email_verified: true, iat: Math.floor(clock / 1000) - 10, exp: Math.floor(clock / 1000) + 3590, ...over });
const mint = async (c: J = claims(), key = k1.priv, header: J = { alg: 'RS256', typ: 'JWT', kid: 'kid-1' }) => { const body = `${b64u(JSON.stringify(header))}.${b64u(JSON.stringify(c))}`;
  return `${body}.${b64u(new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(body))))}`; };
const outcome = async (v: (t: unknown) => Promise<G.Identity>, t: unknown) => { try { const id = await v(t); return `ok ${id.sub} ${id.email}`; } catch (e) { return e instanceof G.IdentityError ? e.code : `threw ${(e as Error).message}`; } };
const verifier = () => G.googleVerifier(CFG, endpoint, () => clock);

await check('G01 [real signatures, MOCK key endpoint] a valid token of the configured service account for this endpoint is accepted; keys are downloaded once from the fixed address and cached; ten simultaneous first requests share one download', async () => {
  fetched = 0; const v = verifier(), t = await mint();
  eq([await outcome(v, t), await outcome(v, await mint()), fetched], [`ok ${CFG.subject} ${CFG.email}`, `ok ${CFG.subject} ${CFG.email}`, 1], 'accepted, one download');
  eq(await outcome(v, await mint(claims({ iss: 'accounts.google.com' }))), `ok ${CFG.subject} ${CFG.email}`, 'the second issuer spelling Google documents');
  fetched = 0; const cold = verifier(); eq([[...new Set(await Promise.all(Array.from({ length: 10 }, () => outcome(cold, t))))], fetched], [[`ok ${CFG.subject} ${CFG.email}`], 1], 'ten at once');
});
await check('G02 [real signatures, MOCK key endpoint] refused: wrong issuer, audience, subject, e-mail, unverified e-mail, expired, post-dated, over-long lifetime, wrong or missing signature, altered content, other algorithms, malformed input', async () => {
  const v = verifier(), now = Math.floor(clock / 1000), valid = await mint(), [h, c, s] = valid.split('.') as [string, string, string];
  const hs = async () => { const body = `${b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT', kid: 'kid-1' }))}.${b64u(JSON.stringify(claims()))}`; const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(String(k1.jwk.n)), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    return `${body}.${b64u(new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(body))))}`; };
  const cases: Array<[string, unknown, string]> = [
    ['issuer: another host', await mint(claims({ iss: 'https://accounts.google.com.evil.example' })), 'issuer'], ['issuer: Google securetoken', await mint(claims({ iss: 'https://securetoken.google.com/x' })), 'issuer'], ['issuer missing', await mint(claims({ iss: undefined })), 'issuer'],
    ['audience: another endpoint', await mint(claims({ aud: 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/careers-apply' })), 'audience'], ['audience: the scanner address of the old design', await mint(claims({ aud: 'https://careers-scanner-abc.a.run.app' })), 'audience'],
    ['audience: a list that contains this endpoint', await mint(claims({ aud: [CFG.audience, 'https://other.example'] })), 'audience'], ['audience: trailing slash', await mint(claims({ aud: `${CFG.audience}/` })), 'audience'], ['audience missing', await mint(claims({ aud: undefined })), 'audience'],
    ['subject: another service account', await mint(claims({ sub: '999999999999999999999' })), 'subject'], ['subject as a number', await mint(claims({ sub: 112233445566 })), 'subject'], ['subject missing (e-mail right)', await mint(claims({ sub: undefined })), 'subject'],
    ['e-mail: another account, same subject', await mint(claims({ email: 'other@fictional-project.iam.gserviceaccount.com' })), 'email'], ['e-mail missing (token without format=full)', await mint(claims({ email: undefined, email_verified: undefined })), 'email'],
    ['e-mail not verified', await mint(claims({ email_verified: false })), 'email'], ['verified flag as text', await mint(claims({ email_verified: 'true' })), 'email'],
    ['expired one second ago', await mint(claims({ iat: now - 3601, exp: now - 1 })), 'expired'], ['expires exactly now', await mint(claims({ iat: now - 3600, exp: now })), 'expired'], ['no expiry', await mint(claims({ exp: undefined })), 'malformed'], ['expiry as text', await mint(claims({ exp: String(now + 100) })), 'malformed'],
    ['issued two minutes in the future', await mint(claims({ iat: now + 120, exp: now + 3720 })), 'not_yet_valid'], ['not valid before a later time', await mint(claims({ nbf: now + 600 })), 'not_yet_valid'], ['no issuance time', await mint(claims({ iat: undefined })), 'malformed'],
    ['valid for two hours', await mint(claims({ iat: now - 10, exp: now + 7190 })), 'lifetime'], ['valid for ten years', await mint(claims({ iat: now - 10, exp: now + 315_360_000 })), 'lifetime'],
    ['signed by an unknown key under a known key name', await mint(claims(), stranger.priv), 'signature'], ['claims replaced, signature kept', `${h}.${b64u(JSON.stringify(claims({ exp: now + 3599 })))}.${s}`, 'signature'], ['signature of another token', `${h}.${c}.${(await mint(claims({ iat: now - 20 }))).split('.')[2]}`, 'signature'],
    ['signature truncated', `${h}.${c}.${s.slice(0, 40)}`, 'signature'], ['algorithm "none"', `${b64u(JSON.stringify({ alg: 'none', typ: 'JWT', kid: 'kid-1' }))}.${c}.AA`, 'algorithm'], ['shared-secret algorithm keyed with the public key', await hs(), 'algorithm'],
    ['algorithm RS512', await mint(claims(), k1.priv, { alg: 'RS512', typ: 'JWT', kid: 'kid-1' }), 'algorithm'], ['no key name', await mint(claims(), k1.priv, { alg: 'RS256', typ: 'JWT' }), 'malformed'], ['unknown key name', await mint(claims(), k1.priv, { alg: 'RS256', typ: 'JWT', kid: 'kid-x' }), 'key_unknown'],
    ['two parts', `${h}.${c}`, 'malformed'], ['four parts', `${valid}.x`, 'malformed'], ['empty', '', 'malformed'], ['not text', { token: valid }, 'malformed'], ['missing', undefined, 'malformed'], ['header not JSON', `${b64u('not json')}.${c}.${s}`, 'malformed'], ['claims a list', `${h}.${b64u('[1]')}.${s}`, 'malformed'],
    ['with spaces', ` ${valid}`, 'malformed'], ['over 4,096 characters', await mint(claims({ pad: 'x'.repeat(4000) })), 'malformed']];
  for (const [name, token, code] of cases) eq(await outcome(v, token), code, name);
  eq(await outcome(v, valid), `ok ${CFG.subject} ${CFG.email}`, 'the valid token is still accepted afterwards');
});
await check('G03 [MOCK key endpoint] key rotation: a new key is picked up by one early download; a withdrawn key stops working at the next download; unknown key names cannot cause more than one download a minute', async () => {
  fetched = 0; published = [{ ...k1.jwk, kid: 'kid-1' }]; const v = verifier(), t1 = await mint(), t2 = await mint(claims(), k2.priv, { alg: 'RS256', typ: 'JWT', kid: 'kid-2' });
  eq([await outcome(v, t1), fetched], [`ok ${CFG.subject} ${CFG.email}`, 1], 'first key');
  published = [{ ...k1.jwk, kid: 'kid-1' }, { ...k2.jwk, kid: 'kid-2' }];
  eq([await outcome(v, t2), fetched], ['key_unknown', 1], 'within a minute of the last download: no second download');
  clock += 61_000; eq([await outcome(v, await mint(claims(), k2.priv, { alg: 'RS256', typ: 'JWT', kid: 'kid-2' })), await outcome(v, await mint()), fetched], [`ok ${CFG.subject} ${CFG.email}`, `ok ${CFG.subject} ${CFG.email}`, 2], 'both keys valid during the overlap');
  for (let i = 0; i < 50; i++) await outcome(v, await mint(claims(), k1.priv, { alg: 'RS256', typ: 'JWT', kid: `flood-${i}` }));
  eq(fetched, 2, 'fifty unknown key names within the minute');
  published = [{ ...k2.jwk, kid: 'kid-2' }]; clock += 61_000; await outcome(v, await mint(claims(), k1.priv, { alg: 'RS256', typ: 'JWT', kid: 'flood-x' }));
  eq([fetched, await outcome(v, await mint()), await outcome(v, await mint(claims(), k2.priv, { alg: 'RS256', typ: 'JWT', kid: 'kid-2' }))], [3, 'key_unknown', `ok ${CFG.subject} ${CFG.email}`], 'the withdrawn key is gone with the next download');
  published = [{ ...k1.jwk, kid: 'kid-1' }];
});
await check('G04 [MOCK key endpoint] key cache: bounded lifetime taken from the endpoint, expired keys are never used, an unreachable or unusable endpoint means refusal, and service resumes by itself', async () => {
  fetched = 0; maxAge = 3600; const v = verifier(); eq(await outcome(v, await mint()), `ok ${CFG.subject} ${CFG.email}`, 'loaded');
  clock += 3500_000; eq([await outcome(v, await mint()), fetched], [`ok ${CFG.subject} ${CFG.email}`, 1], 'still cached after 58 minutes');
  up = false; clock += 200_000; eq([await outcome(v, await mint()), fetched], ['keys_unavailable', 2], 'expired and the endpoint is down');
  eq([await outcome(v, await mint()), fetched], ['keys_unavailable', 2], 'no second attempt within the minute');
  up = true; clock += 61_000; eq([await outcome(v, await mint()), fetched], [`ok ${CFG.subject} ${CFG.email}`, 3], 'resumes');
  maxAge = 99_999_999; fetched = 0; const long = verifier(); await outcome(long, await mint()); clock += G.KEYS_MAX_TTL_MS + 1000; await outcome(long, await mint()); eq(fetched, 2, 'a huge max-age is capped at 12 hours'); maxAge = 3600;
  const unusable: Array<[string, Array<Record<string, unknown>>]> = [['no keys', []], ['nine keys', Array.from({ length: 9 }, (_, i) => ({ ...k1.jwk, kid: `k${i}` }))], ['a 1024-bit key', [{ ...weak.jwk, kid: 'kid-1' }]], ['an elliptic-curve key', [{ kty: 'EC', kid: 'kid-1', crv: 'P-256', x: 'x', y: 'y' }]],
    ['a key marked for encryption', [{ ...k1.jwk, kid: 'kid-1', use: 'enc' }]], ['a key without a name', [{ ...k1.jwk }]]];
  for (const [name, keys] of unusable) { published = keys; eq(await outcome(verifier(), await mint()), 'keys_unavailable', name); }
  published = [{ ...k1.jwk, kid: 'kid-1', pad: 'x'.repeat(20_000) }]; eq(await outcome(verifier(), await mint()), 'keys_unavailable', 'an oversized key document'); published = [{ ...k1.jwk, kid: 'kid-1' }];
  const src = readFileSync(new URL('../../../supabase/staged-functions/_shared/careers/google-identity.ts', import.meta.url), 'utf8') + readFileSync(new URL('../../../supabase/staged-functions/careers-scanner/index.ts', import.meta.url), 'utf8');
  eq([/console\.|\blog\(/.test(readFileSync(new URL('../../../supabase/staged-functions/_shared/careers/google-identity.ts', import.meta.url), 'utf8')), /SA_KEY|private_key|client_email/.test(src), existsSync(new URL('../../../supabase/staged-functions/_shared/careers/google.ts', import.meta.url))], [false, false, false], 'the verifier logs nothing; no service account key is read anywhere; the key-based module is gone');
});
await check('T01 lease ticket: issued and read back unchanged; any alteration, another key, another version or an over-long value reads as no ticket; a short key is refused', async () => {
  const secret = 'ticket-test-secret-0123456789-0123456789-abcdef', l: P.Lease = { document_id: randomUUID(), request_id: randomUUID(), sha256: sha, size_bytes: bytes.length, lease_expires_at: '2026-12-21T18:05:00.123Z', subject: CFG.subject };
  const t = await P.signTicket(secret, l), [v, body, mac] = t.split('.') as [string, string, string];
  eq([await P.readTicket(secret, t), t.length < 500], [l, true], 'round trip');
  const flip = (x: string, i: number) => x.slice(0, i) + (x[i] === 'A' ? 'B' : 'A') + x.slice(i + 1);
  for (const [name, bad] of [['payload changed', `${v}.${flip(body, 5)}.${mac}`], ['signature changed', `${v}.${body}.${flip(mac, 3)}`], ['version changed', `v2.${body}.${mac}`], ['signature removed', `${v}.${body}.`], ['padded', `${t}A`], ['a list', [t]], ['nothing', null],
    ['1,100 characters', `${v}.${'A'.repeat(1050)}.${mac}`]] as Array<[string, unknown]>) eq(await P.readTicket(secret, bad), null, name);
  eq(await P.readTicket('another-secret-0123456789-0123456789-abcdefgh', t), null, 'another key');
  let msg = ''; try { await P.signTicket('short', l); } catch (e) { msg = (e as Error).message; } eq(msg, 'ticket key unavailable', 'short key');
  eq([P.LEASE_MS, P.RESULT_LOCK_MS > 150_000, P.FUNCTION_BUDGET_MS + S.DB_TIMEOUT_MS < 150_000, P.DOWNLOAD_URL_SECONDS, P.LEASE_MS / 1000 > 140, P.CANDIDATES, P.MAX_STORED_RELEASES_PER_POLL, P.REQUEUE_BELOW_ATTEMPTS, S.MAX_REUSED_RESULT_AGE_MS],
    [300_000, true, true, 120, true, 10, 2, 5, 24 * H], 'durations: lease 300 s > the worker\'s 140 s per document; processing lock outlives the 150 s platform limit; work stops before it; link 120 s; reuse 24 h');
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
