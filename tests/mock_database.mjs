import fs from 'node:fs/promises'
import assert from 'node:assert/strict'
const {PGlite}=await import(process.env.PGLITE_PATH||'@electric-sql/pglite')
const db=new PGlite()
const owner='11111111-1111-4111-8111-111111111111',member='22222222-2222-4222-8222-222222222222',pending='33333333-3333-4333-8333-333333333333'
const fixture=`
create role anon; create role authenticated;
create schema auth; create schema storage;
grant usage on schema auth,storage to anon,authenticated;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid',true),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('aal',current_setting('test.aal',true)) $$;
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
let migration=await fs.readFile(new URL('../supabase/REFERENCE_ONLY/01_OWNER_CRM_REVIEW_REQUIRED.sql',import.meta.url),'utf8')
const preflight=await fs.readFile(new URL('../supabase/00_READ_ONLY_PREFLIGHT.sql',import.meta.url),'utf8')
await db.exec(fixture)
const p=await scalar(preflight);assert.equal(p.live_publishing_enabled,false)
await assert.rejects(()=>db.exec(migration),/Review gate/)
await db.exec('rollback')
migration=migration.replace(/do \$\$ begin\n  raise exception 'Review gate:[^\n]*\nend \$\$;\n/,'')
await db.exec(migration)
await login('anon','','aal1');await assert.rejects(()=>query('select public.fx_crm_owner_session_v1()'),/permission denied/)
await login('authenticated',member,'aal2');await assert.rejects(()=>query('select public.fx_crm_owner_session_v1()'),/Verified active owner required/)
await assert.rejects(()=>query("select public.fx_crm_change_membership_v1($1,'activate','lifetime')",[member]),/Verified active owner required/)
await login('authenticated',owner,'aal1');await assert.rejects(()=>query('select public.fx_crm_overview_v1()'),/Verified active owner required/)
await login('authenticated',owner,'aal2');assert.equal((await scalar('select public.fx_crm_owner_session_v1()')).id,owner)
assert.equal((await scalar("select public.fx_crm_list_members_v1('',0,40)")).total,2)
await assert.rejects(()=>query("select public.fx_crm_change_membership_v1($1,'activate','1_month')",[owner]),/Member not found/)
await assert.rejects(()=>query("select public.fx_crm_change_membership_v1($1,'activate','1_month')",[pending]),/verify email/)
await query("select public.fx_crm_change_membership_v1($1,'activate','2_weeks')",[member])
let row=(await scalar("select public.fx_crm_list_members_v1('Synthetic',0,40)")).items[0]
assert.equal(row.status,'active');assert.equal(Math.round((Date.parse(row.membership_expiry)-Date.parse(row.membership_start))/86400000),14)
await login('authenticated',member,'aal1');assert.equal(await scalar('select public.fx_has_member_access()'),true)
await login('authenticated',owner,'aal2');await query("select public.fx_crm_change_membership_v1($1,'extend','1_month')",[member])
row=(await scalar("select public.fx_crm_list_members_v1('Synthetic',0,40)")).items[0];assert(Date.parse(row.membership_expiry)-Date.parse(row.membership_start)>40*86400000)
await query("select public.fx_crm_change_membership_v1($1,'activate','2_months')",[member]);row=(await scalar("select public.fx_crm_list_members_v1('Synthetic',0,40)")).items[0];assert(Date.parse(row.membership_expiry)-Date.parse(row.membership_start)>55*86400000)
await query("select public.fx_crm_change_membership_v1($1,'activate','lifetime')",[member]);row=(await scalar("select public.fx_crm_list_members_v1('Synthetic',0,40)")).items[0];assert.equal(row.lifetime,true)
await assert.rejects(()=>query("select public.fx_crm_change_membership_v1($1,'extend','1_month')",[member]),/Lifetime membership/)
await query("select public.fx_crm_change_membership_v1($1,'deactivate',null)",[member]);await login('authenticated',member,'aal1');assert.equal(await scalar('select public.fx_has_member_access()'),false)
await assert.rejects(()=>query("insert into storage.objects(bucket_id,name) values('fxgoldlogic-education','lessons/fixture.mp4')"),/row-level security/)
await login('authenticated',owner,'aal2');await query("insert into storage.objects(bucket_id,name) values('fxgoldlogic-education','lessons/fixture.mp4')")
const lesson=await scalar("select public.fx_crm_save_lesson_v1(null,'Test','Gold','Synthetic lesson','','lessons/fixture.mp4',60,true)");assert(lesson)
await assert.rejects(()=>query("select public.fx_crm_save_lesson_v1(null,'Test','Gold','Synthetic lesson','','lessons/missing.mp4',60,true)"),/Upload video/)
assert(await scalar("select public.fx_crm_save_announcement_v1(null,'news','Fixture','Synthetic announcement',true)"))
await query("select public.fx_crm_set_maintenance_v1(true,'Fixture notice')")
await login('authenticated',member,'aal1');assert.equal((await scalar('select public.fx_crm_member_state_v1()')).maintenance,true)
await assert.rejects(()=>query('select * from public.fx_crm_audit'),/permission denied/)
await login('authenticated',owner,'aal2');await query("select public.fx_crm_set_maintenance_v1(false,'')");assert.equal((await scalar('select public.fx_crm_overview_v1()')).settings.maintenance,false)
await db.exec('reset role');assert.equal(await scalar('select live_publishing_enabled from public.fx_engine_state where id=1'),false)
assert.equal(await scalar('select count(*)::int from public.fx_research_runs'),0)
assert.equal(await scalar("select count(*)::int from public.membership_audit where member_id=$1 and changed_by=$2",[member,owner]),5)
assert(await scalar('select approved_at from public.member_profiles where id=$1',[member]))
assert.equal(await scalar("select count(*)::int from information_schema.columns where table_schema='public' and table_name='member_profiles' and column_name='premium_access'"),0)
const baseServiceMigration=await fs.readFile(new URL('../supabase/REFERENCE_ONLY/02_SERVICES_REVIEW_REQUIRED.sql',import.meta.url),'utf8')
await assert.rejects(()=>db.exec(baseServiceMigration),/Review gate/)
await db.exec('rollback')
await db.exec(baseServiceMigration.replace(/do \$\$ begin\n  raise exception 'Review gate:[^\n]*\nend \$\$;\n/,''))
await login('anon','','aal1');await assert.rejects(()=>query('select public.fx_crm_list_services_v1()'),/permission denied/)
await login('authenticated',member,'aal2');await assert.rejects(()=>query('select public.fx_crm_list_services_v1()'),/Verified active owner required/)
await assert.rejects(()=>query("select public.fx_crm_save_service_v1(null,'{}')"),/Verified active owner required/)
await login('authenticated',owner,'aal1');await assert.rejects(()=>query('select public.fx_crm_list_services_v1()'),/Verified active owner required/)
await login('authenticated',owner,'aal2');await assert.rejects(()=>query('select * from public.fx_crm_services'),/permission denied/)
const services=await scalar('select public.fx_crm_list_services_v1()')
assert.equal(services.length,15);assert(services.every(s=>s.monthly_price===null&&s.yearly_price===null&&s.manual_status==='unknown'))
const sample={name:'Fixture provider',category:'Testing',deployment:'configured',billing_type:'paid',currency:'MYR',cycle:'monthly',monthly_price:19.9,yearly_price:199,trial_start:'2026-12-01',trial_end:'2026-12-31',renewal_date:'2027-01-01',manual_status:'online',manual_note:'Verified fixture',billing_verified:'2026-12-26',record_health:true}
const serviceId=await scalar('select public.fx_crm_save_service_v1(null,$1)',[JSON.stringify(sample)])
let saved=(await scalar('select public.fx_crm_list_services_v1()')).find(s=>s.id===serviceId)
assert.equal(saved.monthly_price,19.9);assert.equal(saved.manual_status,'online');assert(saved.manual_checked_at)
const stamp=saved.manual_checked_at
await scalar('select public.fx_crm_save_service_v1($1,$2)',[serviceId,JSON.stringify({...sample,notes:'Changed note',record_health:false})])
saved=(await scalar('select public.fx_crm_list_services_v1()')).find(s=>s.id===serviceId)
assert.equal(saved.manual_checked_at,stamp);assert.equal(saved.notes,'Changed note')
await assert.rejects(()=>query('select public.fx_crm_save_service_v1($1,$2)',[serviceId,JSON.stringify({...sample,monthly_price:-10})]),/check constraint/)
await assert.rejects(()=>query('select public.fx_crm_save_service_v1($1,$2)',[serviceId,JSON.stringify({...sample,billing_type:'shared'})]),/duplicate/)
await assert.rejects(()=>query('select public.fx_crm_save_service_v1($1,$2)',[serviceId,JSON.stringify({...sample,manual_note:''})]),/manual health/)
await assert.rejects(()=>query('select public.fx_crm_save_service_v1($1,$2)',[serviceId,JSON.stringify({...sample,website:'javascript:alert(1)'})]),/check constraint/)
await db.exec('reset role');assert.equal(await scalar('select live_publishing_enabled from public.fx_engine_state where id=1'),false)
console.log('V0.2 services: review gate, 15 seeds, owner-only list/save, isolated table, create/edit, check timestamp, costs, safe scheme, manual evidence, research unchanged — passed.')

await db.close()
console.log('Isolated PostgreSQL fixture: preflight, review gate, role/MFA denial, durations, email verification, lifetime, deactivation, storage policy, publication, maintenance, audit isolation, research unchanged — passed.')
