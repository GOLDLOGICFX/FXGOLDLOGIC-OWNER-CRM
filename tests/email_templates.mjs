import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import {renderEmail,subjects,verifyWebhook,webhookRecord} from '../supabase/functions/_shared/email.mjs'
for(const kind of Object.keys(subjects).filter(x=>!['registration','password_reset'].includes(x))){
 const m=renderEmail({kind,expiry:'9999-12-31T00:00:00Z',maintenance_message:'<script>alert("test")</script>'});
 assert.equal(m.subject,subjects[kind]);assert.ok(m.html.includes('BY DHRUVORA'));assert.ok(!m.html.includes('<script>'))
}
for(const name of ['confirm-signup','reset-password']){
 const html=await fs.readFile(new URL('../email-templates/'+name+'.html',import.meta.url),'utf8')
 assert.equal((html.match(/\{\{ \.ConfirmationURL \}\}/g)||[]).length,2)
}
const event={type:'email.delivered',created_at:new Date().toISOString(),data:{email_id:'synthetic-id',from:'FXGOLDLOGIC <no-reply@example.invalid>',to:['member@example.invalid'],subject:subjects.registration}}
const raw=JSON.stringify(event),ts=String(Math.floor(Date.now()/1000)),id='msg_fixture',key=crypto.getRandomValues(new Uint8Array(32))
const secret='whsec_'+btoa(String.fromCharCode(...key))
const k=await crypto.subtle.importKey('raw',key,{name:'HMAC',hash:'SHA-256'},false,['sign'])
const sig=btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.sign('HMAC',k,new TextEncoder().encode(id+'.'+ts+'.'+raw)))))
const headers=new Headers({'svix-id':id,'svix-timestamp':ts,'svix-signature':'v1,'+sig})
assert.ok(await verifyWebhook(raw,headers,secret))
assert.equal(await verifyWebhook(raw+' ',headers,secret),false)
assert.equal(await verifyWebhook(raw,headers,secret,Date.now()+360000),false)
assert.equal(webhookRecord(event,'FXGOLDLOGIC <no-reply@example.invalid>').p_kind,'registration')
assert.equal(webhookRecord(event,'other@example.invalid'),null)
assert.equal(webhookRecord({...event,data:{...event.data,subject:'Unrelated email'}},'no-reply@example.invalid'),null)
console.log('PASS: eight templates, escaping, preserved Auth confirmation URL, HMAC signature, tamper/old-event/wrong-sender denial')
