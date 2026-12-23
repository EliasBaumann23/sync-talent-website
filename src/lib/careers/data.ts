import { queryOptions, useQuery, type QueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { nativeAvailability, type Job, type NativeAvailability, type PublicJob } from './model';
// The one source for the staff screens: the database switch, read with the staff member's own session. Never cached as
// fresh, re-read on focus and every minute, and read again immediately before a publication.
export const nativeAvailabilityQuery=queryOptions({queryKey:['careers-native-availability'],staleTime:0,gcTime:0,retry:false,refetchInterval:60000,refetchOnWindowFocus:true,queryFn:async():Promise<unknown>=>{
 const {data,error}=await supabase.rpc('careers_native_applications_enabled');
 if(error)throw new Error('Native application availability could not be read.');
 return data??null;
}});
export function useNativeAvailability():NativeAvailability{const q=useQuery(nativeAvailabilityQuery);return nativeAvailability({status:q.status,data:q.data});}
export async function confirmNativeAvailability(qc:Pick<QueryClient,'fetchQuery'>):Promise<NativeAvailability>{
 try{return nativeAvailability({status:'success',data:await qc.fetchQuery({...nativeAvailabilityQuery,staleTime:0})});}catch{return 'unknown';}
}
export async function requireStaff() {
 const {data,error}=await supabase.auth.getUser();
 if (error || !data.user) return null;
 const roleResult=await supabase.rpc('careers_role');
 if(roleResult.error) throw new Error('Unable to verify account authorization.');
 return roleResult.data==='admin'||roleResult.data==='editor'?{user:data.user,role:roleResult.data}:null;
}
export const publicJobsQuery=(slug?:string)=>queryOptions({queryKey:['careers-public',slug || 'all'],staleTime:0,refetchInterval:15000,refetchOnWindowFocus:true,queryFn:async()=>{
 let jobs:PublicJob[]=[];
 for(let offset=0;;offset+=100){
 const {data,error}=await supabase.rpc('careers_public_jobs',{job_slug:slug,page_offset:offset,page_size:100});
 if(error) throw new Error('Opportunities are temporarily unavailable. Please try again.');
 const batch=data as unknown as PublicJob[]; jobs=jobs.concat(batch); if(slug || batch.length<100) break;
 }
 return jobs;
}});
export const adminJobsQuery=queryOptions({queryKey:['careers-admin-jobs'],queryFn:async()=>{let jobs:Job[]=[];for(let offset=0;;offset+=500){const {data,error}=await supabase.from('careers_jobs').select('*').order('updated_at',{ascending:false}).range(offset,offset+499);if(error)throw error;jobs=jobs.concat(data as unknown as Job[]);if(data.length<500)break;}return jobs;}});
export const clientsQuery=queryOptions({queryKey:['careers-clients'],queryFn:async()=>{let clients:import('./model').Client[]=[];for(let offset=0;;offset+=500){const {data,error}=await supabase.from('careers_clients').select('*').order('name').range(offset,offset+499);if(error)throw error;clients=clients.concat(data);if(data.length<500)break;}return clients;}});
export const jobQuery=(id:string)=>queryOptions({queryKey:['careers-job',id],queryFn:async()=>{const {data,error}=await supabase.from('careers_jobs').select('*').eq('id',id).single();if(error)throw error;return data as unknown as Job;}});
export const jobEventsQuery=(id:string)=>queryOptions({queryKey:['careers-events',id],queryFn:async()=>{
 let events:DatabaseEvent[]=[];
 for(let offset=0;;offset+=500){const {data,error}=await supabase.from('careers_job_events').select('*').eq('job_id',id).order('created_at',{ascending:false}).range(offset,offset+499);if(error)throw error;events=events.concat(data);if(data.length<500)break;}
 return events;
}});
type DatabaseEvent=import('@/integrations/supabase/types').Database['public']['Tables']['careers_job_events']['Row'];
