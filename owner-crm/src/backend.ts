import { createClient } from '@supabase/supabase-js'
const url=String(import.meta.env.VITE_SUPABASE_URL||'').trim()
const key=String(import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY||'').trim()
// Owner sessions deliberately remain in memory; never accept a service-role secret.
export const db=/^https:\/\//.test(url)&&key.startsWith('sb_publishable_')&&!key.includes('REPLACE_ME')?createClient(url,key,{auth:{persistSession:false,autoRefreshToken:true,detectSessionInUrl:false}}):null
export async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{
 if(!db)throw Error('Backend is not configured')
 const {data,error}=await db.rpc(name,args)
 if(error)throw Error(error.message)
 return data as T
}
export const message=(e:unknown)=>e instanceof Error?e.message:'Request failed. Please retry.'
export const date=(d:string|null|undefined)=>!d||!Number.isFinite(Date.parse(d))?'—':(/^9999-12-31/.test(d)?'Lifetime':new Intl.DateTimeFormat('en-MY',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Kuala_Lumpur'}).format(new Date(d)))
