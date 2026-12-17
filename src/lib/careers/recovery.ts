import { supabase } from '@/integrations/supabase/client';

/**
 * The Supabase client consumes the recovery link (and strips it from the address bar)
 * while the app is still loading, before the reset page mounts. This module is imported
 * by the root route so the link is recorded at startup and the page can read it later.
 */
export type RecoveryLink = { recovery: boolean; error: string | null };

export function readRecoveryHash(hash: string): RecoveryLink {
  const params = new URLSearchParams(hash.replace(/^#/, ''));
  if (params.get('error') || params.get('error_code')) {
    return {
      recovery: false,
      error: params.get('error_code') === 'otp_expired'
        ? 'This recovery link has expired or was already used. Recovery links work once.'
        : 'This recovery link could not be verified.',
    };
  }
  return { recovery: params.get('type') === 'recovery' && Boolean(params.get('access_token')), error: null };
}

const MARKER = 'sync-careers-recovery';
const MARKER_LIFETIME_MS = 15 * 60 * 1000;
const listeners = new Set<() => void>();
let link: RecoveryLink = { recovery: false, error: null };

function mark() {
  link = { recovery: true, error: null };
  try { sessionStorage.setItem(MARKER, String(Date.now())); } catch { /* storage blocked: keep it in memory */ }
  listeners.forEach((listener) => listener());
}

export function clearRecovery() {
  link = { recovery: false, error: null };
  try { sessionStorage.removeItem(MARKER); } catch { /* nothing stored */ }
}

export function recoveryLink(): RecoveryLink {
  return link;
}

export function onRecovery(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

if (typeof window !== 'undefined') {
  const fromUrl = readRecoveryHash(window.location.hash);
  if (fromUrl.recovery) mark();
  else if (fromUrl.error) link = fromUrl;
  else {
    // A reload of the reset page keeps the recovery for a short time, in this tab only.
    try {
      const stored = Number(sessionStorage.getItem(MARKER));
      if (stored && Date.now() - stored < MARKER_LIFETIME_MS) link = { recovery: true, error: null };
      else sessionStorage.removeItem(MARKER);
    } catch { /* storage blocked */ }
  }
  supabase.auth.onAuthStateChange((event) => {
    if (event === 'PASSWORD_RECOVERY') mark();
    if (event === 'SIGNED_OUT') clearRecovery();
  });
}
