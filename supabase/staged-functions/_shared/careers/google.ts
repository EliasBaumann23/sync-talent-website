// Short-lived, audience-bound Google identity token for calling the private inspection service (Cloud Run with
// "require authentication"). The function signs a five-minute assertion with the service account's key and exchanges
// it at Google's token endpoint for an identity token valid about one hour and usable ONLY for the named audience.
// The service account has one permission: invoking that one service. Nothing here is logged, and errors never carry
// key material, assertions, tokens or Google's response text.
const TOKEN_URL = 'https://oauth2.googleapis.com/token';   // fixed: never taken from the key file
const b64url = (data: Uint8Array | string) => btoa(typeof data === 'string' ? data : String.fromCharCode(...data)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const fromB64url = (s: string) => atob(s.replace(/-/g, '+').replace(/_/g, '/'));

export function googleIdToken(serviceAccountKeyJson: string, audience: string, fetchFn: typeof fetch = fetch, nowMs: () => number = () => Date.now()): () => Promise<string> {
  let cached: { token: string; exp: number } | null = null;
  let key: Promise<{ signer: CryptoKey; email: string; kid: string }> | null = null;
  const load = async () => {
    const k = JSON.parse(serviceAccountKeyJson) as Record<string, unknown>;
    const pem = k['private_key'], email = k['client_email'], kid = k['private_key_id'];
    if (typeof pem !== 'string' || typeof email !== 'string' || !/^[^@\s]+@[^@\s]+\.iam\.gserviceaccount\.com$/.test(email)) throw new Error('key');
    const der = Uint8Array.from(atob(pem.replace(/-----[A-Z ]+-----/g, '').replace(/\s+/g, '')), (c) => c.charCodeAt(0));
    const signer = await crypto.subtle.importKey('pkcs8', der as BufferSource, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
    return { signer, email, kid: typeof kid === 'string' ? kid : '' };
  };
  return async () => {
    const now = Math.floor(nowMs() / 1000);
    if (cached && cached.exp - now > 300) return cached.token;
    try {
      if (!/^https:\/\/[a-z0-9.-]+$/.test(audience)) throw new Error('audience');
      const { signer, email, kid } = await (key ??= load());
      const unsigned = `${b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT', ...(kid ? { kid } : {}) }))}.${b64url(JSON.stringify({ iss: email, sub: email, aud: TOKEN_URL, iat: now, exp: now + 300, target_audience: audience }))}`;
      const signature = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', signer, new TextEncoder().encode(unsigned)));
      const res = await fetchFn(TOKEN_URL, { method: 'POST', signal: AbortSignal.timeout(8000), headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${unsigned}.${b64url(signature)}` }) });
      if (!res.ok) { await res.body?.cancel(); throw new Error('exchange'); }
      const token = ((await res.json()) as Record<string, unknown>)['id_token'];
      if (typeof token !== 'string' || token.split('.').length !== 3) throw new Error('answer');
      // Not a signature check (Cloud Run does that): only that this is the token we asked for, so a wrong one is never sent on.
      const claims = JSON.parse(fromB64url(token.split('.')[1]!)) as Record<string, unknown>;
      if (claims['aud'] !== audience || typeof claims['exp'] !== 'number' || claims['exp'] <= now + 60) throw new Error('claims');
      cached = { token, exp: claims['exp'] };
      return token;
    } catch {
      cached = null; key = null;
      throw new Error('scanner_auth_unavailable');   // deliberately without a cause
    }
  };
}
