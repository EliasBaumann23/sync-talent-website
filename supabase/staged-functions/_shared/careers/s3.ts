// The four S3 requests the backup needs (put, get, delete, list), signed with AWS Signature Version 4.
// Used against Cloudflare R2 (region "auto", path-style addresses). No library: a few lines of standard cryptography.
import type { BackupStore } from './backup.ts';

const enc = new TextEncoder();
const hex = (b: ArrayBuffer) => Array.from(new Uint8Array(b), (x) => x.toString(16).padStart(2, '0')).join('');
const sha = async (data: Uint8Array | string) => hex(await crypto.subtle.digest('SHA-256', (typeof data === 'string' ? enc.encode(data) : data) as BufferSource));
async function hmac(key: ArrayBuffer | Uint8Array, msg: string): Promise<ArrayBuffer> {
  return crypto.subtle.sign('HMAC', await crypto.subtle.importKey('raw', key as BufferSource, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']), enc.encode(msg));
}
const rfc3986 = (v: string) => encodeURIComponent(v).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
export interface SignInput { method: string; host: string; path: string; query?: Record<string, string>; headers?: Record<string, string>; payloadHash: string; amzDate: string; region: string; service: string; accessKeyId: string; secretAccessKey: string }
/** Returns every header to send, "authorization" included. `path` is already URI-encoded; `amzDate` is YYYYMMDDTHHMMSSZ. */
export async function signV4(i: SignInput): Promise<Record<string, string>> {
  const headers: Record<string, string> = { host: i.host, 'x-amz-content-sha256': i.payloadHash, 'x-amz-date': i.amzDate };
  for (const [k, v] of Object.entries(i.headers ?? {})) headers[k.toLowerCase()] = v.trim();
  const names = Object.keys(headers).sort(), signed = names.join(';');
  const query = Object.entries(i.query ?? {}).map(([k, v]) => `${rfc3986(k)}=${rfc3986(v)}`).sort().join('&');
  const canonical = [i.method, i.path, query, ...names.map((n) => `${n}:${headers[n]}`), '', signed, i.payloadHash].join('\n');
  const day = i.amzDate.slice(0, 8), scope = `${day}/${i.region}/${i.service}/aws4_request`;
  const toSign = ['AWS4-HMAC-SHA256', i.amzDate, scope, await sha(canonical)].join('\n');
  let k: ArrayBuffer = await hmac(enc.encode(`AWS4${i.secretAccessKey}`), day);
  for (const part of [i.region, i.service, 'aws4_request']) k = await hmac(k, part);
  const { host: _host, ...send } = headers;
  return { ...send, authorization: `AWS4-HMAC-SHA256 Credential=${i.accessKeyId}/${scope}, SignedHeaders=${signed}, Signature=${hex(await hmac(k, toSign))}` };
}

export interface R2Config { endpoint: string; bucket: string; accessKeyId: string; secretAccessKey: string }
/** The names (never the values) of the settings that are missing or malformed. Empty: usable. */
export const r2Problems = (c: R2Config): string[] => [
  ...(/^https:\/\/[a-z0-9.-]+$/.test(c.endpoint) ? [] : ['CAREERS_R2_ENDPOINT']),
  ...(/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/.test(c.bucket) ? [] : ['CAREERS_R2_BUCKET']),
  ...(/^[\x21-\x7e]{16,128}$/.test(c.accessKeyId) ? [] : ['CAREERS_R2_ACCESS_KEY_ID']),
  ...(/^[\x21-\x7e]{32,256}$/.test(c.secretAccessKey) ? [] : ['CAREERS_R2_SECRET_ACCESS_KEY']),
];
export const r2Configured = (c: R2Config) => r2Problems(c).length === 0;
export function r2Store(c: R2Config, fetchFn: typeof fetch = fetch, timeoutMs = 20_000, now: () => Date = () => new Date()): BackupStore {
  const host = new URL(c.endpoint).host;
  const call = async (method: string, key: string | null, body: Uint8Array | null, query?: Record<string, string>): Promise<Response> => {
    const path = `/${c.bucket}${key === null ? '' : `/${key.split('/').map(rfc3986).join('/')}`}`;
    const payloadHash = await sha(body ?? '');
    const headers = await signV4({ method, host, path, query, payloadHash, amzDate: now().toISOString().replace(/[-:]|\.\d{3}/g, ''), region: 'auto', service: 's3', accessKeyId: c.accessKeyId, secretAccessKey: c.secretAccessKey });
    const qs = query ? `?${Object.entries(query).map(([k, v]) => `${rfc3986(k)}=${rfc3986(v)}`).sort().join('&')}` : '';
    return fetchFn(`${c.endpoint}${path}${qs}`, { method, headers, body: body as BodyInit | null, signal: AbortSignal.timeout(timeoutMs) });
  };
  const fail = async (res: Response, what: string): Promise<never> => { await res.body?.cancel(); throw new Error(`backup store ${what} failed (${res.status})`); };
  return {
    async put(key, bytes) { const r = await call('PUT', key, bytes); if (!r.ok) await fail(r, 'write'); await r.body?.cancel(); },
    async get(key) { const r = await call('GET', key, null); if (r.status === 404) { await r.body?.cancel(); return null; } if (!r.ok) await fail(r, 'read'); return new Uint8Array(await r.arrayBuffer()); },
    async remove(key) { const r = await call('DELETE', key, null); if (!r.ok && r.status !== 404) await fail(r, 'delete'); await r.body?.cancel(); },
    async list(prefix) {
      const keys: string[] = []; let token: string | undefined;
      for (let page = 0; page < 50; page++) {
        const r = await call('GET', null, null, { 'list-type': '2', prefix, ...(token ? { 'continuation-token': token } : {}) });
        if (!r.ok) await fail(r, 'list');
        const xml = await r.text();
        for (const m of xml.matchAll(/<Key>([^<]*)<\/Key>/g)) keys.push(m[1]!.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'"));
        token = /<IsTruncated>true<\/IsTruncated>/.test(xml) ? /<NextContinuationToken>([^<]+)<\/NextContinuationToken>/.exec(xml)?.[1] : undefined;
        if (!token) return keys;
      }
      throw new Error('backup store list incomplete');   // never a short list: recovery and reconciliation rely on completeness
    },
  };
}
