export const subjects=Object.freeze({
 registration:'Welcome to FXGOLDLOGIC — Verify your email',
 password_reset:'FXGOLDLOGIC — Reset your password',
 approved:'FXGOLDLOGIC — Membership approved',
 rejected:'FXGOLDLOGIC — Membership application update',
 renewed:'FXGOLDLOGIC — Membership renewed',
 expiring:'FXGOLDLOGIC — Membership expires soon',
 expired:'FXGOLDLOGIC — Membership expired',
 maintenance:'FXGOLDLOGIC — System maintenance'
});
export const escapeHtml=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const expiryLabel=value=>{if(!value||!Number.isFinite(Date.parse(value)))return 'See your membership page';if(/^9999-12-31/.test(value))return 'Lifetime (subject to owner revocation)';return new Intl.DateTimeFormat('en-MY',{dateStyle:'long',timeStyle:'short',timeZone:'Asia/Kuala_Lumpur'}).format(new Date(value))+' MYT'};
export function renderEmail(job){
 const expiry=expiryLabel(job.expiry);
 const copy={
 approved:['Your membership is approved.','Welcome to FXGOLDLOGIC. Your membership has been approved and your member access is now active.','Membership access','Active · '+expiry],
 rejected:['Membership application update.','Your membership application has not been approved at this time. Member access has not been activated. You may use the existing support channel if you have questions.','Membership status','Not approved'],
 renewed:['Your membership is renewed.','Your membership term has been updated successfully. Please review your updated expiry in the app.','Updated expiry',expiry],
 expiring:['Your membership expires soon.','Your membership is due to expire within seven days. Please review your membership in the app if you wish to renew.','Expiry',expiry],
 expired:['Your membership has expired.','Your membership term has ended. Member access is no longer active. To enquire about renewal, visit the membership page in the app.','Membership expiry',expiry],
 maintenance:['System maintenance notice.','An operational maintenance notice has been published in the member app. Please check the app for the latest information.','Maintenance update',String(job.maintenance_message||'Please see the member app.')]
 }[job.kind];
 if(!copy)throw Error('Unsupported transactional template');
 const [heading,body,label,detail]=copy, link='https://fxgoldlogic.pages.dev';
 const html=`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${escapeHtml(subjects[job.kind])}</title></head><body style="margin:0;background:#eef1f5;font-family:Arial,Helvetica,sans-serif;color:#182334"><table width="100%" role="presentation" cellpadding="0" cellspacing="0" bgcolor="#eef1f5"><tr><td align="center" style="padding:24px 12px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border:1px solid #dce2e9;border-radius:16px;overflow:hidden"><tr><td bgcolor="#101a28" style="padding:28px;border-top:4px solid #d3ab58;color:#ffffff"><table role="presentation" cellpadding="0" cellspacing="0"><tr><td bgcolor="#080e19" style="color:#e7c575;font-size:24px;font-weight:bold;border:1px solid #d3ab58;border-radius:8px;padding:11px 14px">FX</td><td style="padding-left:14px"><strong style="font-size:20px;color:#f4db99">FXGOLDLOGIC</strong><div style="font-size:10px;letter-spacing:2px;color:#aebdce;margin-top:5px">BY DHRUVORA</div></td></tr></table><h1 style="font-size:29px;line-height:1.25;margin:30px 0 0">${escapeHtml(heading)}</h1></td></tr><tr><td style="padding:28px;font-size:15px;line-height:1.65;color:#39495c"><p style="font-weight:bold;color:#182334;margin:0 0 16px">Dear Member,</p><p style="margin:0 0 22px">${escapeHtml(body)}</p><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td bgcolor="#f7f4ec" style="padding:18px;border-left:4px solid #c89b42;border-radius:8px;overflow-wrap:anywhere"><div style="color:#74521a;font-size:12px;font-weight:bold;text-transform:uppercase;letter-spacing:1px">${escapeHtml(label)}</div><div style="margin-top:6px;color:#25344a;font-size:16px;font-weight:bold;white-space:pre-line">${escapeHtml(detail)}</div></td></tr></table><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin-top:24px"><tr><td align="center" bgcolor="#d9b565" style="border-radius:8px"><a href="${link}" style="display:block;padding:15px;color:#111a25;font-weight:bold;text-decoration:none">Open FXGOLDLOGIC</a></td></tr></table><p style="margin:25px 0 0">Kind regards,<br><strong>FXGOLDLOGIC Team</strong></p><p style="margin:24px 0 0;padding-top:16px;border-top:1px solid #e0e6ed;color:#657384;font-size:12px">This is an automated account notification. Never share your password or verification links.</p></td></tr><tr><td align="center" bgcolor="#f1f4f7" style="padding:20px;color:#25344a;font-size:12px;font-weight:bold">FXGOLDLOGIC<br><span style="font-size:10px;letter-spacing:2px;color:#657384">BY DHRUVORA</span></td></tr></table></td></tr></table></body></html>`;
 return {subject:subjects[job.kind],html,text:[heading,'Dear Member,',body,label+': '+detail,link,'FXGOLDLOGIC Team · BY DHRUVORA'].join('\n\n')};
}
export const json=(body,status=200)=>new Response(JSON.stringify(body),{status,headers:{'content-type':'application/json','cache-control':'no-store'}});
export async function rpc(name,args={}){
 const url=Deno.env.get('SUPABASE_URL'),key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
 if(!url||!key)throw Error('database_config');
 const r=await fetch(url+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(args),signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw Error('database_rpc_failed');
 const raw=await r.text();return raw?JSON.parse(raw):null;
}
export function constantEqual(a,b){
 if(typeof a!=='string'||typeof b!=='string'||a.length!==b.length)return false;
 let diff=0;for(let i=0;i<a.length;i++)diff|=a.charCodeAt(i)^b.charCodeAt(i);return diff===0;
}
export function emailAddress(s){const v=String(s||'').trim();const m=v.match(/<([^<>]+)>$/);return (m?m[1]:v).toLowerCase()}
export async function verifyWebhook(raw,headers,secret,now=Date.now()){
 const id=headers.get('svix-id'),ts=headers.get('svix-timestamp'),signatures=headers.get('svix-signature');
 if(!id||!ts||!signatures||!/^\d+$/.test(ts)||Math.abs(now/1000-Number(ts))>300||!secret?.startsWith('whsec_'))return false;
 try{
 const bytes=Uint8Array.from(atob(secret.slice(6)),x=>x.charCodeAt(0));
 const k=await crypto.subtle.importKey('raw',bytes,{name:'HMAC',hash:'SHA-256'},false,['sign']);
 const sig=new Uint8Array(await crypto.subtle.sign('HMAC',k,new TextEncoder().encode(id+'.'+ts+'.'+raw)));
 const expected=btoa(String.fromCharCode(...sig));
 return signatures.split(' ').some(s=>s.startsWith('v1,')&&constantEqual(s.slice(3),expected));
 }catch{return false}
}
export function webhookRecord(event,from,knownSubjects=subjects){
 const d=event?.data||{},kind=Object.keys(knownSubjects).find(k=>knownSubjects[k]===d.subject);
 const status=({'email.sent':'sent','email.delivered':'delivered','email.delivery_delayed':'delayed','email.bounced':'bounced','email.failed':'failed','email.complained':'complained','email.suppressed':'suppressed'})[event?.type];
 if(!kind||!status||!from||emailAddress(d.from)!==emailAddress(from)||typeof d.email_id!=='string'||!Array.isArray(d.to)||d.to.length!==1||typeof d.to[0]!=='string'||typeof event.created_at!=='string'||!Number.isFinite(Date.parse(event.created_at)))return null;
 return {p_provider:d.email_id,p_kind:kind,p_recipient:emailAddress(d.to[0]),p_status:status,p_at:event.created_at};
}
