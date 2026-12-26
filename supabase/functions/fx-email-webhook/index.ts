import {json,rpc,verifyWebhook,webhookRecord} from '../_shared/email.mjs';
Deno.serve(async (req:Request)=>{
 if(req.method!=='POST')return json({error:'Method not allowed'},405);
 const secret=Deno.env.get('FX_RESEND_WEBHOOK_SECRET')||'',from=Deno.env.get('FX_EMAIL_FROM')||'';
 if(!secret||!from)return json({error:'Webhook not configured'},503);
 if(Number(req.headers.get('content-length')||0)>262144)return json({error:'Too large'},413);
 const raw=await req.text();
 if(raw.length>262144||!await verifyWebhook(raw,req.headers,secret))return json({error:'Invalid signature'},401);
 try{
 const record=webhookRecord(JSON.parse(raw),from);
 if(record)await rpc('fx_email_receipt_v1',record);
 return json({ok:true,recorded:!!record});
 }catch{return json({error:'Receipt processing failed'},500)}
});
