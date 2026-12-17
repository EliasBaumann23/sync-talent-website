import { useMemo, type ReactNode } from 'react';
import { Link, getRouteApi } from '@tanstack/react-router';
import { supabase } from '@/integrations/supabase/client';
import { supabaseRecruiterApi } from '@/lib/careers/recruiter-data';
import { RecruiterProvider, type RecruiterContextValue } from './context';

const LinkTo: RecruiterContextValue['LinkTo'] = ({ id, children, ...rest }) =>
  id ? <Link to="/admin/applications/$id" params={{ id }} {...rest}>{children}</Link> : <Link to="/admin/applications" {...rest}>{children}</Link>;

// Connects the workspace to the signed-in staff member's own session. The role shown here only tailors the controls;
// the database checks every read and every change again.
export function AdminRecruiter({ children }: { children: ReactNode }) {
  const { staff } = getRouteApi('/_authenticated/admin').useRouteContext();
  const value = useMemo<RecruiterContextValue>(() => ({ api: supabaseRecruiterApi(supabase), role: staff.role, userId: staff.user.id, LinkTo }), [staff.role, staff.user.id]);
  return <RecruiterProvider value={value}>{children}</RecruiterProvider>;
}
