import { useSuspenseQuery } from '@tanstack/react-query';
import { jobEventsQuery } from '@/lib/careers/data';

export function JobHistory({id}:{id:string}) {
 const {data:events}=useSuspenseQuery(jobEventsQuery(id));
 return <section className="mt-12 border-t border-border pt-8"><h2 className="text-xl">Activity History</h2><div className="mt-6 divide-y divide-border">{events.map(event=><div key={event.id} className="flex flex-wrap justify-between gap-3 py-4 text-sm"><div><p className="capitalize">{event.event_type.replaceAll('_',' ')}</p><p className="mt-1 text-muted-foreground">{event.previous_status?`${event.previous_status.replaceAll('_',' ')} → `:''}{event.new_status?.replaceAll('_',' ')}</p></div><time className="text-muted-foreground" dateTime={event.created_at}>{new Date(event.created_at).toLocaleString('en-US')}</time></div>)}</div>{events.length===0&&<p className="mt-5 text-muted-foreground">No activity recorded.</p>}</section>;
}