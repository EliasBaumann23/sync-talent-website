// The caller's network address, as stated by the platform. Stage 4.2B security correction.
// Only `cf-connecting-ip` is used: on the hosted project a caller-sent value of that header is refused before it
// reaches the function (verified 19 Dec 2026). `x-forwarded-for` is NOT used: its first entries are written by the
// caller, and no platform document guarantees the last one. No valid address: the request is refused (fail closed),
// it never falls back to another header or to a shared bucket.
const V4 = /^(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(\.(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}$/;
const V6 = /^[0-9a-f:]{2,39}$/;
export function trustedCallerAddress(header: (name: string) => string | null): string | null {
  const raw = header('cf-connecting-ip');
  if (typeof raw !== 'string') return null;
  const v = raw.trim().toLowerCase();
  if (!v || v.length > 45) return null;
  if (V4.test(v)) return v;
  if (v.startsWith('::ffff:') && V4.test(v.slice(7))) return v;
  const groups = v.split(':');
  if (V6.test(v) && groups.length >= 3 && groups.length <= 8 && (v.includes('::') ? v.indexOf('::') === v.lastIndexOf('::') : groups.length === 8) && !v.includes(':::') && groups.every((g) => g.length <= 4)) return v;
  return null;
}
