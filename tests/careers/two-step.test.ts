import { describe, expect, it, vi } from 'vitest';
vi.mock('@/integrations/supabase/client', () => ({ supabase: {} }));
import { canRemove, twoStepState, validCode } from '@/lib/careers/two-step';

describe('two-step sign-in guidance', () => {
  it('a password-only session with an authenticator must enter a code', () => { expect(twoStepState('aal1', 1)).toBe('challenge'); });
  it('a password-only session without an authenticator must register one', () => { expect(twoStepState('aal1', 0)).toBe('enrol'); expect(twoStepState(null, 0)).toBe('enrol'); });
  it('only a two-step session is treated as verified', () => { expect(twoStepState('aal2', 2)).toBe('verified'); expect(twoStepState('aal1', 2)).not.toBe('verified'); });
  it('the last authenticator cannot be removed', () => { expect(canRemove(1)).toBe(false); expect(canRemove(0)).toBe(false); expect(canRemove(2)).toBe(true); });
  it('a code is exactly six digits', () => { expect(validCode('123456')).toBe(true); expect(validCode(' 123456 ')).toBe(true); expect(validCode('12345')).toBe(false); expect(validCode('12345a')).toBe(false); });
});
