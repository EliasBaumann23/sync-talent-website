// Development-only preview with fictional vacancies. Loaded only by the dev server; it is not part of a published build.
// Nothing here contacts a server: "submission" is a local timer.
import { useState } from 'react';
import { browserLanguages, initialLanguage, type Lang, type SubmitApplication } from '@/lib/careers/application';
import { ApplicationConfirmation, ApplicationForm } from './ApplicationForm';
import { ApplicationUnavailable, ApplyShell, type ApplyVacancy } from './ApplyShell';
import { PrivacyNotice } from './PrivacyNotice';

const fixtures: Record<string, ApplyVacancy & { summary: string }> = {
  english: { slug: 'fictional-plant-director', title: 'Plant Director (Fictional Test Vacancy)', location_display: 'Testville, Mexico', work_model: 'On-site', employment_type: 'Full-time', summary: 'The plant director will lead operations for our client and is responsible for the site.' },
  spanish: { slug: 'gerente-ficticio', title: 'Gerente de Planta (Vacante Ficticia de Prueba)', location_display: 'Ciudad de Prueba, México', work_model: 'Hybrid', employment_type: 'Part-time', summary: 'El gerente de planta dirige las operaciones de la empresa y es responsable de los resultados.' },
  neutral: { slug: 'fictional-neutral', title: 'Controller', location_display: 'Testville', work_model: null, employment_type: null, summary: '' },
};
const views = ['form', 'closed', 'disabled', 'external', 'confirmation', 'privacy'] as const;
const outcomes = ['success', 'failure', 'slow'] as const;

export default function DevPreview() {
  const [fixture, setFixture] = useState('english');
  const [view, setView] = useState<(typeof views)[number]>('form');
  const [done, setDone] = useState(false);
  const [outcome, setOutcome] = useState<(typeof outcomes)[number]>('success');
  const vacancy = fixtures[fixture] ?? fixtures['english']!;
  const [lang, setLang] = useState<Lang>(() => initialLanguage([vacancy.title, vacancy.summary], browserLanguages()));
  const choose = (name: string) => {
    const next = fixtures[name];
    if (!next) return;
    setFixture(name);
    setDone(false);
    setLang(initialLanguage([next.title, next.summary], browserLanguages()));
  };
  const submit: SubmitApplication = async () => {
    await new Promise((resolve) => setTimeout(resolve, outcome === 'slow' ? 600_000 : 900));
    return outcome === 'failure' ? { ok: false, reason: 'temporary' } : { ok: true, reference: 'TEST-REFERENCE-0000' };
  };
  const pick = <T extends string>(label: string, options: readonly T[], value: T, onChange: (value: T) => void) => (
    <label className="flex items-center gap-2 text-xs">
      {label}
      <select aria-label={label} value={value} onChange={(event) => onChange(event.target.value as T)} className="rounded-sm border border-hairline bg-white px-2 py-1">
        {options.map((option) => <option key={option}>{option}</option>)}
      </select>
    </label>
  );
  return (
    <>
      <div className="border-b border-hairline bg-secondary" data-testid="dev-preview-bar">
        <div className="container-x flex flex-wrap items-center gap-x-6 gap-y-2 py-3">
          <strong className="text-xs">Development preview · fictional data · nothing is sent, uploaded or stored</strong>
          {pick('Vacancy', Object.keys(fixtures), fixture, choose)}
          {pick('View', views, view, (next) => { setView(next); setDone(false); })}
          {pick('Outcome', outcomes, outcome, setOutcome)}
        </div>
      </div>
      {view === 'privacy' ? (
        <div className="container-x py-12"><div className="mx-auto max-w-3xl">
          <PrivacyNotice lang={lang} notice={{ version: 'TEST-0', effectiveDate: '2099-01-01', language: lang, purposes: [], body: '[Fictional placeholder. The approved notice text will be shown here.]' }} />
        </div></div>
      ) : (
        <ApplyShell lang={lang} onLangChange={setLang} vacancy={view === 'closed' ? undefined : vacancy} confirmed={view === 'confirmation' || (view === 'form' && done)}>
          {view === 'form' && <ApplicationForm key={fixture} slug={vacancy.slug} lang={lang} submit={submit} onDone={() => setDone(true)} />}
          {view === 'confirmation' && <ApplicationConfirmation lang={lang} reference="TEST-REFERENCE-0000" />}
          {(view === 'closed' || view === 'disabled') && <ApplicationUnavailable lang={lang} kind={view} vacancy={view === 'closed' ? undefined : vacancy} />}
          {view === 'external' && <ApplicationUnavailable lang={lang} kind="external" vacancy={vacancy} externalUrl="https://example.org/fictional-application" />}
        </ApplyShell>
      )}
    </>
  );
}
