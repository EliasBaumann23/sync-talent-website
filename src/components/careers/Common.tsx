import { useRouter } from '@tanstack/react-router';
import { Button } from '@/components/ui/button';
import { Component, type ReactNode } from 'react';
import { QueryErrorResetBoundary } from '@tanstack/react-query';
class FeedBoundary extends Component<{children:ReactNode;onReset:()=>void},{failed:boolean}> {
 state={failed:false};
 static getDerivedStateFromError(){return {failed:true};}
 render(){return this.state.failed?<div role="alert" className="py-12"><p>Opportunities are temporarily unavailable. Please try again.</p><Button className="mt-5" variant="outline" onClick={()=>{this.props.onReset();this.setState({failed:false});}}>Try again</Button></div>:this.props.children;}
}
export function PublicFeedBoundary({children}:{children:ReactNode}){return <QueryErrorResetBoundary>{({reset})=><FeedBoundary onReset={reset}>{children}</FeedBoundary>}</QueryErrorResetBoundary>;}
export function Loading(){return <p role="status" className="container-x py-16 text-muted-foreground">Loading…</p>}
export function Failure(){const router=useRouter();return <div className="container-x py-16" role="alert"><p>Unable to load this page. Please try again.</p><Button className="mt-4" onClick={()=>router.invalidate()}>Try again</Button></div>}
export function Field({label,children}:{label:string;children:ReactNode}){return <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">{label}{children}</label>}
export const control='w-full min-w-0 rounded-md border border-input bg-background px-3 py-2 text-sm text-foreground focus:outline-none focus:ring-2 focus:ring-ring';
export function TextContent({text}:{text:string|null}) {return <div className="space-y-4 leading-relaxed text-muted-foreground">{(text||'').split(/\n\s*\n/).map((p,i)=>p.split('\n').every(line=>/^[-*] /.test(line))?<ul className="list-disc pl-5" key={i}>{p.split('\n').map((line,j)=><li key={j}>{line.slice(2)}</li>)}</ul>:/^#{1,3} /.test(p)?<h3 className="text-xl text-foreground" key={i}>{p.replace(/^#{1,3} /,'')}</h3>:<p className="whitespace-pre-line break-words" key={i}>{p}</p>)}</div>}
