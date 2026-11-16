import {createFileRoute,Outlet,Link,redirect,useNavigate} from '@tanstack/react-router';
import {useQueryClient} from '@tanstack/react-query';
import {requireStaff} from '@/lib/careers/data';
import {supabase} from '@/integrations/supabase/client';
import {Button} from '@/components/ui/button';
import {Logo} from '@/components/site/Logo';
export const Route=createFileRoute('/_authenticated/admin')({beforeLoad:async()=>{const staff=await requireStaff();if(!staff)throw redirect({to:'/admin/login'});return {staff};},component:Shell});
function Shell(){const {staff}=Route.useRouteContext();const qc=useQueryClient();const navigate=useNavigate();return <div className="min-h-screen bg-background"><header className="border-b border-border"><div className="container-x flex flex-wrap items-center justify-between gap-4 py-5"><Link to="/"><Logo/></Link><div className="flex items-center gap-3"><span className="text-xs text-muted-foreground capitalize">{staff.role}</span><Button variant="outline" onClick={async()=>{await qc.cancelQueries();qc.clear();await supabase.auth.signOut();await navigate({to:'/admin/login',replace:true});}}>Sign out</Button></div></div></header><div className="container-x py-8"><p className="eyebrow">Job Management Portal</p><nav className="mt-5 mb-10 flex flex-wrap gap-2">{[['/admin','Dashboard'],['/admin/jobs','Positions'],['/admin/clients','Clients'],['/admin/settings','Account Security']].map(([to,label])=><Button asChild variant="ghost" key={to}><Link to={to}>{label}</Link></Button>)}</nav><Outlet/></div></div>}
