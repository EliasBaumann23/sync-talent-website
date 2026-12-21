import { useEffect, useRef } from 'react';
import type { Lang } from '@/lib/careers/application';

// Cloudflare Turnstile, loaded only when an application form is actually shown. The site key is a public value that
// the server hands out with the form context. The widget yields a one-time token; the server verifies it.
interface TurnstileApi { render(el: HTMLElement, options: Record<string, unknown>): string; remove(id: string): void }
declare global { interface Window { turnstile?: TurnstileApi } }
const SCRIPT = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
let loading: Promise<TurnstileApi> | null = null;
function load(): Promise<TurnstileApi> {
  loading ??= new Promise<TurnstileApi>((resolve, reject) => {
    if (window.turnstile) return resolve(window.turnstile);
    const tag = document.createElement('script');
    tag.src = SCRIPT; tag.async = true; tag.defer = true;
    tag.onload = () => (window.turnstile ? resolve(window.turnstile) : reject(new Error('unavailable')));
    tag.onerror = () => { loading = null; reject(new Error('unavailable')); };
    document.head.appendChild(tag);
  });
  return loading;
}

/** `round` changes whenever a fresh token is needed (a token works once). */
export function Verification({ siteKey, lang, round, onToken }: { siteKey: string; lang: Lang; round: number; onToken: (token: string | null) => void }) {
  const box = useRef<HTMLDivElement>(null);
  const report = useRef(onToken);
  report.current = onToken;
  useEffect(() => {
    let id: string | null = null, gone = false;
    report.current(null);
    load().then((api) => {
      if (gone || !box.current) return;
      id = api.render(box.current, { sitekey: siteKey, action: 'careers_apply', language: lang, theme: 'light', appearance: 'always',
        callback: (token: string) => report.current(token), 'expired-callback': () => report.current(null), 'error-callback': () => report.current(null) });
    }).catch(() => report.current(null));
    return () => { gone = true; if (id && window.turnstile) window.turnstile.remove(id); };
  }, [siteKey, lang, round]);
  return <div ref={box} className="min-h-[65px]" data-testid="apply-verification" />;
}
