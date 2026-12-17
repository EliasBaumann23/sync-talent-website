import type { ReactNode } from 'react';
import { Link } from '@tanstack/react-router';
import { Button } from '@/components/ui/button';
import type { Lang } from '@/lib/careers/application';
import { copy, vacancyTerm } from '@/lib/careers/application-copy';

export interface ApplyVacancy {
  slug: string;
  title: string;
  location_display?: string | null;
  work_model?: string | null;
  employment_type?: string | null;
}

export function LanguageSwitch({ lang, onChange }: { lang: Lang; onChange: (lang: Lang) => void }) {
  return (
    <div role="group" aria-label={copy[lang].language} className="inline-flex shrink-0 rounded-sm border border-hairline">
      {(['en', 'es'] as const).map((code) => (
        <button
          key={code}
          type="button"
          lang={code}
          aria-pressed={lang === code}
          aria-label={copy[code].langName}
          onClick={() => onChange(code)}
          className={`min-h-10 px-4 text-xs font-semibold uppercase tracking-[0.16em] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-turquoise ${lang === code ? 'bg-navy text-white' : 'bg-white text-ink-muted hover:text-navy'}`}
        >
          {code}
        </button>
      ))}
    </div>
  );
}

// Page frame shared by the form and every unavailable state. The vacancy title is shown as published, never translated.
// After a successful submission (`confirmed`) the thank-you line is the page's main heading.
export function ApplyShell({ lang, onLangChange, vacancy, confirmed = false, children }: { lang: Lang; onLangChange: (lang: Lang) => void; vacancy?: ApplyVacancy; confirmed?: boolean; children: ReactNode }) {
  const t = copy[lang];
  const location = vacancy?.location_display ?? null;
  const terms = vacancy ? [vacancyTerm(lang, vacancy.work_model), vacancyTerm(lang, vacancy.employment_type)].filter(Boolean) : [];
  return (
    <div lang={lang} className="container-x py-12 md:py-16">
      <div className="mx-auto max-w-3xl">
        <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-4">
          <nav aria-label={t.careers} className="min-w-0 text-sm">
            <Link to="/careers" className="text-ink-muted underline-offset-4 hover:text-navy hover:underline">
              ← {t.back}
            </Link>
          </nav>
          <LanguageSwitch lang={lang} onChange={onLangChange} />
        </div>
        <header className="mt-10 border-b border-hairline pb-8">
          <p className="eyebrow">{t.careers}</p>
          <h1 id="apply-heading" tabIndex={-1} className="mt-4 text-3xl focus:outline-none md:text-4xl">{confirmed ? t.thanksHeading : t.heading}</h1>
          {vacancy && (
            <>
              <p className="mt-5 break-words text-xl text-navy md:text-2xl" lang="">
                {vacancy.title}
              </p>
              {(location || terms.length > 0) && (
                <p className="mt-2 text-sm text-ink-muted">
                  {location && <span lang="">{location}</span>}
                  {location && terms.length > 0 ? ' · ' : ''}
                  {terms.join(' · ')}
                </p>
              )}
            </>
          )}
        </header>
        {children}
      </div>
    </div>
  );
}

export function ApplicationUnavailable({ lang, kind, vacancy, externalUrl }: { lang: Lang; kind: 'closed' | 'disabled' | 'external'; vacancy?: ApplyVacancy; externalUrl?: string }) {
  const t = copy[lang];
  return (
    <section className="py-10" data-testid={`apply-${kind}`}>
      {kind === 'closed' && <h2 className="text-2xl">{t.unavailableHeading}</h2>}
      <p role="status" className="mt-4 text-base text-navy">
        {kind === 'closed' ? t.closed : kind === 'disabled' ? t.disabled : t.externalNote}
      </p>
      <div className="mt-8 flex flex-wrap gap-3">
        {kind === 'external' && externalUrl && (
          <Button asChild>
            <a href={externalUrl} target="_blank" rel="noopener noreferrer">
              {t.externalAction}
            </a>
          </Button>
        )}
        {vacancy && kind !== 'closed' && (
          <Button asChild variant="outline">
            <Link to="/careers/$slug" params={{ slug: vacancy.slug }}>
              {t.viewPosition}
            </Link>
          </Button>
        )}
        <Button asChild variant="outline">
          <Link to="/careers">{t.back}</Link>
        </Button>
      </div>
    </section>
  );
}
