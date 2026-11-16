import {createFileRoute} from '@tanstack/react-router';
import {clientsQuery} from '@/lib/careers/data';
import {JobEditor} from '@/components/careers/JobEditor';
import {Loading,Failure} from '@/components/careers/Common';
import {pageHead} from '@/lib/seo';
export const Route=createFileRoute('/_authenticated/admin/jobs/new')({loader:async({context})=>{await context.queryClient.ensureQueryData(clientsQuery);},head:()=>{const h=pageHead({path:'/admin/jobs/new',title:'Create Position | Sync Talent',description:'Private vacancy creation and publication review.'});return {...h,meta:[...h.meta,{name:'robots',content:'noindex,nofollow'}]};},component:Page,pendingComponent:Loading,errorComponent:Failure,notFoundComponent:Failure});
function Page(){const {staff}=Route.useRouteContext();return <JobEditor role={staff.role}/>}
