import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Field, control } from '@/components/careers/Common';
import { authenticators, beginEnrolment, canRemove, confirmCode, removeAuthenticator } from '@/lib/careers/two-step';

const KEY = ['careers-two-step'];

/** Registers one authenticator: QR code, the key for manual entry, and confirmation with a code. */
export function EnrolAuthenticator({ onDone, label = 'Set up authenticator' }: { onDone: () => void | Promise<void>; label?: string }) {
  const [pending, setPending] = useState<{ id: string; qr: string; secret: string } | null>(null);
  const [code, setCode] = useState('');
  const begin = useMutation({ mutationFn: beginEnrolment, onSuccess: setPending });
  const confirm = useMutation({
    mutationFn: async () => { if (pending) await confirmCode(pending.id, code); },
    onSuccess: async () => { setPending(null); setCode(''); await onDone(); },
  });
  if (!pending) return (
    <div>
      <Button disabled={begin.isPending} onClick={() => begin.mutate()}>{label}</Button>
      {begin.error && <p role="alert" className="mt-3 text-sm text-destructive">{begin.error.message}</p>}
    </div>
  );
  return (
    <form className="space-y-5" onSubmit={(e) => { e.preventDefault(); confirm.mutate(); }}>
      <p className="text-sm text-muted-foreground">Scan this code with an authenticator app, then enter the six-digit code it shows.</p>
      <img src={pending.qr} alt="QR code for your authenticator app" className="h-48 w-48 bg-white" />
      <p className="break-all text-xs text-muted-foreground">Manual entry key: <span className="font-mono">{pending.secret}</span></p>
      <Field label="Six-digit code"><input className={control} inputMode="numeric" autoComplete="one-time-code" maxLength={6} required value={code} onChange={(e) => setCode(e.target.value)} /></Field>
      {confirm.error && <p role="alert" className="text-sm text-destructive">{confirm.error.message}</p>}
      <Button type="submit" disabled={confirm.isPending}>Confirm authenticator</Button>
    </form>
  );
}

/** Account Security: the person's authenticators, a second one for recovery, and removal while another remains. */
export function TwoStepSettings() {
  const qc = useQueryClient();
  const list = useQuery({ queryKey: KEY, queryFn: authenticators });
  const remove = useMutation({ mutationFn: removeAuthenticator, onSuccess: () => qc.invalidateQueries({ queryKey: KEY }) });
  const items = list.data ?? [];
  return (
    <section className="mt-12 max-w-lg border-t border-border pt-8">
      <h2 className="text-xl">Two-step sign-in</h2>
      <p className="mt-3 text-sm text-muted-foreground">Every sign-in needs a code from an authenticator app. Register two authenticators on different devices: the second one is your way back in if the first is lost.</p>
      {list.error && <p role="alert" className="mt-4 text-sm text-destructive">{list.error.message}</p>}
      <ul className="mt-5 space-y-3">
        {items.map((a) => (
          <li key={a.id} className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-4 border border-border p-3">
            <span className="min-w-0 truncate text-sm">{a.name}</span>
            <Button variant="outline" size="sm" disabled={!canRemove(items.length) || remove.isPending} onClick={() => remove.mutate(a.id)}>Remove</Button>
          </li>
        ))}
      </ul>
      {list.isSuccess && items.length < 2 && <p role="status" className="mt-4 text-sm text-navy">{items.length === 0 ? 'No authenticator is registered yet.' : 'Only one authenticator is registered. Add a second one for recovery.'}</p>}
      {remove.error && <p role="alert" className="mt-3 text-sm text-destructive">{remove.error.message}</p>}
      {list.isSuccess && items.length < 3 && <div className="mt-6"><EnrolAuthenticator label={items.length === 0 ? 'Set up authenticator' : 'Add another authenticator'} onDone={() => qc.invalidateQueries({ queryKey: KEY })} /></div>}
    </section>
  );
}
