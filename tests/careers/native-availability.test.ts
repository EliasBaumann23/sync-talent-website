import { beforeEach, describe, expect, it, vi } from 'vitest';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { QueryClient } from '@tanstack/react-query';

// The database switch is never touched: the staff session's call is replaced by a stand-in whose answer each test sets.
const calls: unknown[][] = [];
let answer: () => Promise<unknown> = async () => ({ data: null, error: null });
const rpc = { mockReset: () => { calls.length = 0; }, mockResolvedValue: (value: unknown) => { answer = async () => value; }, mockImplementation: (fn: () => Promise<unknown>) => { answer = fn; } };
vi.mock('@/integrations/supabase/client', () => ({ supabase: { rpc: (...args: unknown[]) => { calls.push(args); return answer(); } } }));

import { confirmNativeAvailability, nativeAvailabilityQuery } from '../../src/lib/careers/data';
import { nativeMessages, publicProjection, type Job } from '../../src/lib/careers/model';
import { JobView } from '../../src/components/careers/JobView';

const check = () => confirmNativeAvailability(new QueryClient());

describe('native availability read by the staff screens', () => {
  beforeEach(() => rpc.mockReset());
  it('asks the existing database switch, with no arguments', async () => {
    rpc.mockResolvedValue({ data: true, error: null });
    expect(await check()).toBe('enabled');
    expect(calls).toEqual([['careers_native_applications_enabled']]);
  });
  it('reports off when the switch answers false', async () => {
    rpc.mockResolvedValue({ data: false, error: null });
    expect(await check()).toBe('disabled');
  });
  it('is unknown when the request is refused, fails or never arrives', async () => {
    rpc.mockResolvedValue({ data: null, error: { message: 'permission denied for function careers_native_applications_enabled' } });
    expect(await check()).toBe('unknown');
    rpc.mockResolvedValue({ data: true, error: { message: 'contradictory answer' } });
    expect(await check()).toBe('unknown');
    rpc.mockImplementation(async () => { throw new TypeError('Failed to fetch'); });
    expect(await check()).toBe('unknown');
  });
  it('is unknown for any answer that is not a boolean', async () => {
    for (const data of [null, undefined, 'true', 1, { enabled: true }, [true]]) {
      rpc.mockResolvedValue({ data, error: null });
      expect(await check()).toBe('unknown');
    }
  });
  it('is read again before every publication: an earlier "on" is never reused', async () => {
    const qc = new QueryClient();
    rpc.mockResolvedValue({ data: true, error: null });
    expect(await confirmNativeAvailability(qc)).toBe('enabled');
    rpc.mockResolvedValue({ data: false, error: null });
    expect(await confirmNativeAvailability(qc)).toBe('disabled');
    rpc.mockImplementation(async () => { throw new Error('offline'); });
    expect(await confirmNativeAvailability(qc)).toBe('unknown');
    expect(calls).toHaveLength(3);
    expect(nativeAvailabilityQuery.staleTime).toBe(0);
    expect(nativeAvailabilityQuery.retry).toBe(false);
    expect(nativeAvailabilityQuery.refetchOnWindowFocus).toBe(true);
  });
});

describe('private preview of a native vacancy', () => {
  const job = publicProjection({ slug: 'fictional-analyst', reference: 'ST-TEST', title: 'Fictional Analyst', application_method: 'native', application_url: 'https://apply.example/job',
    client_visibility: 'confidential', client_publication_approved: false, salary_visibility: false, salary_min: null, salary_max: null, published_at: null } as unknown as Job);
  const preview = (nativeState?: 'enabled' | 'disabled' | 'unknown') => renderToStaticMarkup(createElement(JobView, { job, preview: true, ...(nativeState ? { nativeState } : {}) }));
  it('states the actual availability', () => {
    expect(preview('enabled')).toContain(nativeMessages.enabled);
    expect(preview('disabled')).toContain(nativeMessages.disabled);
    expect(preview('unknown')).toContain(nativeMessages.unknown);
    expect(preview()).toContain(nativeMessages.unknown);
    expect(preview('enabled')).not.toContain('not available yet');
  });
  it('never offers an apply link or an external address', () => {
    for (const state of ['enabled', 'disabled', 'unknown'] as const) {
      expect(preview(state)).not.toContain('<a ');
      expect(preview(state)).not.toContain('apply.example');
    }
  });
});
