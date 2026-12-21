// Initial request limits: conservative, configurable through CAREERS_LIMITS without a code change.
// "origin" is the caller's network address, kept only as a keyed daily hash. Offices and mobile carriers share
// addresses, so per-origin limits are generous enough for several real applicants; the per-vacancy and global
// limits bound total consumption whatever the origin claims to be.
export interface Limit { window: string; max: number }
export const defaultLimits = {
  context_origin: { window: '10 minutes', max: 60 },
  context_global: { window: '1 hour', max: 3000 },
  start_origin: { window: '10 minutes', max: 6 },
  start_origin_day: { window: '1 day', max: 20 },
  start_job: { window: '1 hour', max: 60 },
  start_global: { window: '1 hour', max: 200 },
  finalize_origin: { window: '10 minutes', max: 20 },
  finalize_attempt: { window: '10 minutes', max: 6 },
  finalize_global: { window: '1 hour', max: 600 },
  invalid_origin: { window: '10 minutes', max: 15 },
} satisfies Record<string, Limit>;
export type LimitName = keyof typeof defaultLimits;

export interface Config {
  allowedOrigins: string[];
  limits: Record<LimitName, Limit>;
  limitKey: string;
  attemptMinutes: number;      // lifetime of a submission attempt (1-60)
  maxOpenPerJob: number;       // upload addresses still usable per vacancy: every attempt of the last 135 minutes, finished or not
  maxOpenTotal: number;        // the same in total: at 10 MB each, 100 bound what can arrive in quarantine to 1 GB per 135 minutes
  quarantineBucket: string;
  releasedBucket: string;
  maxBytes: number;
  turnstileSiteKey?: string;   // public value, handed to the form with the context; without it no form is offered
}
export const defaults = { attemptMinutes: 15, maxOpenPerJob: 25, maxOpenTotal: 100, quarantineBucket: 'careers-cv-quarantine', releasedBucket: 'careers-cv', maxBytes: 10_485_760 };
