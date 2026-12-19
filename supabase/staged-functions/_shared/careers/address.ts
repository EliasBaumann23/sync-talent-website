// The caller's network address, as stated by the platform. Stage 4.2B security correction, revised after review.
// Only `cf-connecting-ip` is used: on the hosted project a caller-sent value of that header is refused before it
// reaches the function (verified 19 Dec 2026). `x-forwarded-for` is NOT used: its first entries are written by the
// caller, and no platform document guarantees the last one. No valid address: the request is refused (fail closed),
// it never falls back to another header or to a shared bucket.
//
// Every address is parsed completely and returned in ONE canonical spelling, so the same caller can never appear as
// two identities: IPv4 as dotted decimal without leading zeros; IPv6 as eight lower-case groups without leading zeros
// and without "::" (2001:db8:0:0:0:0:0:1); an IPv4-mapped IPv6 address (::ffff:a.b.c.d) as that IPv4 address.
// Refused: zone identifiers (%eth0), ports, brackets, prefixes (/64), lists, the unspecified address.
const V4 = /^(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(\.(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}$/;
const GROUP = /^[0-9a-f]{1,4}$/;

function parseV6(v: string): number[] | null {
  if (!/^[0-9a-f:.]{2,45}$/.test(v) || !v.includes(':')) return null;
  let s = v; const tail: number[] = [];
  if (s.includes('.')) {                                   // embedded IPv4 in the last 32 bits
    const cut = s.lastIndexOf(':'), quad = s.slice(cut + 1);
    if (!V4.test(quad)) return null;
    const o = quad.split('.').map(Number) as [number, number, number, number];
    tail.push(o[0] * 256 + o[1], o[2] * 256 + o[3]);
    s = s.slice(0, cut + 1);
    if (!s.endsWith('::')) s = s.slice(0, -1);             // drop the separator, keep a "::"
    if (!s) return null;
  }
  const halves = s.split('::');
  if (halves.length > 2) return null;                      // "::" at most once
  const head = halves[0] ? halves[0].split(':') : [], rest = halves.length === 2 ? (halves[1] ? halves[1].split(':') : []) : null;
  if (![...head, ...(rest ?? [])].every((g) => GROUP.test(g))) return null;   // also refuses a single leading or trailing colon
  const need = 8 - tail.length;
  if (rest === null ? head.length !== need : head.length + rest.length > need - 1) return null;   // "::" stands for at least one group
  const zeros = rest === null ? [] : new Array<number>(need - head.length - rest.length).fill(0);
  return [...head.map((g) => parseInt(g, 16)), ...zeros, ...(rest ?? []).map((g) => parseInt(g, 16)), ...tail];
}

export function trustedCallerAddress(header: (name: string) => string | null): string | null {
  const raw = header('cf-connecting-ip');
  if (typeof raw !== 'string') return null;
  const v = raw.trim().toLowerCase();
  if (!v || v.length > 45) return null;
  if (V4.test(v)) return v;
  const g = parseV6(v);
  if (!g || g.every((x) => x === 0)) return null;
  if (g.slice(0, 5).every((x) => x === 0) && g[5] === 0xffff) return `${g[6]! >> 8}.${g[6]! & 255}.${g[7]! >> 8}.${g[7]! & 255}`;
  return g.map((x) => x.toString(16)).join(':');
}

/** What request limits are counted against. One IPv6 subscriber controls a whole /64 (2^64 addresses), so IPv6
 *  callers are counted per /64 network; IPv4 callers per address. Takes the canonical form returned above. */
export function limitIdentity(address: string): string {
  return address.includes(':') ? `${address.split(':').slice(0, 4).join(':')}::/64` : address;
}
