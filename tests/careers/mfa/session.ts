// staffOfSession and two-step sign-in: bun tests/careers/mfa/session.ts
import { sessionLevel, staffOfSession } from '../../../supabase/staged-functions/_shared/careers/session.ts';
const ID = '11111111-1111-4111-8111-111111111111';
const b64 = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const token = (claims: Record<string, unknown>) => `${b64({ alg: 'HS256' })}.${b64({ sub: ID, ...claims })}.signaturesignaturesignature`;
const db = (role: string | null) => ({ select: async () => (role ? [{ role }] : []) }) as never;
let asked = 0, failed = 0, n = 0;
const net = (answer: unknown, status = 200, user = 200): typeof fetch => (async (url: string | URL | Request) => {
  if (String(url).endsWith('/auth/v1/user')) return new Response(JSON.stringify({ id: ID }), { status: user });
  asked += 1; return new Response(JSON.stringify(answer), { status });
}) as typeof fetch;
const ok = (name: string, cond: boolean) => { n += 1; if (!cond) failed += 1; console.log(`${cond ? 'PASS' : 'FAIL'}  M${String(n).padStart(2, '0')} ${name}`); };
const go = (claims: Record<string, unknown>, role: string | null, f: typeof fetch) => staffOfSession('http://x', 'k', db(role), token(claims), f);

ok('the level is read from the token', sessionLevel(token({ aal: 'aal2' })) === 'aal2' && sessionLevel(token({})) === null && sessionLevel('not-a-token') === null);
asked = 0; ok('a two-step staff session is accepted without asking the database again', (await go({ aal: 'aal2' }, 'admin', net('admin')))?.role === 'admin' && asked === 0);
asked = 0; ok('before enforcement a password-only staff session is accepted, after the database confirmed the role', (await go({ aal: 'aal1' }, 'editor', net('editor')))?.role === 'editor' && asked === 1);
ok('after enforcement (the database answers no role) a password-only session is refused', (await go({ aal: 'aal1' }, 'admin', net(null))) === null);
ok('a token without a level is treated as password-only', (await go({}, 'admin', net(null))) === null);
ok('a role the database does not confirm is refused', (await go({ aal: 'aal1' }, 'admin', net('editor'))) === null);
ok('when the database cannot answer, the check fails closed', await go({ aal: 'aal1' }, 'admin', net({}, 500)).then(() => false, () => true));
ok('a two-step session of a person who is not staff is refused', (await go({ aal: 'aal2' }, null, net('admin'))) === null);
ok('a session the sign-in service refuses is refused', (await go({ aal: 'aal2' }, 'admin', net('admin', 200, 401))) === null);
console.log(`${n - failed} of ${n} passed`); process.exit(failed ? 1 : 0);
