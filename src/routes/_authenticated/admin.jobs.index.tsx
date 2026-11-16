import {createFileRoute} from '@tanstack/react-router';
import {adminJobsQuery,clientsQuery} from '@/lib/careers/data';
import {AdminPositions} from '@/components/careers/AdminPositions';
import {Loading,Failure} from '@/components/careers/Common';
import {pageHead} from '@/lib/seo';
export const Route=createFileRoute('/_authenticated/admin/jobs/')({validateSearch:(search:Record<string,unknown>):{client?:string}=>({client:typeof search.client==='string'?search.client:undefined}),loader:async({context})=>{await Promise.all([context.queryClient.ensureQueryData(adminJobsQuery),context.queryClient.ensureQueryData(clientsQuery)]);},head:()=>{const h=pageHead({path:'/admin/jobs',title:'Manage Positions | Sync Talent',description:'Private career opportunity management.'});return {...h,meta:[...h.meta,{name:'robots',content:'noindex,nofollow'}]};},component:Page,pendingComponent:Loading,errorComponent:Failure,notFoundComponent:Failure});
function Page(){const {client}=Route.useSearch();return <AdminPositions clientId={client}/>}
