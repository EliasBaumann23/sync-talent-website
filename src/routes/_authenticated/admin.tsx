import {createFileRoute,Outlet,Link,redirect,useNavigate} from '@tanstack/react-router';
import {useQueryClient} from '@tanstack/react-query';
import {useEffect} from 'react';
import {requireStaff} from '@/lib/careers/data';
import {currentTwoStepState} from '@/lib/careers/two-step';
import {supabase} from '@/integrations/supabase/client';
import {Button} from '@/components/ui/button';
import {Logo} from '@/components/site/Logo';
export const Route=createFileRoute('/_authenticated/admin')({beforeLoad:async()=>{if((await currentTwoStepState()).state!=='verified')throw redirect({to:'/two-step'});const staff=await requireStaff();if(!staff)throw redirect({to:'/admin/login'});return {staff};},component:Shell});
function Shell(){const {staff}=Route.useRouteContext();const qc=useQueryClient();const navigate=useNavigate();
 // Private data held in memory is dropped as soon as the session ends or the staff role is lost
 // (checked when the window regains focus and every two minutes), so nobody else can see it afterwards.
 useEffect(()=>{
  const leave=()=>{void qc.cancelQueries();qc.clear();void navigate({to:'/admin/login',replace:true});};
  const {data}=supabase.auth.onAuthStateChange(event=>{if(event==='SIGNED_OUT')leave();});
  let busy=false;
  const check=async()=>{if(busy||document.visibilityState!=='visible')return;busy=true;try{if(!(await requireStaff()))leave();}catch{/* a failed check is retried at the next interval */}finally{busy=false;}};
  window.addEventListener('focus',check);const timer=window.setInterval(check,120000);
  return()=>{data.subscription.unsubscribe();window.removeEventListener('focus',check);window.clearInterval(timer);};
 },[qc,navigate]);
 return <div className="min-h-screen bg-background"><header className="border-b border-border"><div className="container-x flex flex-wrap items-center justify-between gap-4 py-5"><Link to="/"><Logo/></Link><div className="flex items-center gap-3"><span className="text-xs text-muted-foreground capitalize">{staff.role}</span><Button variant="outline" onClick={async()=>{await qc.cancelQueries();qc.clear();await supabase.auth.signOut();await navigate({to:'/admin/login',replace:true});}}>Sign out</Button></div></div></header><div className="container-x py-8"><p className="eyebrow">Job Management Portal</p><nav className="mt-5 mb-10 flex flex-wrap gap-2">{[['/admin','Dashboard'],['/admin/jobs','Positions'],['/admin/applications','Applications'],['/admin/clients','Clients'],['/admin/settings','Account Security']].map(([to,label])=><Button asChild variant="ghost" key={to}><Link to={to}>{label}</Link></Button>)}</nav><Outlet/></div></div>}
