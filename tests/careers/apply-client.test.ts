import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { PrivacyNoticeContent } from '../../src/lib/careers/application';
import { emptyValues } from '../../src/lib/careers/application';

// The browser's side of an application, against a scripted stand-in for the endpoint. FICTIONAL data.
const BASE = 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co';
const notice: PrivacyNoticeContent = { version: 'TEST-1', language: 'en', effectiveDate: '2026-01-01', body: 'Fictional notice text.' } as PrivacyNoticeContent;
let calls: Array<Record<string, unknown>> = [], answers: Array<{ status: number; body: unknown } | Error> = [], uploads: Array<{ url: string; type: string | undefined }> = [], uploadStatus = 200;
const file = () => new File(['%PDF-1.4 fictional'], 'cv.pdf', { type: 'application/pdf' });
const values = { ...emptyValues, firstName: 'Ana', lastName: 'Ejemplo', email: 'ana@example.invalid', phone: '+52 55 5550 0001', location: 'Testville', position: 'Role' };
const submission = (cv: File, token: string | null, stages: string[] = []) => ({ slug: 'fictional', language: 'en' as const, values, cv, consents: { recruitment: true as const, futureOpportunities: true, additional: {} }, privacyNoticeVersion: 'TEST-1', verificationToken: token, onProgress: (s: string) => { stages.push(s); } });
const started = { status: 200, body: { ok: true, attempt_id: 'A1', attempt_token: 'T1', expires_at: new Date(Date.now() + 9e5).toISOString(), upload: { url: `${BASE}/storage/v1/object/upload/sign/careers-cv-quarantine/x?token=y` } } };

async function load() {
  vi.resetModules();
  vi.stubEnv('VITE_SUPABASE_URL', BASE); vi.stubEnv('VITE_SUPABASE_PUBLISHABLE_KEY', 'public');
  const notices = await import('../../src/lib/careers/privacy-notices');
  notices.publishedNotices.length = 0;
  return { notices, client: await import('../../src/lib/careers/apply-client') };
}
beforeEach(() => {
  calls = []; answers = []; uploads = []; uploadStatus = 200;
  vi.stubGlobal('fetch', async (_url: string, init: RequestInit) => {
    calls.push(JSON.parse(String(init.body)));
    const a = answers.shift();
    if (!a || a instanceof Error) throw a ?? new Error('no answer');
    return new Response(JSON.stringify(a.body), { status: a.status });
  });
  vi.stubGlobal('XMLHttpRequest', class {
    upload: { onprogress?: (e: unknown) => void } = {}; status = 0; timeout = 0; onload?: () => void; onerror?: () => void; private url = ''; private type: string | undefined;
    open(_m: string, url: string) { this.url = url; }
    setRequestHeader(_k: string, v: string) { this.type = v; }
    send() { uploads.push({ url: this.url, type: this.type }); this.upload.onprogress?.({ lengthComputable: true, loaded: 5, total: 10 }); this.status = uploadStatus; setTimeout(() => this.onload?.(), 0); }
  });
});
afterEach(() => { vi.unstubAllGlobals(); vi.unstubAllEnvs(); });

describe('application form availability', () => {
  const ctx = async (sum: string) => ({ status: 200, body: { ok: true, accepting: true, turnstile_site_key: 'site-key', max_bytes: 10485760, notice: { id: 'N1', version: 'TEST-1', language: 'en', effective_from: '2026-01-01T06:00:00Z', content_sha256: sum } } });
  it('is offered only when the server names a notice version this site publishes with the same text', async () => {
    const { notices, client } = await load();
    const sum = await notices.noticeChecksum(notice.body);
    answers.push(await ctx(sum));
    expect(await client.fetchApplyContext('fictional', 'en')).toEqual({ accepting: false, reason: 'disabled' });   // nothing published
    notices.publishedNotices.push(notice);
    answers.push(await ctx(sum));
    expect(await client.fetchApplyContext('fictional', 'en')).toEqual({ accepting: true, notice: { id: 'N1', version: 'TEST-1', language: 'en', effectiveDate: '2026-01-01' }, siteKey: 'site-key', maxBytes: 10485760 });
    answers.push(await ctx('0'.repeat(64)));
    expect(await client.fetchApplyContext('fictional', 'en')).toEqual({ accepting: false, reason: 'disabled' });   // text differs
  });
  it('is not offered when the service is switched off, closed, unreachable, or answers without a verification key', async () => {
    const { notices, client } = await load();
    notices.publishedNotices.push(notice);
    answers.push({ status: 200, body: { ok: true, accepting: false, reason: 'disabled' } }, { status: 200, body: { ok: true, accepting: false, reason: 'closed' } }, new Error('offline'), { status: 503, body: {} },
      { status: 200, body: { ok: true, accepting: true, turnstile_site_key: '', max_bytes: 1, notice: { id: 'N1', version: 'TEST-1', effective_from: 'x', content_sha256: await notices.noticeChecksum(notice.body) } } });
    const got = [];
    for (let i = 0; i < 5; i++) got.push(await client.fetchApplyContext('fictional', 'en'));
    expect(got.map((g) => (g.accepting ? 'open' : g.reason))).toEqual(['disabled', 'closed', 'disabled', 'disabled', 'disabled']);
  });
  it('shows the notice in force by effective date, and none before it', async () => {
    const { notices } = await load();
    const later = { ...notice, version: 'TEST-2', effectiveDate: '2026-06-01' };
    expect(notices.noticeInForce('en', new Date('2026-03-01'), [notice, later])?.version).toBe('TEST-1');
    expect(notices.noticeInForce('en', new Date('2026-06-01'), [notice, later])?.version).toBe('TEST-2');
    expect(notices.noticeInForce('en', new Date('2025-12-31'), [notice, later])).toBeNull();
    expect(notices.noticeInForce('es', new Date('2026-06-01'), [notice, later])).toBeNull();
  });
});

describe('submitting an application', () => {
  const open = { accepting: true as const, notice: { id: 'N1', version: 'TEST-1', language: 'en' as const, effectiveDate: '2026-01-01' }, siteKey: 'k', maxBytes: 10485760 };
  it('starts, uploads the PDF to the address issued, and finalizes with the notice the server named', async () => {
    const { client } = await load();
    const submit = client.createSubmitter(() => open), stages: string[] = [];
    answers.push(started, { status: 200, body: { ok: true, reference: 'APP-2026-000001' } });
    expect(await submit(submission(file(), 'tok', stages))).toEqual({ ok: true, reference: 'APP-2026-000001' });
    expect(calls[0]).toEqual({ action: 'start', slug: 'fictional', turnstile_token: 'tok' });
    expect(uploads).toEqual([{ url: started.body.upload.url, type: 'application/pdf' }]);
    expect(calls[1]).toMatchObject({ action: 'finalize', attempt_id: 'A1', attempt_token: 'T1', notice_id: 'N1', language: 'en', recruitment_consent: true, talent_pool_consent: true, cv_filename: 'cv.pdf', fields: { first_name: 'Ana', linkedin_url: null, comments: null } });
    expect(stages).toEqual(['preparing', 'uploading', 'uploading', 'finishing']);
  });
  it('after a connection problem the same attempt is completed: no second upload, no second verification', async () => {
    const { client } = await load();
    const submit = client.createSubmitter(() => open), cv = file();
    answers.push(started, new Error('offline'));
    expect(await submit(submission(cv, 'tok'))).toEqual({ ok: false, reason: 'temporary' });
    answers.push({ status: 200, body: { ok: true, reference: 'APP-2026-000002' } });
    expect(await submit(submission(cv, null))).toEqual({ ok: true, reference: 'APP-2026-000002' });
    expect([calls.map((c) => c['action']), uploads.length, calls[2]?.['attempt_id']]).toEqual([['start', 'finalize', 'finalize'], 1, 'A1']);
  });
  it('a different CV, or no remembered attempt, needs a new verification', async () => {
    const { client } = await load();
    const submit = client.createSubmitter(() => open);
    expect(await submit(submission(file(), null))).toEqual({ ok: false, reason: 'verification' });
    answers.push(started, new Error('offline'));
    await submit(submission(file(), 'tok'));
    expect(await submit(submission(file(), null))).toEqual({ ok: false, reason: 'verification' });
    expect(calls.length).toBe(2);
  });
  it('refuses an upload address outside the backend, and reports each refusal in words the form can show', async () => {
    const { client } = await load();
    const submit = client.createSubmitter(() => open);
    answers.push({ status: 200, body: { ...started.body, upload: { url: 'https://elsewhere.example/upload' } } });
    expect(await submit(submission(file(), 'tok'))).toEqual({ ok: false, reason: 'temporary' });
    expect(uploads).toEqual([]);
    const got = [];
    for (const code of ['closed', 'disabled', 'rate_limited', 'bot_check_failed', 'anything']) { answers.push({ status: 400, body: { ok: false, code } }); got.push((await submit(submission(file(), 'tok')) as { reason: string }).reason); }
    expect(got).toEqual(['closed', 'disabled', 'tooMany', 'verification', 'temporary']);
    for (const code of ['notice_changed', 'cv_invalid']) { answers.push(started, { status: 409, body: { ok: false, code } }); got.push((await submit(submission(file(), 'tok')) as { reason: string }).reason); }
    expect(got.slice(5)).toEqual(['noticeChanged', 'cvRejected']);
    uploadStatus = 403; answers.push(started);
    expect(await submit(submission(file(), 'tok'))).toEqual({ ok: false, reason: 'temporary' });
  });
  it('sends nothing when the form is not open', async () => {
    const { client } = await load();
    expect(await client.createSubmitter(() => ({ accepting: false, reason: 'disabled' }))(submission(file(), 'tok'))).toEqual({ ok: false, reason: 'disabled' });
    expect(await client.createSubmitter(() => undefined)(submission(file(), 'tok'))).toEqual({ ok: false, reason: 'disabled' });
    expect(calls).toEqual([]);
  });
});
