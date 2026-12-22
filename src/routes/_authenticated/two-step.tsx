import { createFileRoute, redirect, useNavigate } from '@tanstack/react-router';
import { useState } from 'react';
import { useMutation } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Logo } from '@/components/site/Logo';
import { Field, control } from '@/components/careers/Common';
import { EnrolAuthenticator } from '@/components/careers/TwoStep';
import { confirmCode, currentTwoStepState } from '@/lib/careers/two-step';
import { pageHead } from '@/lib/seo';

// Second step of the staff sign-in. A session that has only passed the password step lands here: it enters a code,
// or registers its first authenticator. The portal itself opens only for a two-step session.
export const Route = createFileRoute('/_authenticated/two-step')({
  head: () => {
    const h = pageHead({ path: '/two-step', title: 'Two-step sign-in | Sync Talent', description: 'Second step of the private Sync Talent portal sign-in.' });
    return { ...h, meta: [...h.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  beforeLoad: async () => {
    const twoStep = await currentTwoStepState();
    if (twoStep.state === 'verified') throw redirect({ to: '/admin' });
    return { twoStep };
  },
  component: TwoStep,
});

function TwoStep() {
  const { twoStep } = Route.useRouteContext();
  const navigate = useNavigate();
  const [code, setCode] = useState('');
  const enter = () => navigate({ to: '/admin', replace: true });
  const first = twoStep.authenticators[0];
  const verify = useMutation({ mutationFn: async () => { if (first) await confirmCode(first.id, code); }, onSuccess: enter });
  const leave = async () => { await supabase.auth.signOut(); await navigate({ to: '/admin/login', replace: true }); };
  return (
    <main className="mx-auto max-w-md px-6 py-16">
      <Logo />
      <p className="eyebrow mt-12">Private access</p>
      <h1 className="mt-4 text-3xl">{twoStep.state === 'challenge' ? 'Enter your code' : 'Set up two-step sign-in'}</h1>
      {twoStep.state === 'challenge' ? (
        <form className="mt-8 space-y-5" onSubmit={(e) => { e.preventDefault(); verify.mutate(); }}>
          <p className="text-sm text-muted-foreground">Open your authenticator app and enter the six-digit code for Sync Talent. Any of your registered authenticators works.</p>
          <Field label="Six-digit code"><input className={control} inputMode="numeric" autoComplete="one-time-code" maxLength={6} required autoFocus value={code} onChange={(e) => setCode(e.target.value)} /></Field>
          {verify.error && <p role="alert" className="text-sm text-destructive">{verify.error.message}</p>}
          <Button type="submit" className="w-full" disabled={verify.isPending}>{verify.isPending ? 'Please wait…' : 'Continue'}</Button>
        </form>
      ) : (
        <div className="mt-8 space-y-5">
          <p className="text-sm text-muted-foreground">The portal needs a code from an authenticator app at every sign-in. Register your first authenticator now; add a second one under Account Security afterwards.</p>
          <EnrolAuthenticator onDone={enter} />
        </div>
      )}
      <Button type="button" variant="link" className="mt-6 px-0" onClick={leave}>Sign out</Button>
    </main>
  );
}
