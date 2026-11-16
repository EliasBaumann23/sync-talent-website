import {createFileRoute} from '@tanstack/react-router';
import {useSuspenseQuery} from '@tanstack/react-query';
import {clientsQuery,jobQuery} from '@/lib/careers/data';
import {JobEditor} from '@/components/careers/JobEditor';
import {Loading,Failure} from '@/components/careers/Common';
import {pageHead} from '@/lib/seo';
export const Route=createFileRoute('/_authenticated/admin/jobs/$id/edit')({loader:async({context,params})=>{await Promise.all([context.queryClient.ensureQueryData(clientsQuery),context.queryClient.ensureQueryData(jobQuery(params.id))]);},head:()=>{const h=pageHead({path:'/admin/jobs',title:'Edit Position | Sync Talent',description:'Private job editing and publication controls.'});return {...h,meta:[...h.meta,{name:'robots',content:'noindex,nofollow'}]};},component:Page,pendingComponent:Loading,errorComponent:Failure,notFoundComponent:Failure});
function Page(){const {staff}=Route.useRouteContext();const {id}=Route.useParams();const {data}=useSuspenseQuery(jobQuery(id));return <JobEditor key={data.id+data.updated_at} initial={data} role={staff.role}/>}
