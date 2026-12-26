import assert from 'node:assert/strict'
const {chromium}=await import(process.env.PLAYWRIGHT_CORE_PATH||'playwright-core')
const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true,args:['--no-sandbox']})
const root=process.env.TEST_APP_URL||'http://127.0.0.1:4178'
const ownerId='11111111-1111-4111-8111-111111111111'
const memberId='22222222-2222-4222-8222-222222222222'
const user={id:ownerId,aud:'authenticated',role:'authenticated',email:'owner@example.invalid',app_metadata:{provider:'email'},user_metadata:{},created_at:'2026-01-01T00:00:00Z',email_confirmed_at:'2026-01-01T00:00:00Z',factors:[{id:'33333333-3333-4333-8333-333333333333',factor_type:'totp',status:'verified',created_at:'2026-01-01T00:00:00Z',updated_at:'2026-01-01T00:00:00Z'}]}
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url')
let mutationCalls=[],serviceCalls=[]
const fixtureService={id:'44444444-4444-4444-8444-444444444444',service_key:'supabase',name:'Supabase',category:'Database',purpose:'Backend',dependency:'',website:'https://supabase.com',dashboard:'',status_url:'',pricing_url:'',deployment:'configured',billing_type:'paid',plan:'Fixture',currency:'MYR',monthly_price:25,yearly_price:240,cycle:'monthly',trial_start:null,trial_end:null,renewal_date:'2020-01-01',auto_renew:true,billing_verified:'2026-12-01',quota:'',reference_price:'',notes:'',manual_status:'unknown',manual_note:'',manual_checked_at:null,maintenance_due:null,updated_at:null}

const session=(aal)=>({access_token:enc({alg:'HS256',typ:'JWT'})+'.'+enc({sub:ownerId,role:'authenticated',aal,amr:[{method:'password',timestamp:1}],exp:Math.floor(Date.now()/1000)+3600})+'.dGVzdA',token_type:'bearer',expires_in:3600,refresh_token:'mock-refresh-token',user})
const baseOverview={as_of:'2026-12-26T00:00:00Z',members:1,active:0,pending:1,expired:0,lessons:1,announcements:1,settings:{maintenance:false,maintenance_message:'',updated_at:'2026-12-26T00:00:00Z'},audit:[]}
async function context(role,aal,width,height){
 const ctx=await browser.newContext({viewport:{width,height}})
 const errors=[]
 const page=await ctx.newPage();page.setDefaultTimeout(10000);page.on('pageerror',e=>errors.push(e.message))
 await page.route('https://crm-test.invalid/**',async route=>{
  const r=route.request(),path=new URL(r.url()).pathname,method=r.method()
  let body=null,status=200
  if(method==='OPTIONS')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-methods':'GET,POST,OPTIONS','access-control-allow-headers':'*'}})
  if(path.endsWith('/auth/v1/token'))body=session(aal)
  else if(path.endsWith('/auth/v1/user'))body=user
  else if(path.endsWith('/auth/v1/logout'))body={}
  else if(path.endsWith('/rest/v1/member_profiles'))body={role,status:'active'}
  else if(path.endsWith('/rpc/fx_crm_owner_session_v1'))body={id:ownerId,name:'RAVIN'}
  else if(path.endsWith('/rpc/fx_crm_overview_v1'))body=baseOverview
  else if(path.endsWith('/rpc/fx_crm_list_services_v1'))body=[fixtureService]
  else if(path.endsWith('/rpc/fx_crm_save_service_v1')){serviceCalls.push(r.postDataJSON());body=fixtureService.id}
  else if(path.endsWith('/rpc/fx_crm_list_members_v1'))body={total:1,items:[{id:memberId,full_name:'Test Member',email:'member@example.invalid',status:'pending',effective_status:'pending',membership_start:null,membership_expiry:null,lifetime:false}]}
  else if(path.endsWith('/rpc/fx_crm_change_membership_v1')){mutationCalls.push(r.postDataJSON());body=null}
  else if(path.endsWith('/fx_member_lessons')||path.endsWith('/fx_member_announcements'))body=[]
  else if(path.endsWith('/rpc/fx_owner_capture_status_v1'))body={heartbeat_state:'recent',live_publishing_enabled:false}
  else if(path.endsWith('/rpc/fx_owner_mt5_research_status_v1'))body={mode:'research',live_publishing_enabled:false,paper_engine_ready:false,decision:'NO_SIGNAL',approved_models:0}
  else {status=404;body={message:'Mock endpoint unavailable'}}
  await route.fulfill({status,contentType:'application/json',headers:{'access-control-allow-origin':'*'},body:JSON.stringify(body)})
 })
 await page.goto(root)
 await page.getByLabel('Email',{exact:true}).fill('owner@example.invalid')
 await page.getByLabel('Password',{exact:true}).fill('not-a-real-password')
 await page.getByRole('button',{name:'Sign in',exact:true}).click()
 return {ctx,page,errors}
}
try{
 const a=await context('member','aal2',1440,900)
 await a.page.getByText('Active owner access required.',{exact:true}).waitFor();assert.equal(await a.page.getByText('Membership operations').count(),0);await a.ctx.close()
 const b=await context('owner','aal1',390,844)
 await b.page.getByRole('heading',{name:'Verify your identity'}).waitFor();assert.equal(await b.page.getByText('Membership operations').count(),0);await b.ctx.close()
 const c=await context('owner','aal2',1440,900)
 await c.page.getByRole('heading',{name:'Membership operations'}).waitFor()
 await c.page.getByRole('button',{name:'Members',exact:true}).click()
 await c.page.getByText('Test Member',{exact:true}).waitFor()
 await c.page.getByRole('button',{name:'Manage',exact:true}).click()
 await c.page.getByLabel('Duration',{exact:true}).selectOption('lifetime')
 c.page.once('dialog',d=>d.accept())
 await c.page.getByRole('button',{name:'Confirm membership change'}).click()
 await c.page.getByText('Membership updated.',{exact:true}).waitFor()
 assert.deepEqual(mutationCalls,[{p_member:memberId,p_action:'activate',p_duration:'lifetime'}])
 assert.equal(c.errors.length,0)
 await c.page.getByRole('button',{name:'System & Services',exact:true}).click()
 await c.page.getByText('MYR 25.00 / month · MYR 300.00 / year',{exact:true}).waitFor()
 await c.page.getByText('Endpoint responded',{exact:true}).waitFor()
 await c.page.getByRole('button',{name:'Details & manage'}).click()
 await c.page.getByLabel('Monthly price',{exact:true}).fill('29')
 await c.page.getByRole('button',{name:'Save service details'}).click()
 await c.page.getByText('Service details saved.',{exact:true}).waitFor()
 assert.equal(serviceCalls[0].p_data.monthly_price,29)
 assert.equal(serviceCalls[0].p_id,fixtureService.id)
 assert.equal(c.errors.length,0)
 for(const width of [1440,820,390]){await c.page.setViewportSize({width,height:900});assert(await c.page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),'Viewport overflow at '+width)}
 await c.page.getByLabel('Navigate workspace').selectOption('Overview')
 await c.page.getByRole('heading',{name:'Membership operations'}).waitFor()
 assert(await c.page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),'Mobile overview overflow')
 await c.ctx.close()
 console.log('Mock browser checks passed: member denied; AAL1 MFA-gated; verified owner dashboard; lifetime RPC arguments; 1440/820/390 widths.')
}finally{await browser.close()}
