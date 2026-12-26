import fs from 'node:fs/promises'
import assert from 'node:assert/strict'
const {PGlite}=await import(process.env.PGLITE_PATH||'@electric-sql/pglite')
const db=new PGlite()
const owner='11111111-1111-4111-8111-111111111111',member='22222222-2222-4222-8222-222222222222',pending='33333333-3333-4333-8333-333333333333'
const fixture=`
create role anon; create role authenticated; create role service_role;
create schema auth; create schema storage;
grant usage on schema auth,storage to anon,authenticated;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.sub',true),''),nullif(current_setting('test.uid',true),''))::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,jsonb_build_object('aal',current_setting('test.aal',true))) $$;
create table public.member_profiles(id uuid primary key references auth.users(id) on delete cascade,full_name text,phone text,role text not null default 'member' check(role in ('owner','member')),status text not null default 'pending' check(status in ('pending','active','expired','suspended','rejected','deactivated')),approved_at timestamptz,membership_start timestamptz,membership_expiry timestamptz,created_at timestamptz not null default now());
create table public.membership_audit(member_id uuid,changed_by uuid,old_status text,new_status text,old_role text,new_role text,old_expiry timestamptz,new_expiry timestamptz);
create function public.fx_log_membership() returns trigger language plpgsql security definer set search_path='' as $$ begin
 insert into public.membership_audit(member_id,changed_by,old_status,new_status,old_role,new_role,old_expiry,new_expiry) values(new.id,auth.uid(),old.status,new.status,old.role,new.role,old.membership_expiry,new.membership_expiry); return new;
end $$;
create trigger fx_membership_audit_trigger after update on public.member_profiles for each row when ((old.status is distinct from new.status) or (old.role is distinct from new.role) or (old.membership_expiry is distinct from new.membership_expiry)) execute function public.fx_log_membership();
create table public.fx_member_lessons(id uuid primary key default gen_random_uuid(),title text not null,category text not null,description text not null,transcript text not null default '',object_path text unique not null,duration_seconds integer not null,published boolean not null default false,created_at timestamptz default now());
create table public.fx_member_announcements(id uuid primary key default gen_random_uuid(),category text not null,title text not null,body text not null,published boolean not null default false,starts_at timestamptz default now(),ends_at timestamptz,created_at timestamptz default now());
create table public.fx_member_help_requests(id uuid primary key);
create table storage.buckets(id text primary key,public boolean,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text);
insert into storage.buckets values('fxgoldlogic-education',false,52428800,array['video/mp4']);
alter table public.member_profiles enable row level security;
alter table public.fx_member_lessons enable row level security;
alter table public.fx_member_announcements enable row level security;
alter table public.fx_member_help_requests enable row level security;
alter table storage.objects enable row level security;
grant select on public.member_profiles to authenticated;
create policy member_self on public.member_profiles for select to authenticated using(id=auth.uid());
grant insert,select on storage.objects to authenticated;
create function public.fx_is_owner() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.member_profiles where id=auth.uid() and role='owner' and status='active') $$;
create function public.fx_has_member_access() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.member_profiles where id=auth.uid() and ((role='owner' and status='active' and auth.jwt()->>'aal'='aal2') or (role='member' and status='active' and membership_expiry>now()))) $$;
insert into auth.users values ('${owner}','owner@example.invalid',now()),('${member}','member@example.invalid',now()),('${pending}','pending@example.invalid',null);
insert into public.member_profiles(id,full_name,role,status,approved_at,membership_start,membership_expiry) values ('${owner}','RAVIN','owner','active',now(),null,null),('${member}','Synthetic member','member','pending',null,null,null),('${pending}','Unverified','member','pending',null,null,null);
create table public.fx_research_runs(approved boolean);
create table public.fx_ai_models(approved boolean);
create table public.fx_engine_state(id int,live_publishing_enabled boolean);
insert into public.fx_engine_state values(1,false);
`
const query=(sql,params=[])=>db.query(sql,params)
const scalar=async(sql,params=[])=>Object.values((await query(sql,params)).rows[0])[0]
async function login(role,id,aal){await db.exec('reset role');await query('select set_config($1,$2,false)',['test.uid',id]);await query('select set_config($1,$2,false)',['test.aal',aal]);await db.exec('set role '+role)}

await db.exec(fixture)
await db.exec('create role supabase_admin superuser; set role supabase_admin;')
await db.exec(await fs.readFile(new URL('../supabase/REFERENCE_ONLY/PRODUCTION_INSTALL_ALREADY_APPLIED.sql',import.meta.url),'utf8'))
await db.exec(await fs.readFile(new URL('../supabase/03_EMAIL_NOTIFICATIONS_INSTALL.sql',import.meta.url),'utf8'))
assert.equal(await scalar('select enabled from public.fx_email_settings'),false)
assert.equal(await scalar('select count(*)::int from public.fx_crm_services'),16)
await login('authenticated',member,'aal2')
await assert.rejects(()=>query('select public.fx_email_owner_status_v1()'),/Verified active owner/)
await assert.rejects(()=>query('select public.fx_email_claim_v1()'),/permission denied/)
await assert.rejects(()=>query('select * from public.fx_email_jobs'),/permission denied/)
await assert.rejects(()=>query('select public.fx_email_receipt_v1(NULL,NULL,NULL,NULL,NULL)'),/permission denied/)
await login('authenticated',owner,'aal1')
await assert.rejects(()=>query('select public.fx_email_owner_enable_v1(true)'),/Verified active owner/)
await login('authenticated',owner,'aal2')
await assert.rejects(()=>query('select public.fx_email_owner_enable_v1(true)'),/Configure and check/)
await query("select public.fx_crm_change_membership_v1($1,'activate','1_month')",[member])
assert.equal((await scalar('select public.fx_email_owner_status_v1()')).queued,0)
await login('service_role','','')
await query("select public.fx_email_worker_health_v1('ready','synthetic config')")
assert.deepEqual(await scalar('select public.fx_email_claim_v1()'),[])
await login('authenticated',owner,'aal2')
await assert.rejects(()=>query('select public.fx_email_owner_enable_v1(true)'),/Confirm a signed Auth test delivery/)
await login('service_role','','')
await query("select public.fx_email_receipt_v1('fixture-auth','registration','member@example.invalid','delivered',now())")
await login('authenticated',owner,'aal2')
await query('select public.fx_email_owner_enable_v1(true)')
await query("select public.fx_crm_change_membership_v1($1,'extend','1_month')",[member])
let status=await scalar('select public.fx_email_owner_status_v1()')
assert.equal(status.queued,1);assert.equal(status.items[0].kind,'renewed')
await assert.rejects(()=>query("select public.fx_crm_change_membership_v1($1,'activate','1_month')",[pending]),/verify email/)
await login('service_role','','')
let jobs=await scalar('select public.fx_email_claim_v1()')
assert.equal(jobs.length,1);assert.equal(jobs[0].kind,'renewed');assert.equal(jobs[0].email,'member@example.invalid')
assert.deepEqual(await scalar('select public.fx_email_claim_v1()'),[])
await query("select public.fx_email_finish_v1($1,$2,'fixture-renewed','accepted',null)",[jobs[0].id,jobs[0].lease])
await query("select public.fx_email_receipt_v1('fixture-renewed','renewed','member@example.invalid','delivered',now())")
await query("select public.fx_email_receipt_v1('fixture-renewed','renewed','member@example.invalid','sent',now()-interval '1 minute')")
await query("select public.fx_email_receipt_v1('fixture-auth','registration','member@example.invalid','delivered',now())")
await login('authenticated',owner,'aal2')
status=await scalar('select public.fx_email_owner_status_v1()')
assert.equal(status.delivered,2);assert.ok(status.items.some(x=>x.kind==='registration'&&x.recipient==='m***@example.invalid'))
assert.ok(status.items.some(x=>x.kind==='renewed'&&x.status==='delivered'))
assert.ok(!JSON.stringify(status).includes('member@example.invalid'))
// Simulate confirmed applicant, then approve and reject distinct pending user.
await db.exec('reset role')
await query('update auth.users set email_confirmed_at=now() where id=$1',[pending])
const rejected='44444444-4444-4444-8444-444444444444'
await query("insert into auth.users values($1,'reject@example.invalid',now())",[rejected])
await query("insert into public.member_profiles(id,role,status) values($1,'member','pending')",[rejected])
await login('authenticated',owner,'aal2')
await query("select public.fx_crm_change_membership_v1($1,'activate','2_weeks')",[pending])
await query('select public.fx_crm_reject_member_v1($1)',[rejected])
await assert.rejects(()=>query('select public.fx_crm_reject_member_v1($1)',[member]),/Only pending/)
await query("select public.fx_crm_set_maintenance_v1(true,'Fixture maintenance')")
await login('service_role','','')
jobs=await scalar('select public.fx_email_claim_v1()')
assert.equal(jobs.filter(x=>x.kind==='approved').length,1)
assert.equal(jobs.filter(x=>x.kind==='rejected').length,1)
assert.equal(jobs.filter(x=>x.kind==='maintenance').length,2)
for(const job of jobs)await query("select public.fx_email_finish_v1($1,$2,$3,'accepted',null)",[job.id,job.lease,'fixture-'+job.id])
// Expiry scan must use exact term, only once (including repeated scheduler calls).
await db.exec('reset role')
await query("update public.member_profiles set membership_expiry=now()+interval '6 days' where id=$1",[member])
await login('service_role','','')
jobs=await scalar('select public.fx_email_claim_v1()')
assert.equal(jobs.filter(x=>x.kind==='expiring').length,1)
for(const job of jobs)await query("select public.fx_email_finish_v1($1,$2,$3,'accepted',null)",[job.id,job.lease,'fixture-'+job.id])
assert.deepEqual(await scalar('select public.fx_email_claim_v1()'),[])
await db.exec('reset role')
await query("update public.fx_email_settings set enabled_since=now()-interval '1 day'")
await query("update public.member_profiles set membership_expiry=now()-interval '1 second' where id=$1",[member])
await login('service_role','','')
jobs=await scalar('select public.fx_email_claim_v1()')
assert.equal(jobs.filter(x=>x.kind==='expired').length,1)
for(const job of jobs)await query("select public.fx_email_finish_v1($1,$2,$3,'accepted',null)",[job.id,job.lease,'fixture-'+job.id])
assert.deepEqual(await scalar('select public.fx_email_claim_v1()'),[])
await login('authenticated',owner,'aal2')
await query("select public.fx_crm_change_membership_v1($1,'extend','1_month')",[member])
await query('select public.fx_email_owner_enable_v1(false)')
assert.equal((await scalar('select public.fx_email_owner_status_v1()')).queued,0)
await login('service_role','','')
assert.deepEqual(await scalar('select public.fx_email_claim_v1()'),[])
await db.exec('reset role')
assert.equal(await scalar('select live_publishing_enabled from public.fx_engine_state'),false)
assert.equal(await scalar('select count(*)::int from public.fx_crm_services'),16)
console.log('PASS: disabled install, MFA/member denial, service-only claims, approved/renewed/rejected/maintenance, expiry de-duplication, signed receipt persistence, masked history, pause, live flag unchanged')
await db.close()
