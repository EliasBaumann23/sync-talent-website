// Two-step sign-in (authenticator app) for staff. The decision of what a session may do is the database's
// (careers_role() answers only for a two-step session once enforcement is installed); this module only guides
// the person to the right screen and talks to the sign-in service with their own session.
import { supabase } from '@/integrations/supabase/client';

export type TwoStepState = 'verified' | 'challenge' | 'enrol';
export interface Authenticator { id: string; name: string; createdAt: string }

/** What the person must do next: nothing, enter a code, or register a first authenticator. */
export function twoStepState(currentLevel: string | null | undefined, verifiedAuthenticators: number): TwoStepState {
  if (currentLevel === 'aal2') return 'verified';
  return verifiedAuthenticators > 0 ? 'challenge' : 'enrol';
}
/** An authenticator may be removed only while another verified one remains: nobody removes their last one. */
export function canRemove(verifiedAuthenticators: number): boolean {
  return verifiedAuthenticators >= 2;
}
export const validCode = (code: string): boolean => /^\d{6}$/.test(code.trim());

export async function authenticators(): Promise<Authenticator[]> {
  const { data, error } = await supabase.auth.mfa.listFactors();
  if (error) throw new Error('Unable to read your authenticators.');
  return data.totp.map((f) => ({ id: f.id, name: f.friendly_name ?? 'Authenticator', createdAt: f.created_at }));
}
export async function currentTwoStepState(): Promise<{ state: TwoStepState; authenticators: Authenticator[] }> {
  const { data, error } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (error) throw new Error('Unable to check two-step sign-in.');
  const list = await authenticators();
  return { state: twoStepState(data.currentLevel, list.length), authenticators: list };
}
/** Starts registering an authenticator. Abandoned, unconfirmed attempts are removed first. */
export async function beginEnrolment(): Promise<{ id: string; qr: string; secret: string }> {
  const listed = await supabase.auth.mfa.listFactors();
  if (listed.error) throw new Error('Unable to read your authenticators.');
  for (const f of listed.data.all) if (f.factor_type === 'totp' && f.status !== 'verified') await supabase.auth.mfa.unenroll({ factorId: f.id });
  const { data, error } = await supabase.auth.mfa.enroll({ factorType: 'totp', friendlyName: `Authenticator ${new Date().toISOString().slice(0, 19).replace('T', ' ')}` });
  if (error) throw new Error(error.message);
  return { id: data.id, qr: data.totp.qr_code, secret: data.totp.secret };
}
export async function confirmCode(factorId: string, code: string): Promise<void> {
  if (!validCode(code)) throw new Error('Enter the six-digit code from your authenticator app.');
  const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code: code.trim() });
  if (error) throw new Error('That code was not accepted. Check the time on your device and try the next code.');
}
export async function removeAuthenticator(factorId: string): Promise<void> {
  const list = await authenticators();
  if (!canRemove(list.length)) throw new Error('Register another authenticator before removing this one.');
  const { error } = await supabase.auth.mfa.unenroll({ factorId });
  if (error) throw new Error(error.message);
}
