import type { Database } from '@/integrations/supabase/types';
export type Job = Omit<Database['public']['Tables']['careers_jobs']['Row'], 'careers_public_payload'>;
export type Client = Database['public']['Tables']['careers_clients']['Row'];
export type PublicJob = Omit<Job, 'id' | 'client_id' | 'created_by' | 'updated_by' | 'created_at' | 'updated_at' | 'client_visibility' | 'client_publication_approved' | 'salary_visibility' | 'status'>;
export const functions = ['Leadership','Commercial','Finance','Operations','Engineering','Technical / Service','Other'];
export const statuses = ['draft','active','on_hold','closed','archived'] as const;
// Native applications are switched off in the database; the interface offers no publication for a native vacancy.
export const nativeUnavailable = 'Native applications are not available yet. A native vacancy can be saved as a draft but cannot be published.';
export function publicationBlocked(method: string | null | undefined): boolean { return method === 'native'; }
export function positionActions(role: string, status: string, method?: string): Array<[string,string]> {
 if (role !== 'admin') return [];
 if (publicationBlocked(method) && status !== 'archived') return positionActions(role, status).filter(([target]) => target !== 'active');
 if (status === 'archived') return [['duplicate','Duplicate'],['draft','Restore Draft']];
 return [['duplicate','Duplicate'], ...(status === 'active' ? [['on_hold','Pause']] : [['active', status === 'draft' ? 'Publish' : 'Reactivate']]), ...(status !== 'closed' ? [['closed','Close']] : []), ['archived','Archive']] as Array<[string,string]>;
}
export function localDateInput(value: string | null | undefined): string {
 if (!value) return '';
 const date = new Date(value);
 if (!Number.isFinite(date.getTime())) return '';
 return new Date(date.getTime() - date.getTimezoneOffset() * 60000).toISOString().slice(0,16);
}
// Approval is a separate action after the identifying fields have been saved.
export function canApproveNamedClient(initial: Job | undefined, draft: Partial<Job>): boolean {
 if (!initial || initial.client_visibility !== 'named' || draft.client_visibility !== 'named') return false;
 const identityFields = ['client_id','public_company_name','public_company_website','public_company_logo_url'] as const;
 return identityFields.every(key => (initial[key] || null) === (draft[key] || null));
}
export function safeHttps(value: string | null | undefined): boolean {
  if (!value) return false;
  try { const url = new URL(value); return url.protocol === 'https:' && !url.username && !url.password && url.hostname.includes('.') && !/\s/.test(value); } catch { return false; }
}
export function publicProjection(job: Job): PublicJob {
 const named = job.client_visibility === 'named' && job.client_publication_approved;
 const { id,client_id,created_by,updated_by,created_at,updated_at,client_visibility,client_publication_approved,salary_visibility,status,...fields } = job;
 return {...fields,application_url:job.application_method==='native'?null:job.application_url,public_company_name:named?job.public_company_name:null,public_company_website:named?job.public_company_website:null,public_company_logo_url:named?job.public_company_logo_url:null,salary_min:salary_visibility?job.salary_min:null,salary_max:salary_visibility?job.salary_max:null,salary_currency:salary_visibility?job.salary_currency:null,salary_period:salary_visibility?job.salary_period:null,salary_notes:salary_visibility?job.salary_notes:null};
}
export function jobSchema(job: PublicJob) {
 if (!job.published_at || !safeHttps(job.application_url)) return null;
 if (job.expires_at && new Date(job.expires_at).getTime()<=Date.now()) return null;
 const employment: Record<string,string> = {'Full-time':'FULL_TIME','Part-time':'PART_TIME','Contract':'CONTRACTOR','Temporary':'TEMPORARY','Internship':'INTERN'};
 if (!employment[job.employment_type] || !job.country || (job.work_model==='Remote' && !job.remote_eligibility)) return null;
 return {'@context':'https://schema.org','@type':'JobPosting',title:job.title,description:[job.about_opportunity,job.mandate,job.responsibilities,job.candidate_profile,job.opportunity_offers].join('\n\n'),datePosted:job.published_at,identifier:{'@type':'PropertyValue',name:'Sync Talent',value:job.reference},hiringOrganization:{'@type':'Organization',name:job.public_company_name || 'Confidential',...(safeHttps(job.public_company_website)?{sameAs:job.public_company_website}:{}),...(safeHttps(job.public_company_logo_url)?{logo:job.public_company_logo_url}:{})},employmentType:employment[job.employment_type],...(job.work_model==='Remote'?{jobLocationType:'TELECOMMUTE',applicantLocationRequirements:{'@type':'Country',name:job.remote_eligibility}}:{jobLocation:{'@type':'Place',address:{'@type':'PostalAddress',addressLocality:job.city || job.location_display,addressRegion:job.state_region || undefined,addressCountry:job.country}}}),...(job.expires_at?{validThrough:job.expires_at}:{}),...(job.salary_min!==null && job.salary_max!==null && job.salary_currency && job.salary_period?{baseSalary:{'@type':'MonetaryAmount',currency:job.salary_currency,value:{'@type':'QuantitativeValue',minValue:job.salary_min,maxValue:job.salary_max,unitText:job.salary_period}}}:{})};
}
