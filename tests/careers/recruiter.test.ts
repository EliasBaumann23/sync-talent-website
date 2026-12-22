import { describe, expect, it } from 'vitest';
import { actorLabel, candidateName, consentSummary, currentDocument, cvState, describeEvent, safeProfileLink, searchTokens, statusTransitions } from '@/lib/careers/recruiter';
import { copy, vacancyTerm } from '@/lib/careers/application-copy';

const doc = (inspection_status: string, scan_status: string, extra: { released_at?: string | null; deleted_at?: string | null } = {}) => ({ inspection_status, scan_status, released_at: null, deleted_at: null, ...extra });
const to = (role: string, status: string, anonymized = false) => statusTransitions(role, status, anonymized).map((t) => t.to);

describe('recruitment stages by role', () => {
  it('Editor moves applications between open stages only', () => {
    expect(to('editor', 'new')).toEqual(['in_review', 'shortlisted', 'interview']);
    expect(to('editor', 'interview')).toEqual(['new', 'in_review', 'shortlisted']);
  });
  it('Editor cannot set or reopen Hired, Rejected or Withdrawn', () => {
    for (const status of ['hired', 'rejected', 'withdrawn']) expect(to('editor', status)).toEqual([]);
  });
  it('Admin may set terminal stages and reopen, always with confirmation', () => {
    const fromNew = statusTransitions('admin', 'new', false);
    expect(fromNew.map((t) => t.to)).toEqual(['in_review', 'shortlisted', 'interview', 'hired', 'rejected', 'withdrawn']);
    expect(fromNew.filter((t) => t.confirm).map((t) => t.to)).toEqual(['hired', 'rejected', 'withdrawn']);
    expect(statusTransitions('admin', 'rejected', false).every((t) => t.confirm)).toBe(true);
    expect(to('admin', 'rejected')).toContain('in_review');
  });
  it('nobody changes an anonymized application, and other roles get nothing', () => {
    expect(to('admin', 'new', true)).toEqual([]);
    expect(to('viewer', 'new')).toEqual([]);
    expect(to('admin', 'archived')).toEqual([]);
  });
});

describe('CV security indicator', () => {
  it('is Available only when inspected, clean and released', () => {
    expect(cvState(doc('passed', 'clean', { released_at: '2099-01-01' }))).toBe('available');
    expect(cvState(doc('passed', 'clean'))).toBe('scanning');
    expect(cvState(doc('passed', 'pending'))).toBe('scanning');
    expect(cvState(doc('pending', 'clean'))).toBe('pending');
    expect(cvState(doc('pending', 'pending'))).toBe('pending');
  });
  it('maps blocked and removed files', () => {
    expect(cvState(doc('rejected', 'pending'))).toBe('rejected');
    expect(cvState(doc('passed', 'infected'))).toBe('quarantined');
    expect(cvState(doc('passed', 'failed'))).toBe('quarantined');
    expect(cvState(doc('passed', 'clean', { released_at: '2099-01-01', deleted_at: '2099-01-02' }))).toBe('removed');
    expect(cvState(null)).toBe('none');
  });
  it('treats unknown or inconsistent states as unavailable', () => {
    expect(cvState(doc('mystery', 'clean'))).toBe('unavailable');
    expect(cvState(doc('passed', 'approved'))).toBe('unavailable');
    expect(cvState(doc('pending', 'clean', { released_at: '2099-01-01' }))).toBe('unavailable');
    expect(cvState(doc('passed', 'infected', { released_at: '2099-01-01' }))).toBe('unavailable');
  });
  it('prefers the CV that has not been removed', () => {
    const live = { ...doc('passed', 'pending'), created_at: '2099-01-01' }, removed = { ...doc('passed', 'clean', { deleted_at: '2099-02-02' }), created_at: '2099-02-01' };
    expect(currentDocument([removed, live])).toBe(live);
    expect(currentDocument([removed])).toBe(removed);
    expect(currentDocument([])).toBeNull();
  });
});

describe('consent', () => {
  const rec = (purpose: string, action: string, recorded_at: string) => ({ purpose, action, recorded_at, provenance: 'web_form', notice_version: 'v1' });
  it('distinguishes granted, declined, withdrawn and not recorded; never infers consent', () => {
    const records = [rec('recruitment', 'granted', '2099-01-01'), rec('talent_pool', 'granted', '2099-01-01'), rec('talent_pool', 'withdrawn', '2099-03-01')];
    expect(consentSummary(records, 'recruitment').state).toBe('granted');
    expect(consentSummary(records, 'talent_pool').state).toBe('withdrawn');
    expect(consentSummary([rec('talent_pool', 'declined', '2099-01-01')], 'talent_pool').state).toBe('declined');
    expect(consentSummary([], 'recruitment').state).toBe('not_recorded');
    expect(consentSummary([rec('recruitment', 'implied', '2099-01-01')], 'recruitment').state).toBe('not_recorded');
  });
});

describe('display safety', () => {
  it('links only plain https LinkedIn profiles', () => {
    expect(safeProfileLink('https://www.linkedin.com/in/someone')).toBe('https://www.linkedin.com/in/someone');
    for (const bad of ['javascript:alert(1)', 'http://www.linkedin.com/in/x', 'https://linkedin.com.evil.example/in/x', 'https://user:pw@linkedin.com/in/x', 'not a url', null]) expect(safeProfileLink(bad)).toBeNull();
  });
  it('removes search characters with a special meaning and caps the words', () => {
    expect(searchTokens('  Ana  "Lo%pez*"  \\ ')).toEqual(['Ana', 'Lo', 'pez']);
    expect(searchTokens('a b c d e f g')).toHaveLength(5);
  });
  it('shows recorded activity without technical payloads', () => {
    expect(describeEvent({ id: '1', event_type: 'status_changed', detail: { from: 'new', to: 'in_review' }, actor_user_id: null, created_at: '' })).toEqual({ title: 'Status changed', note: 'New → In Review' });
    expect(describeEvent({ id: '2', event_type: 'cv_download_authorized', detail: { grant_id: 'secret', document_id: 'x' }, actor_user_id: null, created_at: '' })).toEqual({ title: 'CV download authorized', note: null });
    expect(describeEvent({ id: '3', event_type: 'something_new', detail: { token: 'secret' }, actor_user_id: null, created_at: '' })).toEqual({ title: 'Something new', note: null });
    expect([actorLabel(null, 'me'), actorLabel('me', 'me'), actorLabel('x', 'me')]).toEqual(['System', 'You', 'Another staff member']);
    expect(candidateName('Ana', 'Ejemplo', true)).toBe('Anonymized applicant');
  });
});

describe('approved candidate-page refinements', () => {
  it('translates structured vacancy details for Spanish only', () => {
    expect([vacancyTerm('es', 'On-site'), vacancyTerm('es', 'Remote'), vacancyTerm('es', 'Hybrid'), vacancyTerm('es', 'Full-time'), vacancyTerm('es', 'Part-time')]).toEqual(['Presencial', 'Remoto', 'Híbrido', 'Tiempo completo', 'Tiempo parcial']);
    expect(vacancyTerm('en', 'On-site')).toBe('On-site');
    expect(vacancyTerm('es', 'Puebla')).toBe('Puebla');
    expect(vacancyTerm('es', null)).toBeNull();
  });
  it('uses the approved confidentiality and confirmation wording', () => {
    expect(copy.en.confidentiality).toBe('Your personal information is treated confidentially and processed in accordance with our Privacy Notice.');
    expect(copy.es.confidentiality).toBe('Tu información personal se trata de forma confidencial y se procesa de conformidad con nuestro Aviso de Privacidad.');
    expect(copy.en.thanksHeading).toBe('Thank you for your application.');
    expect(copy.es.thanksHeading).toBe('Gracias por tu postulación.');
  });
});

import { isPreviewHost } from '@/lib/dev-preview';
describe('fictional preview pages open on preview addresses only', () => {
  it('accepts the development server and Lovable preview addresses', () => {
    for (const host of ['localhost', 'id-preview--576827f6-0a63-4b47-882f-1a6db1d213fc.lovable.app', 'id-preview-6--576827f6-0a63-4b47-882f-1a6db1d213fc.lovable.app', 'preview--mexico-talent-guide.lovable.app', '576827f6-0a63-4b47-882f-1a6db1d213fc.lovableproject.com']) expect(isPreviewHost(host)).toBe(true);
  });
  it('refuses published and custom addresses', () => {
    for (const host of ['mexico-talent-guide.lovable.app', 'sync-talent.io', 'www.sync-talent.io', 'sync-talent.netlify.app', 'id-preview--x.lovable.app.evil.example', 'project--576827f6-0a63-4b47-882f-1a6db1d213fc.lovable.app']) expect(isPreviewHost(host)).toBe(false);
  });
});

describe('erasure record outside the database', () => {
  const at = '2026-12-22T10:00:00.000Z';
  it('an erasure is stored only when the backup store confirms nothing is outstanding for it', async () => {
    const { erasureRecordState } = await import('@/lib/careers/recruiter-data');
    expect(erasureRecordState({ store: 'available', pending: [] }, 'a')).toBe('stored');
    expect(erasureRecordState({ store: 'available', pending: [{ application_id: 'a', erased_at: at }] }, 'a')).toBe('pending');
    expect(erasureRecordState({ store: 'available', pending: [{ application_id: 'b', erased_at: at }] }, 'a')).toBe('stored');
  });
  it('while the backup store does not answer, a listed erasure is unconfirmed, never stored', async () => {
    const { erasureRecordState } = await import('@/lib/careers/recruiter-data');
    expect(erasureRecordState({ store: 'unavailable', pending: [{ application_id: 'a', erased_at: at }] }, 'a')).toBe('unconfirmed');
  });
});
