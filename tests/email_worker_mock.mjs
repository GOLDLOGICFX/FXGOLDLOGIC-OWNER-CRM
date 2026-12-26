import assert from 'node:assert/strict'
const env={FX_EMAIL_WORKER_SECRET:'fixture-secret-32-characters-long-test',FX_RESEND_API_KEY:'re_mock_only',FX_EMAIL_FROM:'FXGOLDLOGIC <no-reply@example.invalid>',SUPABASE_URL:'https://backend.invalid',SUPABASE_SERVICE_ROLE_KEY:'synthetic-service-role'}
let handler,requests=[]
globalThis.Deno={env:{get:k=>env[k]},serve:fn=>{handler=fn}}
globalThis.fetch=async(url,init)=>{
 requests.push({url,headers:init.headers,body:JSON.parse(init.body)})
 if(url.endsWith('fx_email_claim_v1'))return Response.json([{id:'fixture-uuid',kind:'approved',email:'member@example.invalid',expiry:'2027-01-01T00:00:00Z',lease:'lease-fixture'}])
 if(url==='https://api.resend.com/emails')return Response.json({id:'fixture-resend-id'})
 return new Response('',{status:200})
}
await import('../supabase/functions/fx-email-worker/index.ts')
const req=(key)=>new Request('https://edge.invalid',{method:'POST',headers:{'x-fx-email-worker':key}})
assert.equal((await handler(req('wrong'))).status,401);assert.equal(requests.length,0)
const r=await handler(req(env.FX_EMAIL_WORKER_SECRET));assert.equal(r.status,200);assert.equal((await r.json()).accepted,1)
const send=requests.find(x=>x.url==='https://api.resend.com/emails');assert.equal(send.headers['Idempotency-Key'],'fxgoldlogic/fixture-uuid');assert.equal(send.body.to[0],'member@example.invalid')
const finish=requests.find(x=>x.url.endsWith('fx_email_finish_v1'));assert.equal(finish.body.p_outcome,'accepted');assert.equal(finish.body.p_provider,'fixture-resend-id')
requests=[];env.FX_EMAIL_FROM='onboarding@resend.dev'
assert.equal((await handler(req(env.FX_EMAIL_WORKER_SECRET))).status,503);assert.equal(requests.some(x=>x.url==='https://api.resend.com/emails'),false)
console.log('PASS: worker authorization, mocked provider accepted receipt, idempotency key, unconfigured sender blocked')
