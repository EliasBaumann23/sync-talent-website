import { createContext, useContext, type ComponentType, type ReactNode } from 'react';
import type { RecruiterApi } from '@/lib/careers/recruiter-data';

// The workspace reads its data source, the signed-in staff member and its navigation from here,
// so the same screens serve the real portal and the development-only preview with fictional data.
export interface RecruiterContextValue {
  api: RecruiterApi;
  role: string;
  userId: string;
  /** Link to one application, or to the Applications overview when no id is given. */
  LinkTo: ComponentType<{ id?: string; className?: string; children: ReactNode; 'aria-label'?: string }>;
}
const RecruiterContext = createContext<RecruiterContextValue | null>(null);
export const RecruiterProvider = RecruiterContext.Provider;
export function useRecruiter(): RecruiterContextValue {
  const value = useContext(RecruiterContext);
  if (!value) throw new Error('Recruiter workspace is not available here.');
  return value;
}
// Every query of the workspace starts with this key, so one invalidation refreshes counters, lists, cards and details together.
export const APPS_KEY = 'careers-apps';
export const UI_KEY = ['careers-apps-ui'] as const;
