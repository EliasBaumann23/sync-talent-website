import { describe, expect, it } from 'vitest';
import { publicationBlocked, canApproveNamedClient, publicProjection, jobSchema, positionActions, localDateInput, type Job } from '../../src/lib/careers/model';

const job = {
  id: 'private-job-id', client_id: 'private-client-id', created_by: 'private-actor', updated_by: 'private-actor',
  created_at: '2026-12-08T00:00:00Z', updated_at: '2026-12-08T00:00:00Z',
  client_visibility: 'named', client_publication_approved: true, status: 'active',
  public_company_name: 'Approved Company', public_company_website: 'https://approved.example',
  public_company_logo_url: 'https://approved.example/logo.png',
  salary_visibility: false, salary_min: 50000, salary_max: 70000, salary_currency: 'MXN', salary_period: 'MONTH', salary_notes: 'Private salary notes',
  published_at: '2026-12-08T00:00:00Z', expires_at: null, application_url: 'https://apply.example/job',
  employment_type: 'Full-time', country: 'Mexico', work_model: 'On-site', city: 'Querétaro', location_display: 'Querétaro, Mexico',
} as Job;

describe('Careers publication safeguards', () => {
  it('offers no publication or lifecycle commands to editors', () => {
    expect(positionActions('editor','draft')).toEqual([]);
    expect(positionActions('editor','on_hold')).toEqual([]);
  });
  it('requires restoring archived jobs to draft before publishing', () => {
    expect(positionActions('admin','archived')).toEqual([['duplicate','Duplicate'],['draft','Restore Draft']]);
  });
  it('offers pause to admin for active jobs and reactivation for paused jobs', () => {
    expect(positionActions('admin','active')).toContainEqual(['on_hold','Pause']);
    expect(positionActions('admin','on_hold')).toContainEqual(['active','Reactivate']);
  });
  it('round-trips an expiration date through the local date input without losing its minute', () => {
    const original='2027-03-01T12:30:00Z';
    expect(new Date(localDateInput(original)).toISOString()).toBe(original.replace('00Z','00.000Z'));
  });
  it('requires a saved named identity before approval', () => {
    expect(canApproveNamedClient(undefined, job)).toBe(false);
    expect(canApproveNamedClient(job, job)).toBe(true);
  });
  it('invalidates approval readiness when the internal client changes', () => {
    expect(canApproveNamedClient(job, { ...job, client_id: 'different-private-client' })).toBe(false);
  });
  it('invalidates approval readiness when the public name changes', () => {
    expect(canApproveNamedClient(job, { ...job, public_company_name: 'Changed Name' })).toBe(false);
  });
  it('invalidates approval readiness when the website changes', () => {
    expect(canApproveNamedClient(job, { ...job, public_company_website: 'https://changed.example' })).toBe(false);
  });
  it('invalidates approval readiness when the logo changes', () => {
    expect(canApproveNamedClient(job, { ...job, public_company_logo_url: 'https://changed.example/logo.png' })).toBe(false);
  });
  it('suppresses confidential names, websites and logos even if an approval flag is set', () => {
    const publicJob = publicProjection({ ...job, client_visibility: 'confidential' });
    expect(publicJob.public_company_name).toBeNull();
    expect(publicJob.public_company_website).toBeNull();
    expect(publicJob.public_company_logo_url).toBeNull();
  });
  it('removes private identifiers and actors from the public preview', () => {
    const publicJob = publicProjection(job);
    for (const key of ['id', 'client_id', 'created_by', 'updated_by', 'created_at', 'updated_at', 'status']) {
      expect(publicJob).not.toHaveProperty(key);
    }
  });
  it('suppresses every hidden salary field and omits it from JobPosting', () => {
    const publicJob = publicProjection(job);
    expect(publicJob.salary_min).toBeNull();
    expect(publicJob.salary_max).toBeNull();
    expect(publicJob.salary_currency).toBeNull();
    expect(publicJob.salary_period).toBeNull();
    expect(publicJob.salary_notes).toBeNull();
    expect(jobSchema(publicJob)).not.toHaveProperty('baseSalary');
  });
  it('does not generate JobPosting for an expired vacancy', () => {
    expect(jobSchema(publicProjection({ ...job, expires_at: '2020-01-01T00:00:00Z' }))).toBeNull();
  });
  it('offers no publication for a native vacancy and keeps the other admin actions', () => {
    expect(publicationBlocked('native')).toBe(true);
    expect(publicationBlocked('external')).toBe(false);
    expect(positionActions('admin','draft','native').map(([target]) => target)).toEqual(['duplicate','closed','archived']);
    expect(positionActions('admin','on_hold','native').map(([target]) => target)).not.toContain('active');
    expect(positionActions('admin','draft','external')).toContainEqual(['active','Publish']);
    expect(positionActions('editor','draft','native')).toEqual([]);
  });
  it('never shows an external address for a native vacancy', () => {
    expect(publicProjection({ ...job, application_method: 'native' }).application_url).toBeNull();
    expect(publicProjection({ ...job, application_method: 'external' }).application_url).toBe('https://apply.example/job');
  });
});