// Candidate application: client-side rules and the typed contract for the later server integration.
// These checks improve usability only; every security-relevant rule is enforced again on the server.
export type Lang = 'en' | 'es';
export const CV_MAX_BYTES = 10_485_760;

export interface ApplicationValues {
  firstName: string;
  lastName: string;
  email: string;
  phone: string;
  location: string;
  position: string;
  linkedin: string;
  comments: string;
}
export type FieldKey = keyof ApplicationValues | 'cv' | 'consent';
export type ErrorCode = 'required' | 'tooLong' | 'name' | 'email' | 'phone' | 'linkedin' | 'cvRequired' | 'cvType' | 'cvEmpty' | 'cvSize' | 'consent';
export type FieldErrors = Partial<Record<FieldKey, ErrorCode>>;

export const emptyValues: ApplicationValues = { firstName: '', lastName: '', email: '', phone: '', location: '', position: '', linkedin: '', comments: '' };
export const limits: Record<keyof ApplicationValues, number> = { firstName: 100, lastName: 100, email: 254, phone: 40, location: 160, position: 160, linkedin: 300, comments: 2000 };
export const fieldOrder: FieldKey[] = ['firstName', 'lastName', 'email', 'phone', 'location', 'position', 'linkedin', 'cv', 'comments', 'consent'];

const length = (value: string) => Array.from(value).length;

export function normalize(values: ApplicationValues): ApplicationValues {
  const out = { ...values };
  for (const key of Object.keys(out) as Array<keyof ApplicationValues>) out[key] = out[key].trim();
  return out;
}

export function validName(value: string): boolean {
  // Any script, accents, spaces, hyphens and apostrophes; only control characters and markup are refused.
  return /\p{L}/u.test(value) && !/[\p{Cc}<>]/u.test(value);
}
export function validEmail(value: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(value);
}
export function validPhone(value: string): boolean {
  if (!/^\+?[\d\s().\-/]+(?:\s*(?:ext\.?|x)\s*\d{1,6})?$/i.test(value)) return false;
  const digits = value.replace(/\D/g, '').length;
  return digits >= 7 && digits <= 20;
}
export function validLinkedIn(value: string): boolean {
  if (/\s/.test(value)) return false;
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase();
    return url.protocol === 'https:' && !url.username && !url.password && (host === 'linkedin.com' || host.endsWith('.linkedin.com')) && /^\/(in|pub)\/[^/]+/.test(url.pathname);
  } catch {
    return false;
  }
}

export function validateCv(file: Pick<File, 'name' | 'size' | 'type'> | null): ErrorCode | null {
  if (!file) return 'cvRequired';
  const pdf = /\.pdf$/i.test(file.name) && (file.type === 'application/pdf' || file.type === '');
  if (!pdf) return 'cvType';
  if (file.size === 0) return 'cvEmpty';
  if (file.size > CV_MAX_BYTES) return 'cvSize';
  return null;
}

export function validateApplication(input: ApplicationValues, cv: Pick<File, 'name' | 'size' | 'type'> | null, recruitmentConsent: boolean): FieldErrors {
  const v = normalize(input);
  const errors: FieldErrors = {};
  const required: Array<keyof ApplicationValues> = ['firstName', 'lastName', 'email', 'phone', 'location', 'position'];
  for (const key of required) if (!v[key]) errors[key] = 'required';
  for (const key of Object.keys(limits) as Array<keyof ApplicationValues>) if (!errors[key] && length(v[key]) > limits[key]) errors[key] = 'tooLong';
  if (!errors.firstName && !validName(v.firstName)) errors.firstName = 'name';
  if (!errors.lastName && !validName(v.lastName)) errors.lastName = 'name';
  if (!errors.email && !validEmail(v.email)) errors.email = 'email';
  if (!errors.phone && !validPhone(v.phone)) errors.phone = 'phone';
  if (v.linkedin && !errors.linkedin && !validLinkedIn(v.linkedin)) errors.linkedin = 'linkedin';
  const cvError = validateCv(cv);
  if (cvError) errors.cv = cvError;
  if (!recruitmentConsent) errors.consent = 'consent';
  return errors;
}

const ES = new Set(['de', 'la', 'el', 'en', 'y', 'los', 'las', 'del', 'para', 'con', 'una', 'un', 'que', 'por', 'se', 'su', 'como', 'más', 'nuestro', 'nuestra', 'gerente', 'experiencia', 'empresa', 'ventas', 'ingeniero', 'director', 'directora']);
const EN = new Set(['the', 'and', 'of', 'to', 'for', 'with', 'is', 'are', 'our', 'will', 'you', 'an', 'as', 'on', 'this', 'that', 'manager', 'experience', 'company', 'sales', 'engineer', 'head']);

// Vacancies carry no language field, so the language is read from the public vacancy text itself.
export function detectContentLanguage(text: string): Lang | null {
  let es = (text.match(/[ñ¿¡]/gi) ?? []).length * 2;
  let en = 0;
  for (const word of text.toLowerCase().match(/\p{L}+/gu) ?? []) {
    if (ES.has(word)) es += 1;
    else if (EN.has(word)) en += 1;
  }
  if (es + en < 3) return null;
  if (es >= en * 1.5) return 'es';
  if (en >= es * 1.5) return 'en';
  return null;
}

// Hierarchy: vacancy content, then browser language, then English.
export function initialLanguage(vacancyTexts: Array<string | null | undefined>, browserLanguages: readonly string[]): Lang {
  const fromContent = detectContentLanguage(vacancyTexts.filter(Boolean).join(' '));
  if (fromContent) return fromContent;
  for (const tag of browserLanguages) {
    const base = tag.toLowerCase().split('-')[0];
    if (base === 'es' || base === 'en') return base;
  }
  return 'en';
}

export function browserLanguages(): readonly string[] {
  return typeof navigator === 'undefined' ? [] : navigator.languages?.length ? navigator.languages : [navigator.language];
}

export function formatFileSize(bytes: number, lang: Lang): string {
  const locale = lang === 'es' ? 'es-MX' : 'en-US';
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024)).toLocaleString(locale)} KB`;
  return `${(bytes / (1024 * 1024)).toLocaleString(locale, { maximumFractionDigits: 1 })} MB`;
}

// ---- Contract for the later server integration (nothing here sends data) ----
export interface ConsentPurpose {
  key: string;
  required: boolean;
  label: Record<Lang, string>;
}
export interface PrivacyNoticeContent {
  version: string;
  effectiveDate: string;
  language: Lang;
  purposes: ConsentPurpose[];
  body: string;
}
export type SubmitStage = 'preparing' | 'uploading' | 'finishing';
export interface ApplicationSubmission {
  slug: string;
  language: Lang;
  values: ApplicationValues;
  cv: File;
  consents: { recruitment: true; futureOpportunities: boolean; additional: Record<string, boolean> };
  privacyNoticeVersion: string | null;
  /** One-time result of the security verification shown in the form; null where the form has none (previews). */
  verificationToken: string | null;
  onProgress?: (stage: SubmitStage, percent: number) => void;
}
export type FailureReason = 'temporary' | 'closed' | 'disabled' | 'noticeChanged' | 'cvRejected' | 'tooMany' | 'verification';
export type SubmissionResult = { ok: true; reference: string | null } | { ok: false; reason: FailureReason };
export type SubmitApplication = (submission: ApplicationSubmission) => Promise<SubmissionResult>;
