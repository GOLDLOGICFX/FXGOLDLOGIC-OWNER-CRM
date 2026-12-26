import {constantEqual,emailAddress,json,renderEmail,rpc} from '../_shared/email.mjs';
Deno.serve(async (req:Request)=>{
 const secret=Deno.env.get('FX_EMAIL_WORKER_SECRET')||'';
 if(req.method!=='POST'||secret.length<32||!constantEqual(req.headers.get('x-fx-email-worker'),secret))return json({error:'Unauthorized'},401);
 const apiKey=Deno.env.get('FX_RESEND_API_KEY')||'',from=Deno.env.get('FX_EMAIL_FROM')||'';
 try{
 if(!apiKey.startsWith('re_')||!emailAddress(from).includes('@')||emailAddress(from).endsWith('@resend.dev')){
 await rpc('fx_email_worker_health_v1',{p_state:'unconfigured',p_note:'Dedicated verified sender and sending key required'});return json({ok:false,configured:false},503);
 }
 await rpc('fx_email_worker_health_v1',{p_state:'ready',p_note:'Worker configured; delivery requires provider receipts'});
 const jobs=await rpc('fx_email_claim_v1');let accepted=0,failed=0;
 for(const j of jobs){
 let provider=null,outcome='retry',error='network_or_timeout';
 try{
 const rendered=renderEmail(j);
 const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+apiKey,'Content-Type':'application/json','Idempotency-Key':'fxgoldlogic/'+j.id},body:JSON.stringify({from,to:[j.email],...rendered,tags:[{name:'app',value:'fxgoldlogic'},{name:'kind',value:j.kind}]}),signal:AbortSignal.timeout(8000)});
 if(r.ok){const result=await r.json();if(typeof result.id==='string'&&result.id.length<=100){provider=result.id;outcome='accepted';error=null}else error='missing_provider_id'}
 else {error='provider_http_'+r.status;outcome=(r.status===429||r.status===408||r.status>=500)?'retry':'failed'}
 }catch{ /* no recipient, credentials, provider body or token in logs */ }
 await rpc('fx_email_finish_v1',{p_id:j.id,p_lease:j.lease,p_provider:provider,p_outcome:outcome,p_error:error});
 if(outcome==='accepted')accepted++;else failed++;
 }
 if(failed)await rpc('fx_email_worker_health_v1',{p_state:'attention',p_note:'One or more send attempts need review'});
 return json({ok:true,claimed:jobs.length,accepted,failed});
 }catch{return json({error:'Worker failed; check server configuration and queue'},500)}
});
