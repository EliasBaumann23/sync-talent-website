import {createFileRoute} from '@tanstack/react-router';
import {adminJobsQuery,clientsQuery} from '@/lib/careers/data';
import {AdminPositions} from '@/components/careers/AdminPositions';
import {Loading,Failure} from '@/components/careers/Common';
import {pageHead} from '@/lib/seo';
export const Route=createFileRoute('/_authenticated/admin/')({loader:async({context})=>{await Promise.all([context.queryClient.ensureQueryData(adminJobsQuery),context.queryClient.ensureQueryData(clientsQuery)]);},head:()=>{const h=pageHead({path:'/admin',title:'Job Management Dashboard | Sync Talent',description:'Private position and publication overview.'});return {...h,meta:[...h.meta,{name:'robots',content:'noindex,nofollow'}]};},component:()=> <AdminPositions dashboard/>,pendingComponent:Loading,errorComponent:Failure,notFoundComponent:Failure});
