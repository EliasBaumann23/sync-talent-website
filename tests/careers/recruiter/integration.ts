// Isolated database test of the recruiter workspace: the same data-access code the portal uses, against the local
// hosted-like database with the real migrations, policies, column permissions and triggers. FICTIONAL data only.
import { createHmac } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import type { Database } from '@/integrations/supabase/types';
import { isTestPosition, supabaseRecruiterApi } from '@/lib/careers/recruiter-data';
import { consentSummary, emptyFilters, type Filters } from '@/lib/careers/recruiter';

const ids = JSON.parse(readFileSync('/tmp/careers-sql/ids.json', 'utf8').trim()) as Record<string, string>;
const users = { admin: '11111111-1111-4111-8111-111111111111', editor: '22222222-2222-4222-8222-222222222222', outsider: '33333333-3333-4333-8333-333333333333', inactive: '44444444-4444-4444-8444-444444444444' };
const b64 = (v: string | Buffer) => Buffer.from(v).toString('base64url');
function token(sub: string): string {
  const body = `${b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' }))}.${b64(JSON.stringify({ role: 'authenticated', sub, exp: Math.floor(Date.now() / 1000) + 3600 }))}`;
  return `${body}.${b64(createHmac('sha256', process.env['JWT_SECRET'] ?? '').update(body).digest())}`;
}
function client(sub: string | null): SupabaseClient<Database> {
  return createClient<Database>('http://127.0.0.1:3999', 'local', {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      fetch: (input, init) => {
        const headers = new Headers(init?.headers);
        headers.delete('apikey');
        if (sub) headers.set('Authorization', `Bearer ${token(sub)}`); else headers.delete('Authorization');
        return fetch(String(input).replace('/rest/v1/', '/'), { ...init, headers });
      },
    },
  });
}
const results: Array<[string, boolean, string]> = [];
async function check(name: string, run: () => Promise<unknown>) {
  try { const detail = await run(); results.push([name, true, typeof detail === 'string' ? detail : '']); } catch (error) { results.push([name, false, error instanceof Error ? error.message : String(error)]); }
}
function eq(actual: unknown, expected: unknown, what = '') { const a = JSON.stringify(actual), e = JSON.stringify(expected); if (a !== e) throw new Error(`${what} expected ${e}, got ${a}`); }
async function refused(run: () => Promise<unknown>, what: string) { let ok = false; try { await run(); } catch { ok = true; } if (!ok) throw new Error(`${what} was not refused`); }
const f = (over: Partial<Filters>): Filters => ({ ...emptyFilters, ...over });
const page = { offset: 0, limit: 25 };

const admin = supabaseRecruiterApi(client(users.admin)), editor = supabaseRecruiterApi(client(users.editor));
const rawEditor = client(users.editor), rawAdmin = client(users.admin);
const refs = async (api: typeof admin, filters: Filters, p = page) => { const r = await api.list(filters, p); return { total: r.total, ids: r.rows.map((x) => Object.entries(ids).find(([, v]) => v === x.id)?.[0]) }; };

await check('03 Admin and Editor read the same authorized applications', async () => {
  eq(await refs(admin, emptyFilters), { total: 5, ids: ['a5', 'a4', 'a3', 'a2', 'a1'] }, 'admin list');
  eq(await refs(editor, emptyFilters), { total: 5, ids: ['a5', 'a4', 'a3', 'a2', 'a1'] }, 'editor list');
});
await check('09 Counters match the records', async () => eq(await admin.counts(), { new: 1, in_review: 1, shortlisted: 1, interview: 0, hired: 1, rejected: 1, withdrawn: 0 }));
await check('10 Search by name, email, reference, position, location', async () => {
  eq((await refs(admin, f({ search: 'bruno' }))).ids, ['a2'], 'first name');
  eq((await refs(admin, f({ search: 'ana ejemplo' }))).ids, ['a3', 'a1'], 'two words');
  eq((await refs(admin, f({ search: "O'Example" }))).ids, ['a4'], 'apostrophe');
  eq((await refs(admin, f({ search: 'diego@example' }))).ids, ['a4'], 'email');
  eq((await refs(admin, f({ search: 'sales engineer' }))).ids, ['a5', 'a4', 'a3'], 'position');
  eq((await refs(admin, f({ search: 'sampleton' }))).ids, ['a2'], 'location');
  const one = (await admin.list(emptyFilters, page)).rows[4];
  eq((await refs(admin, f({ search: one?.reference ?? 'x' }))).ids, ['a1'], 'reference');
  eq((await refs(admin, f({ search: 'ana), id.neq.(x' }))).total, 0, 'filter syntax in the search text is treated as text');
  eq((await refs(admin, f({ search: '%' }))).total, 5, 'wildcard-only search is ignored');
});
await check('10 Filters: position, status, source, date range, CV status', async () => {
  eq((await refs(admin, f({ jobId: ids['job1'] ?? '' }))).ids, ['a2', 'a1'], 'position');
  eq((await refs(admin, f({ status: 'rejected' }))).ids, ['a4'], 'status');
  eq((await refs(admin, f({ source: 'historical_import' }))).ids, ['a4'], 'source');
  const today = new Date(), d = (n: number) => { const x = new Date(today.getTime() + n * 86_400_000); return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}`; };
  eq((await refs(admin, f({ from: d(0), to: d(0) }))).total, 5, 'today');
  eq((await refs(admin, f({ from: d(1) }))).total, 0, 'from tomorrow');
  eq((await refs(admin, f({ to: d(-1) }))).total, 0, 'until yesterday');
  eq((await refs(admin, f({ cv: 'available' }))).ids, ['a1'], 'available');
  eq((await refs(admin, f({ cv: 'pending' }))).ids, ['a2'], 'pending');
  eq((await refs(admin, f({ cv: 'quarantined' }))).ids, ['a3'], 'quarantined');
  eq((await refs(admin, f({ cv: 'none' }))).ids, ['a5', 'a4'], 'no CV');
  eq((await refs(admin, f({ cv: 'scanning' }))).total, 0, 'scanning');
  eq((await refs(admin, f({ cv: 'available', search: 'ana', jobId: ids['job1'] ?? '' }))).ids, ['a1'], 'combined');
});
await check('11 Pagination and per-status loading are bounded and stable', async () => {
  eq(await refs(admin, emptyFilters, { offset: 0, limit: 2 }), { total: 5, ids: ['a5', 'a4'] });
  eq(await refs(admin, emptyFilters, { offset: 2, limit: 2 }), { total: 5, ids: ['a3', 'a2'] });
  const col = await admin.list(emptyFilters, { status: 'new', offset: 0, limit: 10 });
  eq([col.total, col.rows.length], [1, 1], 'column');
});
await check('16/26/28 Detail shows authorized fields; documents expose metadata only', async () => {
  const d = await editor.detail(ids['a1'] ?? '');
  if (!d) throw new Error('missing');
  eq([d.first_name, d.email, d.location, d.position?.title, d.documents.length], ['Ana', 'ana@example.invalid', 'Testville, MX', 'Plant Director (Fictional)', 1]);
  eq(Object.keys(d.documents[0] ?? {}).sort(), ['created_at', 'deleted_at', 'detected_type', 'id', 'inspection_status', 'original_filename', 'released_at', 'scan_status', 'size_bytes']);
  for (const column of ['storage_path', 'bucket', 'sha256', 'scan_engine']) {
    const r = await rawEditor.from('careers_application_documents').select(column).limit(1);
    if (!r.error) throw new Error(`${column} is readable by staff`);
  }
  const grants = await rawAdmin.from('careers_download_grants').insert({ document_id: d.documents[0]?.id, application_id: d.id, actor_user_id: users.admin, token_sha256: 'a'.repeat(64), expires_at: new Date(Date.now() + 60000).toISOString() } as never);
  if (!grants.error) throw new Error('a download grant could be created from the browser session');
});
await check('17 Related applications follow the candidate identity only', async () => {
  eq((await admin.detail(ids['a1'] ?? ''))?.related.map((r) => r.id), [ids['a3']]);
  eq((await admin.detail(ids['a2'] ?? ''))?.related, []);
  eq((await admin.detail(ids['a5'] ?? ''))?.related, [], 'anonymized has no candidate link');
});
await check('24 Consent: granted, declined, withdrawn, not recorded', async () => {
  const a1 = await admin.detail(ids['a1'] ?? ''), a2 = await admin.detail(ids['a2'] ?? ''), a4 = await admin.detail(ids['a4'] ?? '');
  eq([consentSummary(a1?.consents ?? [], 'recruitment').state, consentSummary(a1?.consents ?? [], 'talent_pool').state], ['granted', 'withdrawn']);
  eq(consentSummary(a2?.consents ?? [], 'talent_pool').state, 'declined');
  eq([consentSummary(a4?.consents ?? [], 'recruitment').state, a1?.consents[0]?.notice_version], ['not_recorded', 'TEST-1']);
});
await check('18 Editor moves an application between open stages; one history entry by the Editor', async () => {
  eq(await editor.changeStatus(ids['a2'] ?? '', 'in_review', 'interview'), 'ok');
  const d = await admin.detail(ids['a2'] ?? '');
  const changes = d?.events.filter((e) => e.event_type === 'status_changed' && e.actor_user_id === users.editor) ?? [];
  eq([d?.status, changes.length, changes[0]?.detail], ['interview', 1, { to: 'interview', from: 'in_review' }]);
});
await check('12 Concurrent change: a stale status change is refused and overwrites nothing', async () => {
  eq(await editor.changeStatus(ids['a2'] ?? '', 'in_review', 'shortlisted'), 'conflict');
  eq((await admin.detail(ids['a2'] ?? ''))?.status, 'interview');
});
await check('19/20 Editor cannot set Hired, Rejected or Withdrawn', async () => {
  for (const to of ['hired', 'rejected', 'withdrawn'] as const) await refused(() => editor.changeStatus(ids['a2'] ?? '', 'interview', to), `editor → ${to}`);
  eq((await admin.detail(ids['a2'] ?? ''))?.status, 'interview');
});
await check('21 Editor cannot reopen; Admin can set a terminal stage and reopen', async () => {
  await refused(() => editor.changeStatus(ids['a4'] ?? '', 'rejected', 'in_review'), 'editor reopen');
  eq(await admin.changeStatus(ids['a2'] ?? '', 'interview', 'hired'), 'ok');
  eq(await admin.changeStatus(ids['a4'] ?? '', 'rejected', 'in_review'), 'ok');
  eq([(await admin.detail(ids['a2'] ?? ''))?.status, (await admin.detail(ids['a4'] ?? ''))?.status], ['hired', 'in_review']);
});
await check('25 An anonymized application cannot be changed, even by Admin', async () => {
  await refused(() => admin.changeStatus(ids['a5'] ?? '', 'hired', 'in_review'), 'anonymized change');
  const d = await admin.detail(ids['a5'] ?? '');
  eq([d?.status, d?.first_name, d?.email, !!d?.anonymized_at], ['hired', null, null, true]);
});
await check('22 Notes: added by staff, authorship set by the database, never edited or deleted', async () => {
  await editor.addNote(ids['a1'] ?? '', '  Fictional note <b>plain</b>  ');
  await refused(() => editor.addNote(ids['a1'] ?? '', '   '), 'blank note');
  const forged = await rawEditor.from('careers_application_notes').insert({ application_id: ids['a1'], body: 'x', author_user_id: users.admin } as never);
  if (!forged.error) throw new Error('a note could be written under another author');
  const d = await admin.detail(ids['a1'] ?? '');
  eq(d?.notes.map((n) => [n.body, n.author_user_id]), [['Fictional note <b>plain</b>', users.editor]]);
  const noteId = d?.notes[0]?.id ?? '';
  const upd = await rawAdmin.from('careers_application_notes').update({ body: 'changed' } as never).eq('id', noteId).select('id');
  const del = await rawAdmin.from('careers_application_notes').delete().eq('id', noteId).select('id');
  if (!upd.error || !del.error) throw new Error('a note could be edited or deleted');
  eq((await admin.detail(ids['a1'] ?? ''))?.notes.length, 1);
});
await check('23 Activity history holds the events the database recorded', async () => {
  const d = await admin.detail(ids['a1'] ?? '');
  const types = (d?.events ?? []).map((e) => e.event_type);
  for (const t of ['submitted', 'document_received', 'document_released', 'consent_granted', 'note_added']) if (!types.includes(t)) throw new Error(`missing ${t}`);
  eq(types.filter((t) => t === 'note_added').length, 1, 'one note event');
  const forged = await rawAdmin.from('careers_application_events').insert({ application_id: ids['a1'], event_type: 'status_changed', detail: {} } as never);
  if (!forged.error) throw new Error('staff could write a history entry');
});
await check('05 Direct changes outside the permitted operations are rejected', async () => {
  const tries = [
    rawEditor.from('careers_applications').update({ submitted_email: 'x@example.invalid' } as never).eq('id', ids['a1'] ?? '').select('id'),
    rawAdmin.from('careers_applications').update({ anonymized_at: null } as never).eq('id', ids['a5'] ?? '').select('id'),
    rawAdmin.from('careers_applications').delete().eq('id', ids['a1'] ?? '').select('id'),
    rawAdmin.from('careers_applications').insert({ job_id: ids['job1'], source: 'manual', language: 'en', match_status: 'new' } as never),
    rawEditor.from('careers_candidates').update({ first_name: 'x' } as never).neq('id', users.admin).select('id'),
    rawAdmin.from('careers_application_documents').update({ scan_status: 'clean' } as never).neq('id', users.admin).select('id'),
    rawAdmin.from('careers_consents').insert({ application_id: ids['a4'], purpose: 'recruitment', action: 'granted', notice_id: users.admin, language: 'en', provenance: 'web_form' } as never),
  ];
  const outcome = await Promise.all(tries);
  outcome.forEach((r, i) => { if (!r.error && (r.data as unknown[] | null)?.length !== 0) throw new Error(`attempt ${i + 1} was accepted`); });
  eq((await admin.detail(ids['a1'] ?? ''))?.email, 'ana@example.invalid');
});
for (const [who, sub] of [['a signed-in account without a Careers role', users.outsider], ['deactivated staff', users.inactive]] as const) {
  await check(`02 ${who}: sees nothing and changes nothing`, async () => {
    const api = supabaseRecruiterApi(client(sub));
    eq(Object.values(await api.counts()).reduce((a, b) => a + b, 0), 0, 'counters');
    eq((await api.list(emptyFilters, page)).total, 0, 'list');
    eq(await api.detail(ids['a1'] ?? ''), null, 'detail');
    eq(await api.detail('00000000-0000-4000-8000-000000000000'), null, 'same answer for a record that does not exist');
    eq(await api.changeStatus(ids['a1'] ?? '', 'new', 'in_review'), 'conflict', 'status change matched no row');
    await refused(() => api.addNote(ids['a1'] ?? '', 'x'), 'note');
    eq((await admin.detail(ids['a1'] ?? ''))?.status, 'new');
  });
}
await check('01/30 Without a session nothing is readable or writable', async () => {
  const api = supabaseRecruiterApi(client(null));
  await refused(() => api.counts(), 'counters');
  await refused(() => api.list(emptyFilters, page), 'list');
  await refused(() => api.detail(ids['a1'] ?? ''), 'detail');
  await refused(() => api.changeStatus(ids['a1'] ?? '', 'new', 'in_review'), 'status');
  await refused(() => api.addNote(ids['a1'] ?? '', 'x'), 'note');
});

// ---- Package 5: fictional acceptance-test records and consent withdrawal ----
const psql = (q: string) => { const r = Bun.spawnSync(['psql', '-h', '/tmp/careers-sql', '-p', '5499', '-U', 'postgres', '-qAt', '-v', 'ON_ERROR_STOP=1', '-c', q]); if (r.exitCode !== 0) throw new Error(r.stderr.toString().slice(0, 300)); return r.stdout.toString().trim(); };
await check('P1 Fictional acceptance-test applications are listed and labelled but never counted', async () => {
  const before = await admin.counts();
  const t = psql(`SET ROLE service_role;
    WITH j AS (INSERT INTO public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,status,application_method,reference)
      SELECT 'acceptance-test-fictional',title||' T',function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,status,application_method,'T-'||reference FROM public.careers_jobs WHERE id='${ids['job1']}' RETURNING id)
    INSERT INTO public.careers_applications(job_id,candidate_id,match_status,status,language,source,submitted_first_name,submitted_last_name,submitted_email) SELECT id,(SELECT candidate_id FROM public.careers_applications WHERE id='${ids['a2']}'),'new','new','en','manual','Test','Fictional','t@example.invalid' FROM j RETURNING id;`).split('\n').pop() ?? '';
  psql(`SET ROLE service_role; INSERT INTO public.careers_consents(application_id,purpose,action,notice_id,language,provenance) SELECT '${t}','talent_pool','granted',id,'en','web_form' FROM public.careers_privacy_notices LIMIT 1;`);
  ids['t1'] = t;
  eq(await admin.counts(), before, 'counters');
  const listed = (await admin.list(emptyFilters, page)).rows.find((r) => r.id === t);
  eq([!!listed, isTestPosition(listed?.position), isTestPosition((await admin.detail(t))?.position), isTestPosition((await admin.detail(ids['a1'] ?? ''))?.position)], [true, true, true, false], 'label');
});
await check('P2 Withdrawal of the future-opportunities consent: Admin only, only while that consent is in force, recorded by the database with the Admin as author and in the history', async () => {
  const t = ids['t1'] ?? '';
  await refused(() => editor.withdrawFutureConsent(t), 'editor');
  await refused(() => admin.withdrawFutureConsent(ids['a4'] ?? ''), 'no consent recorded');
  await admin.withdrawFutureConsent(t);
  const d = await admin.detail(t);
  eq(consentSummary(d?.consents ?? [], 'talent_pool').state, 'withdrawn', 'state');
  eq(psql(`SELECT recorded_by||'|'||provenance||'|'||(candidate_id IS NOT NULL) FROM public.careers_consents WHERE application_id='${t}' AND action='withdrawn'`), `${users.admin}|staff_recorded|true`, 'author');
  eq(d?.events.some((e) => e.event_type === 'consent_withdrawn' && e.actor_user_id === users.admin), true, 'history');
  await refused(() => admin.withdrawFutureConsent(t), 'second withdrawal');
});
await check('P3 Acceptance-test vacancies (Migration E): only an Admin may create one; never public; the marker cannot be added or removed', async () => {
  const row = (slug: string) => ({ slug, title: 'Fictional', application_method: 'native' });
  const e = await rawEditor.from('careers_jobs').insert(row('acceptance-test-by-editor') as never); eq(/Only an Admin/.test(e.error?.message ?? ''), true, 'editor');
  const a = await rawAdmin.from('careers_jobs').insert(row('acceptance-test-by-admin') as never); eq(a.error, null, 'admin');
  const r1 = await rawAdmin.from('careers_jobs').update({ slug: 'renamed-by-admin' } as never).eq('slug', 'acceptance-test-by-admin'); eq(/marker of a vacancy is permanent/.test(r1.error?.message ?? ''), true, 'marker removal');
  const r2 = await rawAdmin.from('careers_jobs').update({ slug: 'acceptance-test-gained' } as never).eq('id', ids['job1'] ?? ''); eq(/marker of a vacancy is permanent/.test(r2.error?.message ?? ''), true, 'marker added');
  const pub = await client(null).rpc('careers_public_jobs', { job_slug: 'acceptance-test-by-admin' } as never); eq(pub.data, [], 'visitor');
});

for (const [name, ok, detail] of results) console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `\n      ${detail}`}`);
const failures = results.filter(([, ok]) => !ok).length;
console.log(`\n${results.length - failures} passed, ${failures} failed (isolated local database, fictional data)`);
process.exit(failures ? 1 : 0);
