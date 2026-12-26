import {useEffect,useState} from 'react'
import {supabase} from './supabase'
type State={maintenance:boolean;message:string;updated_at:string}
export function MemberMaintenanceBanner({accessToken}:{accessToken:string}){
 const [state,setState]=useState<State|null>(null);
 useEffect(()=>{let stopped=false;let timer:ReturnType<typeof setTimeout>|undefined;const client=supabase;
 if(!accessToken||!client)return;setState(null);
 const check=async()=>{try{const {data,error}=await client.rpc('fx_crm_member_state_v1');if(!stopped){if(!error&&data&&typeof data.maintenance==='boolean'&&typeof data.message==='string')setState(data as State);else setState(null)}}catch{if(!stopped)setState(null)}finally{if(!stopped)timer=setTimeout(()=>void check(),30000)}};
 void check();return()=>{stopped=true;if(timer)clearTimeout(timer)}},[accessToken]);
 if(!state?.maintenance)return null;
 return <section className="notice" role="status" style={{marginBottom:12}}><b>Maintenance notice</b><p>{state.message}</p></section>
}
