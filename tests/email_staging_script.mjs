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

let stage=await fs.readFile(new URL('../supabase/FXGOLDLOGIC_V04_Email_Staging_Install.sql',import.meta.url),'utf8')
stage=stage.split('\n').filter(line=>!line.startsWith('\\')).map(line=>line.replace(/\\gset$/, ';')).join('\n')
const results=await db.exec(stage)
const result=results.at(-1).rows[0].fxgoldlogic_email_install
assert.equal(result.email_staging,'passed_rolled_back')
assert.equal(result.email_module,'installed_disabled')
assert.equal(result.queued,0)
assert.equal(result.live_publishing_enabled,false)
console.log('PASS: actual local staging script, owner/denied member and rolled-back mutation tests')
await db.close()
