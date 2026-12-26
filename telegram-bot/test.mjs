import assert from 'node:assert/strict'
import worker from './worker.mjs'
import {webcrypto} from 'node:crypto'
if(!globalThis.crypto)Object.defineProperty(globalThis,'crypto',{value:webcrypto})
const secret='test-secret-012345678901234567890123456789'
let responsePayload=null,aiCalls=0
globalThis.fetch=async(url,options)=>{assert(url.startsWith('https://api.telegram.org/bot'));responsePayload=JSON.parse(options.body);return new Response(JSON.stringify({ok:true}),{status:200})}
const env={TELEGRAM_BOT_TOKEN:'123456789:mock_test_token_not_real_12345',TELEGRAM_WEBHOOK_SECRET:secret,AI_ENABLED:'false'}
const invoke=(text,extra={},provided=secret,path='/telegram')=>worker.fetch(new Request('https://test.workers.dev'+path,{method:'POST',headers:{'X-Telegram-Bot-Api-Secret-Token':provided},body:JSON.stringify({message:{chat:{id:123,type:'private',...extra},from:{is_bot:false},text}})}),env)
assert.equal((await invoke('/start',{},'wrong')).status,401);assert.equal(responsePayload,null)
assert.equal((await worker.fetch(new Request('https://test.workers.dev/telegram'),env)).status,404)
assert.equal((await invoke('/start',{type:'group'})).status,200);assert.equal(responsePayload,null)
for(const [cmd,pattern] of [['/start',/secure FXGOLDLOGIC/],['/membership',/two weeks/],['/signals',/does not provide trading/],['/support',/Customer Service/],['/education',/Learn/],['/install',/installation guide/]]){
 assert.equal((await invoke(cmd)).status,200);assert.match(responsePayload.text,pattern)
 assert.equal(responsePayload.reply_markup.inline_keyboard[0][0].url,'https://fxgoldlogic.pages.dev/?register=1')
}
env.AI_ENABLED='true';env.AI={run:async()=>{aiCalls++;return {response:'support'}}};env.FAQ_PER_CHAT={limit:async()=>({success:true})};env.FAQ_GLOBAL=env.FAQ_PER_CHAT
assert.equal((await invoke('/ask Where can I find assistance')).status,200);assert.equal(aiCalls,1);assert.match(responsePayload.text,/Customer Service/)
assert.equal((await invoke('/ask my password is secret')).status,200);assert.equal(aiCalls,1)
env.AI.run=async()=>{aiCalls++;return {response:'buy gold immediately'}}
assert.equal((await invoke('/ask What does this platform do')).status,200);assert.doesNotMatch(responsePayload.text,/buy gold immediately/)
env.FAQ_GLOBAL={limit:async()=>({success:false})}
await invoke('/ask What does this platform do');assert.equal(aiCalls,2)
console.log('Telegram worker security, fixed reply, optional AI intent and rate-limit tests passed.')
