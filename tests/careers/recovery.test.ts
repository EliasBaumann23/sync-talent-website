import { describe, expect, it, vi } from 'vitest';

vi.mock('@/integrations/supabase/client', () => ({ supabase: { auth: { onAuthStateChange: vi.fn() } } }));

import { readRecoveryHash } from '@/lib/careers/recovery';

describe('password recovery link', () => {
  it('accepts a recovery link that carries a session token', () => {
    expect(readRecoveryHash('#access_token=abc&refresh_token=def&type=recovery')).toEqual({ recovery: true, error: null });
  });
  it('does not treat a recovery marker without a token as a recovery', () => {
    expect(readRecoveryHash('#type=recovery').recovery).toBe(false);
  });
  it('does not treat other sign-in links or an empty address as a recovery', () => {
    expect(readRecoveryHash('#access_token=abc&type=magiclink').recovery).toBe(false);
    expect(readRecoveryHash('').recovery).toBe(false);
  });
  it('reports an expired or already used link', () => {
    const link = readRecoveryHash('#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired');
    expect(link.recovery).toBe(false);
    expect(link.error).toMatch(/expired or was already used/);
  });
});
