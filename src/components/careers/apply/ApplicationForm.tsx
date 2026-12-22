import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { Link } from '@tanstack/react-router';
import { Button } from '@/components/ui/button';
import { Checkbox } from '@/components/ui/checkbox';
import {
  emptyValues, fieldOrder, limits, normalize, validateApplication,
  type ApplicationValues, type ConsentPurpose, type ErrorCode, type FailureReason, type FieldErrors, type FieldKey, type Lang, type SubmitApplication, type SubmitStage,
} from '@/lib/careers/application';
import { copy, type Copy } from '@/lib/careers/application-copy';
import { CvPicker } from './CvPicker';
import { Verification } from './Verification';

type Phase = { kind: 'form' } | { kind: 'submitting' } | { kind: 'failed'; reason: FailureReason | 'verificationNeeded' } | { kind: 'done'; reference: string | null };
const inputClass = 'mt-2 w-full min-w-0 rounded-sm border border-hairline bg-white px-4 py-3 text-sm text-navy focus:border-turquoise focus:outline-none focus-visible:ring-2 focus-visible:ring-turquoise/40 aria-invalid:border-destructive disabled:opacity-60';
const labelClass = 'block text-[11px] font-semibold uppercase tracking-[0.16em] text-ink-muted';

function message(t: Copy, field: FieldKey, code: ErrorCode): string {
  return t.errors[code].replace('{n}', field === 'cv' || field === 'consent' ? '' : String(limits[field]));
}

function failureText(t: Copy, reason: FailureReason | 'verificationNeeded'): string {
  switch (reason) {
    case 'closed': return t.closed;
    case 'disabled': return t.disabled;
    case 'noticeChanged': return t.noticeChanged;
    case 'cvRejected': return t.cvRejected;
    case 'tooMany': return t.tooMany;
    case 'verification': return t.verificationFailed;
    case 'verificationNeeded': return t.verificationNeeded;
    default: return t.failure;
  }
}
function progressText(t: Copy, stage: SubmitStage, percent: number): string {
  return stage === 'uploading' ? t.progressUploading.replace('{n}', String(percent)) : stage === 'finishing' ? t.progressFinishing : t.progressPreparing;
}

// Shown inside an ApplyShell with `confirmed`, whose main heading carries the thank-you line and receives focus.
export function ApplicationConfirmation({ lang, reference }: { lang: Lang; reference: string | null }) {
  const t = copy[lang];
  useEffect(() => document.getElementById('apply-heading')?.focus(), []);
  return (
    <section className="py-10" role="status" aria-labelledby="apply-heading" data-testid="apply-confirmation">
      <p className="text-navy">{t.thanksBody1}</p>
      <p className="mt-4 text-ink-muted">{t.thanksBody2}</p>
      {reference && (
        <p className="mt-8 border-l-2 border-turquoise pl-4 text-sm">
          <span className={labelClass}>{t.reference}</span>
          <span className="mt-1 block break-all font-medium text-navy">{reference}</span>
        </p>
      )}
      <Button asChild variant="outline" className="mt-8">
        <Link to="/careers">{t.back}</Link>
      </Button>
    </section>
  );
}

// The form keeps every value in component memory only. It sends nothing itself: the caller supplies `submit`.
// A changed CV always needs a new verification: the remembered upload is for exactly the file that was sent.
export function ApplicationForm({ slug, lang, submit, onDone, privacyNoticeVersion = null, additionalConsents = [], verificationSiteKey = null, notice = null, onNoticeChanged }: {
  slug: string;
  /** Called once the submission is confirmed, so the page can show the thank-you line as its main heading. */
  onDone?: () => void;
  lang: Lang;
  submit: SubmitApplication;
  privacyNoticeVersion?: string | null;
  additionalConsents?: ConsentPurpose[];
  /** Public key of the security verification; when given, a verification result is required for every new submission. */
  verificationSiteKey?: string | null;
  /** The Privacy Notice version in force, as named by the server; shown next to the consent. */
  notice?: { version: string; effectiveDate: string } | null;
  /** Called when the server reports that another version is now in force, so the page can ask again. */
  onNoticeChanged?: () => void;
}) {
  const t = copy[lang];
  const [values, setValues] = useState<ApplicationValues>(emptyValues);
  const [cv, setCv] = useState<File | null>(null);
  const [recruitment, setRecruitment] = useState(false);
  const [future, setFuture] = useState(false);
  const [additional, setAdditional] = useState<Record<string, boolean>>({});
  const [errors, setErrors] = useState<FieldErrors>({});
  const [phase, setPhase] = useState<Phase>({ kind: 'form' });
  const [token, setToken] = useState<string | null>(null);
  const [round, setRound] = useState(0);
  const [progress, setProgress] = useState<{ stage: SubmitStage; percent: number } | null>(null);
  const uploaded = useRef<File | null>(null);   // a CV already uploaded for an attempt that can still be completed
  const refs = useRef<Partial<Record<FieldKey, HTMLElement | null>>>({});
  const busy = phase.kind === 'submitting';
  const missingAdditional = additionalConsents.some((purpose) => purpose.required && !additional[purpose.key]);

  const set = (key: keyof ApplicationValues, value: string) => {
    setValues((current) => ({ ...current, [key]: value }));
    if (errors[key]) setErrors(({ [key]: _removed, ...rest }) => rest);
  };

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    if (busy) return;
    const clean = normalize(values);
    setValues(clean);
    const found = validateApplication(clean, cv, recruitment && !missingAdditional);
    setErrors(found);
    const first = fieldOrder.find((key) => found[key]);
    if (first || !cv) {
      if (first) refs.current[first]?.focus();
      return;
    }
    if (verificationSiteKey && !token && uploaded.current !== cv) {
      setPhase({ kind: 'failed', reason: 'verificationNeeded' });
      return;
    }
    setPhase({ kind: 'submitting' });
    setProgress({ stage: 'preparing', percent: 0 });
    try {
      const result = await submit({ slug, language: lang, values: clean, cv, consents: { recruitment: true, futureOpportunities: future, additional }, privacyNoticeVersion, verificationToken: token,
        onProgress: (stage, percent) => { if (stage === 'finishing') uploaded.current = cv; setProgress({ stage, percent }); } });
      if (result.ok) {
        setValues(emptyValues);
        setCv(null);
        setPhase({ kind: 'done', reference: result.reference });
        onDone?.();
      } else {
        setPhase({ kind: 'failed', reason: result.reason });
        if (result.reason !== 'temporary' && result.reason !== 'noticeChanged' && result.reason !== 'tooMany') uploaded.current = null;
        if (result.reason === 'noticeChanged') { setRecruitment(false); onNoticeChanged?.(); }
      }
    } catch {
      setPhase({ kind: 'failed', reason: 'temporary' });
    } finally {
      // A verification result works once: a new one is requested after every attempt.
      setProgress(null);
      setToken(null);
      setRound((n) => n + 1);
    }
  }

  if (phase.kind === 'done') return <ApplicationConfirmation lang={lang} reference={phase.reference} />;

  const text = (key: Exclude<keyof ApplicationValues, 'comments'>, label: string, extra: { type?: string; autoComplete: string; required?: boolean; placeholder?: string; hint?: string; inputMode?: 'email' | 'tel' | 'url' }) => {
    const error = errors[key];
    const described = [extra.hint ? `${key}-hint` : '', error ? `${key}-error` : ''].filter(Boolean).join(' ');
    return (
      <div className="min-w-0">
        <label htmlFor={`apply-${key}`} className={labelClass}>
          {label} {extra.required && <span aria-hidden="true" className="text-turquoise">*</span>}
        </label>
        <input
          id={`apply-${key}`}
          ref={(element) => { refs.current[key] = element; }}
          type={extra.type ?? 'text'}
          inputMode={extra.inputMode}
          autoComplete={extra.autoComplete}
          placeholder={extra.placeholder}
          aria-required={extra.required || undefined}
          aria-invalid={error ? true : undefined}
          aria-describedby={described || undefined}
          disabled={busy}
          value={values[key]}
          onChange={(event) => set(key, event.target.value)}
          className={inputClass}
        />
        {extra.hint && <p id={`${key}-hint`} className="mt-1 text-xs text-ink-muted">{extra.hint}</p>}
        {error && <p id={`${key}-error`} className="mt-1 text-sm text-destructive">{message(t, key, error)}</p>}
      </div>
    );
  };
  const section = (title: string, children: ReactNode) => (
    <section className="border-b border-hairline py-10">
      <h2 className="text-2xl">{title}</h2>
      <div className="mt-6 grid gap-5 md:grid-cols-2">{children}</div>
    </section>
  );
  const consent = (id: string, checked: boolean, onChange: (value: boolean) => void, label: string, required: boolean, focusKey?: FieldKey) => (
    <div className="grid grid-cols-[auto_minmax(0,1fr)] items-start gap-3">
      <Checkbox
        id={id}
        ref={focusKey ? (element) => { refs.current[focusKey] = element; } : undefined}
        checked={checked}
        disabled={busy}
        aria-required={required || undefined}
        aria-invalid={required && errors.consent && !checked ? true : undefined}
        aria-describedby={required && errors.consent ? 'consent-error' : undefined}
        onCheckedChange={(state) => onChange(state === true)}
        className="mt-1 h-5 w-5 focus-visible:ring-2 focus-visible:ring-turquoise"
      />
      <label htmlFor={id} className="cursor-pointer text-sm leading-relaxed text-navy">
        {label} {required ? <span aria-hidden="true" className="text-turquoise">*</span> : <span className="text-ink-muted">({t.optional})</span>}
      </label>
    </div>
  );
  const anyError = Object.keys(errors).length > 0;

  return (
    <form noValidate onSubmit={onSubmit} aria-busy={busy} data-testid="application-form">
      <p className="pt-8 text-base text-navy">{t.intro}</p>
      <p className="mt-2 text-xs text-ink-muted">{t.requiredNote}</p>
      <p role="alert" className={anyError ? 'mt-4 text-sm text-destructive' : 'sr-only'}>{anyError ? t.reviewFields : ''}</p>

      {section(t.personal, <>
        {text('firstName', t.firstName, { autoComplete: 'given-name', required: true })}
        {text('lastName', t.lastName, { autoComplete: 'family-name', required: true })}
        {text('email', t.email, { type: 'email', inputMode: 'email', autoComplete: 'email', required: true })}
        {text('phone', t.phone, { type: 'tel', inputMode: 'tel', autoComplete: 'tel', required: true, hint: t.phoneHint })}
        <div className="md:col-span-2">{text('location', t.location, { autoComplete: 'address-level2', required: true, placeholder: t.locationPlaceholder })}</div>
      </>)}

      {section(t.profile, <>
        <div className="md:col-span-2">{text('position', t.position, { autoComplete: 'organization-title', required: true })}</div>
        <div className="md:col-span-2">{text('linkedin', t.linkedin, { type: 'url', inputMode: 'url', autoComplete: 'url', placeholder: 'https://www.linkedin.com/in/…' })}</div>
      </>)}

      {section(t.cv, <>
        <div className="md:col-span-2">
          <CvPicker
            lang={lang}
            file={cv}
            error={errors.cv}
            disabled={busy}
            focusRef={(element) => { refs.current.cv = element; }}
            onChange={(file, problem) => {
              setCv(file);
              setErrors(({ cv: _removed, ...rest }) => (problem ? { ...rest, cv: problem } : rest));
            }}
          />
        </div>
        <div className="md:col-span-2">
          <label htmlFor="apply-comments" className={labelClass}>{t.comments}</label>
          <textarea
            id="apply-comments"
            ref={(element) => { refs.current.comments = element; }}
            rows={5}
            placeholder={t.commentsPlaceholder}
            aria-invalid={errors.comments ? true : undefined}
            aria-describedby={errors.comments ? 'comments-count comments-error' : 'comments-count'}
            disabled={busy}
            value={values.comments}
            onChange={(event) => set('comments', event.target.value)}
            className={inputClass}
          />
          <p id="comments-count" className="mt-1 text-xs text-ink-muted">{Array.from(values.comments).length.toLocaleString()} / {limits.comments.toLocaleString()}</p>
          {errors.comments && <p id="comments-error" className="mt-1 text-sm text-destructive">{message(t, 'comments', errors.comments)}</p>}
        </div>
      </>)}

      <section className="py-10">
        <h2 className="text-2xl">{t.privacy}</h2>
        <p className="mt-4 text-sm text-ink-muted">{t.confidentiality}</p>
        <p className="mt-3 text-sm text-ink-muted" data-testid="apply-transfer-note">{t.noticeTransfer}</p>
        <p className="mt-4 text-sm">
          <Link to="/careers/privacy" target="_blank" rel="noopener" className="font-medium text-navy underline underline-offset-4">{t.readNotice}</Link>
        </p>
        {notice && <p className="mt-2 text-xs text-ink-muted" data-testid="apply-notice-version">{t.noticeInForce.replace('{v}', notice.version).replace('{d}', notice.effectiveDate)}</p>}
        <div className="mt-6 space-y-5">
          {consent('consent-recruitment', recruitment, (value) => { setRecruitment(value); if (value) setErrors(({ consent: _removed, ...rest }) => rest); }, t.consentRecruitment, true, 'consent')}
          {additionalConsents.map((purpose) => (
            <div key={purpose.key}>
              {consent(`consent-${purpose.key}`, additional[purpose.key] === true, (value) => setAdditional((current) => ({ ...current, [purpose.key]: value })), purpose.label[lang], purpose.required)}
            </div>
          ))}
          {errors.consent && <p id="consent-error" className="text-sm text-destructive">{t.errors.consent}</p>}
          {consent('consent-future', future, setFuture, t.consentFuture, false)}
        </div>
      </section>

      {phase.kind === 'failed' && (
        <p role="alert" className="mb-6 border-l-2 border-destructive pl-4 text-sm text-destructive" data-testid="apply-failure">
          {failureText(t, phase.reason)}
        </p>
      )}
      {verificationSiteKey && (
        <div className="mb-6">
          <p className={labelClass}>{t.verification}</p>
          <div className="mt-2"><Verification siteKey={verificationSiteKey} lang={lang} round={round} onToken={setToken} /></div>
        </div>
      )}
      <div className="flex flex-wrap items-center gap-4">
        <Button type="submit" disabled={busy} className="min-h-11">{busy ? t.submitting : t.submit}</Button>
        <p role="status" aria-live="polite" className={busy && progress ? 'text-sm text-ink-muted' : 'sr-only'} data-testid="apply-progress">{busy ? (progress ? progressText(t, progress.stage, progress.percent) : t.submitting) : ''}</p>
      </div>
      {busy && progress && (
        <div role="progressbar" aria-label={t.cv} aria-valuemin={0} aria-valuemax={100} aria-valuenow={progress.percent} className="mt-4 h-1 w-full max-w-sm overflow-hidden rounded-sm bg-hairline">
          <div className="h-full bg-turquoise transition-[width] duration-200" style={{ width: `${progress.percent}%` }} />
        </div>
      )}
    </form>
  );
}
