import { describe, expect, it } from 'vitest';
import { CV_MAX_BYTES, detectContentLanguage, emptyValues, initialLanguage, normalize, validateApplication, validateCv, validLinkedIn, validPhone, type ApplicationValues } from '../../src/lib/careers/application';
import { copy } from '../../src/lib/careers/application-copy';

const pdf = { name: 'cv.pdf', size: 1000, type: 'application/pdf' };
const good: ApplicationValues = { ...emptyValues, firstName: 'María José', lastName: "O'Brien-Müller", email: 'candidate@example.org', phone: '+41 44 123 45 67', location: 'Zürich, Switzerland', position: 'Plant Director' };

describe('candidate application rules', () => {
  it('accepts a complete application and treats optional fields as optional', () => {
    expect(validateApplication(good, pdf, true)).toEqual({});
  });
  it('requires the six mandatory fields, the CV and the recruitment consent', () => {
    expect(validateApplication({ ...emptyValues, firstName: '   ' }, null, false)).toEqual({ firstName: 'required', lastName: 'required', email: 'required', phone: 'required', location: 'required', position: 'required', cv: 'cvRequired', consent: 'consent' });
  });
  it('trims surrounding whitespace', () => {
    expect(normalize({ ...good, firstName: '  Ana  ' }).firstName).toBe('Ana');
  });
  it('enforces the length limits', () => {
    expect(validateApplication({ ...good, firstName: 'a'.repeat(101), location: 'b'.repeat(161), position: 'c'.repeat(161), comments: 'd'.repeat(2001), email: `${'e'.repeat(250)}@x.org` }, pdf, true)).toEqual({ firstName: 'tooLong', location: 'tooLong', position: 'tooLong', comments: 'tooLong', email: 'tooLong' });
    expect(validateApplication({ ...good, firstName: 'a'.repeat(100), comments: 'd'.repeat(2000) }, pdf, true)).toEqual({});
  });
  it('supports international names', () => {
    for (const name of ['Søren', '李小龙', 'Nguyễn Thị', 'Jean-Luc', "D'Angelo", 'محمد', 'Renée de la Cruz']) expect(validateApplication({ ...good, firstName: name }, pdf, true)).toEqual({});
  });
  it('refuses invalid email addresses', () => {
    for (const email of ['nobody', 'a@b', 'a b@c.org', '@c.org']) expect(validateApplication({ ...good, email }, pdf, true)).toEqual({ email: 'email' });
  });
  it('supports international telephone formats without assuming a country', () => {
    for (const phone of ['+52 222 123 4567', '+1 (415) 555-0100', '0044 20 7946 0958', '222 123 4567', '+49-89-1234567 ext. 12', '+81 3.1234.5678']) expect(validPhone(phone)).toBe(true);
    for (const phone of ['12345', 'call me', '+52 abc 1234567', '1'.repeat(21)]) expect(validPhone(phone)).toBe(false);
  });
  it('validates LinkedIn only when provided and only as an https profile address', () => {
    expect(validLinkedIn('https://www.linkedin.com/in/some-person')).toBe(true);
    expect(validLinkedIn('https://mx.linkedin.com/in/alguien/')).toBe(true);
    for (const url of ['http://www.linkedin.com/in/x', 'https://linkedin.com.evil.example/in/x', 'https://www.linkedin.com/company/x', 'https://example.org/in/x', 'linkedin.com/in/x', 'https://www.linkedin.com/in/']) {
      expect(validateApplication({ ...good, linkedin: url }, pdf, true)).toEqual({ linkedin: 'linkedin' });
    }
  });
  it('accepts only non-empty PDF files of at most 10 MB', () => {
    expect(CV_MAX_BYTES).toBe(10485760);
    expect(validateCv({ name: 'cv.PDF', size: CV_MAX_BYTES, type: 'application/pdf' })).toBeNull();
    expect(validateCv({ name: 'cv.pdf', size: CV_MAX_BYTES + 1, type: 'application/pdf' })).toBe('cvSize');
    expect(validateCv({ name: 'cv.pdf', size: 0, type: 'application/pdf' })).toBe('cvEmpty');
    expect(validateCv({ name: 'cv.docx', size: 10, type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' })).toBe('cvType');
    expect(validateCv({ name: 'cv.pdf', size: 10, type: 'image/png' })).toBe('cvType');
    expect(validateCv({ name: 'cv.pdf.exe', size: 10, type: 'application/pdf' })).toBe('cvType');
    expect(validateCv(null)).toBe('cvRequired');
  });
  it('keeps the recruitment consent mandatory', () => {
    expect(validateApplication(good, pdf, false)).toEqual({ consent: 'consent' });
  });
});

describe('application language', () => {
  it('follows vacancy content, then browser language, then English', () => {
    expect(initialLanguage(['Gerente de Planta', 'Dirige las operaciones de la empresa en México'], ['en-US'])).toBe('es');
    expect(initialLanguage(['Plant Director', 'Leads the operations of the company and is responsible for the site'], ['es-MX'])).toBe('en');
    expect(initialLanguage(['Controller'], ['de-CH', 'es-MX', 'en'])).toBe('es');
    expect(initialLanguage(['Controller'], ['en-GB'])).toBe('en');
    expect(initialLanguage([], ['de-CH', 'fr'])).toBe('en');
    expect(initialLanguage([null, undefined], [])).toBe('en');
    expect(detectContentLanguage('Controller')).toBeNull();
  });
  it('has the same complete wording in both languages', () => {
    const keys = (o: object): string[] => Object.entries(o).flatMap(([k, v]) => (typeof v === 'object' ? keys(v).map((x) => `${k}.${x}`) : [k]));
    expect(keys(copy.es)).toEqual(keys(copy.en));
    const flat = (o: object): string[] => Object.values(o).flatMap((v) => (typeof v === 'object' ? flat(v) : [v as string]));
    expect(flat(copy.en).every(Boolean) && flat(copy.es).every(Boolean)).toBe(true);
    expect(copy.es.heading).toBe('Postúlate a esta posición');
    expect(copy.en.errors.cvSize).toBe('Your CV must not exceed 10 MB.');
  });
});
