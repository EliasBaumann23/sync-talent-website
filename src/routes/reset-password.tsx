import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { useMutation } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Field, control } from '@/components/careers/Common';
import { clearRecovery, onRecovery, recoveryLink } from '@/lib/careers/recovery';
import { confirmCode, currentTwoStepState } from '@/lib/careers/two-step';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/reset-password')({
  head: () => {
    const head = pageHead({ path: '/reset-password', title: 'Reset Password | Sync Talent', description: 'Secure password recovery for Sync Talent administrators.' });
    return { ...head, meta: [...head.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  component: Reset,
});

type Stage = 'checking' | 'ready' | 'invalid';

function Reset() {
  const [stage, setStage] = useState<Stage>('checking');
  const [linkError, setLinkError] = useState<string | null>(null);
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  // With an authenticator registered, a recovery link alone is not enough: the new password also needs a code.
  const [factor, setFactor] = useState<string | null>(null);
  const [code, setCode] = useState('');

  useEffect(() => {
    let active = true;
    // getSession waits until the client has finished processing the link, so the
    // form is shown only for a recovery link that produced a signed-in session.
    const decide = async () => {
      const { data } = await supabase.auth.getSession();
      if (!active) return;
      const link = recoveryLink();
      setLinkError(link.error);
      const ready = link.recovery && !!data.session;
      if (ready) {
        try { const twoStep = await currentTwoStepState(); if (!active) return; setFactor(twoStep.state === 'challenge' ? twoStep.authenticators[0]?.id ?? null : null); } catch { if (!active) return; setFactor(null); }
      }
      setStage(ready ? 'ready' : 'invalid');
    };
    void decide();
    const stop = onRecovery(() => void decide());
    return () => { active = false; stop(); };
  }, []);

  const mutation = useMutation({
    mutationFn: async () => {
      if (password !== confirm) throw new Error('Passwords must match.');
      if (factor) { await confirmCode(factor, code); setFactor(null); }
      const { error } = await supabase.auth.updateUser({ password });
      if (error) throw error;
      clearRecovery();
      await supabase.auth.signOut();
    },
  });

  return (
    <main className="mx-auto max-w-md px-6 py-20">
      <h1 className="text-3xl">Set a new password</h1>
      {mutation.isSuccess ? (
        <p className="mt-6">Password updated. <Link to="/admin/login" className="underline">Sign in</Link></p>
      ) : stage === 'checking' ? (
        <p className="mt-6" role="status">Verifying your recovery link…</p>
      ) : stage === 'ready' ? (
        <form className="mt-8 space-y-5" onSubmit={(e) => { e.preventDefault(); mutation.mutate(); }}>
          <Field label="New password"><input className={control} type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} /></Field>
          <Field label="Confirm password"><input className={control} type="password" autoComplete="new-password" required value={confirm} onChange={(e) => setConfirm(e.target.value)} /></Field>
          {factor && <Field label="Six-digit code from your authenticator app"><input className={control} inputMode="numeric" autoComplete="one-time-code" maxLength={6} required value={code} onChange={(e) => setCode(e.target.value)} /></Field>}
          {mutation.error && <p role="alert" className="text-sm text-destructive">{mutation.error.message}</p>}
          <Button disabled={mutation.isPending}>{mutation.isPending ? 'Please wait…' : 'Update password'}</Button>
        </form>
      ) : (
        <p className="mt-6">{linkError ?? 'Open a valid password recovery link from your email.'} <Link to="/admin/login" className="underline">Request a new link</Link></p>
      )}
    </main>
  );
}
