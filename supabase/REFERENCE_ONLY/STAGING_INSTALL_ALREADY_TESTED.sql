-- FXGOLDLOGIC BY DHRUVORA | Staging installation and test, 26 Dec 2026.
-- Execute ONLY with psql inside the network-isolated fxgoldlogic-staging-db container.
-- Do not paste into Supabase SQL Editor. Requires explicit staging psql flag.
\set ON_ERROR_STOP on
\if :{?FXCRM_LOCAL_STAGING}
\else
\echo 'STOP: staging-only flag missing'
\quit
\endif
BEGIN;
SET LOCAL lock_timeout='3s';
DO $before$
DECLARE v_owner uuid; v_member uuid;
BEGIN
 if current_user <> 'supabase_admin' then raise exception 'Use isolated container local supabase_admin account only.'; end if;
 if to_regclass('public.fx_crm_settings') is not null or to_regclass('public.fx_crm_services') is not null or to_regclass('public.fx_crm_audit') is not null
 then raise exception 'CRM objects already exist; stop for review.'; end if;
 if not exists(select 1 from public.fx_engine_state where id=1 and live_publishing_enabled=false)
 or exists(select 1 from public.fx_ai_models where approved=true) then raise exception 'Research boundary not safe.'; end if;
 select id into v_owner from public.member_profiles where role='owner' and status='active' order by id limit 1;
 select id into v_member from public.member_profiles where role='member' order by id limit 1;
 if v_owner is null or v_member is null then raise exception 'Staging owner and test member are required.'; end if;
 perform set_config('fxcrm.stage_owner_id',v_owner::text,true);
 perform set_config('fxcrm.stage_member_id',v_member::text,true);
 perform set_config('fxcrm.stage_research_count',(select count(*)::text from public.fx_research_runs),true);
 perform set_config('fxcrm.stage_audit_count',(select count(*)::text from public.membership_audit),true);
 perform set_config('fxcrm.stage_profile_hash',(select md5(coalesce(string_agg(to_jsonb(m)::text,'' order by m.id),'')) from public.member_profiles m),true);
 perform set_config('fxcrm.stage_access_hash',md5(pg_get_functiondef('public.fx_has_member_access()'::regprocedure)),true);
 perform set_config('fxcrm.stage_trigger_hash',md5(pg_get_functiondef('public.fx_log_membership()'::regprocedure)),true);
END $before$;
-- FXGOLDLOGIC BY DHRUVORA • OWNER CRM V0.2 SCHEMA-ADAPTED • REVIEW REQUIRED
-- DO NOT RUN UNTIL 00_READ_ONLY_PREFLIGHT HAS BEEN REVIEWED AND SUPABASE BACKUP/STAGING CONFIRMED.
-- No research, paper-signal, AI model, capture-worker or engine-state mutations.
-- Matched to the 26 December 2026 preflight: status and membership_expiry control member access.
-- No additional membership entitlement field, existing function replacement or audit trigger changes.
-- The following section is a candidate migration; all changes are transactional.
do $$ begin
 if not exists(select 1 from storage.buckets where id='fxgoldlogic-education' and public=false) then
  raise exception 'Private education bucket required';
 end if;
 if (select count(*) from information_schema.columns where table_schema='public' and table_name='member_profiles' and column_name in ('approved_at','membership_start','membership_expiry') and data_type='timestamp with time zone')<>3
 or (select count(*) from information_schema.columns where table_schema='public' and table_name='member_profiles' and column_name in ('role','status') and data_type='text')<>2
 or exists(select 1 from information_schema.columns where table_schema='public' and table_name='member_profiles' and column_name='premium_access') then
  raise exception 'Unexpected member profile access or date columns. Review schema before applying.';
 end if;
 if to_regprocedure('public.fx_has_member_access()') is null
 or to_regprocedure('public.fx_is_owner()') is null
 or to_regprocedure('public.fx_log_membership()') is null
 or to_regclass('public.membership_audit') is null
 or not exists(select 1 from pg_trigger where tgrelid=to_regclass('public.member_profiles') and tgname='fx_membership_audit_trigger' and not tgisinternal and tgenabled in ('O','A')) then
  raise exception 'Existing member access or membership audit protection missing.';
 end if;
 if not exists (select 1 from public.member_profiles where role='owner' and status='active') then raise exception 'No active owner profile'; end if;
 if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname in ('member_profiles','fx_member_lessons','fx_member_announcements') and c.relrowsecurity)<>3 then
  raise exception 'Expected existing RLS protections are missing';
 end if;
end $$;

create function public.fx_crm_require_owner_v1() returns void
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or coalesce(auth.jwt()->>'aal','') <> 'aal2'
   or not coalesce(public.fx_is_owner(),false)
   or not exists(select 1 from public.member_profiles where id=auth.uid() and role::text='owner' and status::text='active')
 then raise exception 'Verified active owner required' using errcode='42501'; end if;
end $$;
revoke all on function public.fx_crm_require_owner_v1() from public,anon,authenticated;
grant execute on function public.fx_crm_require_owner_v1() to authenticated;

create table public.fx_crm_audit (
 id bigint generated always as identity primary key,
 actor uuid not null,
 action text not null,
 subject_id uuid,
 detail jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
create table public.fx_crm_settings (
 id smallint primary key check(id=1),
 maintenance boolean not null default false,
 maintenance_message text not null default '',
 announcement_id uuid references public.fx_member_announcements(id) on delete set null,
 updated_at timestamptz not null default now()
);
insert into public.fx_crm_settings(id) values(1);
alter table public.fx_crm_audit enable row level security;
alter table public.fx_crm_settings enable row level security;
revoke all on public.fx_crm_audit,public.fx_crm_settings from public,anon,authenticated;
revoke all on sequence public.fx_crm_audit_id_seq from public,anon,authenticated;

create function public.fx_crm_owner_session_v1() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform public.fx_crm_require_owner_v1();
 return jsonb_build_object('id',auth.uid(),'name',(select full_name from public.member_profiles where id=auth.uid()));
end $$;

create function public.fx_crm_list_members_v1(p_query text default '',p_offset integer default 0,p_limit integer default 40)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform public.fx_crm_require_owner_v1();
 if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 100 or length(coalesce(p_query,''))>150 then
 raise exception 'Invalid list parameters' using errcode='22023'; end if;
 return (select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(x) - 'total_count'),'[]'::jsonb),
 'total',coalesce(max(x.total_count),0)) from (
 select m.id,m.full_name,u.email,m.status::text as status,m.membership_start,m.membership_expiry,
 case when m.status::text='active' and (m.membership_expiry is null or m.membership_expiry<=now()) then 'expired' else m.status::text end as effective_status,
 coalesce(m.membership_expiry >= '9999-12-31 00:00:00+00'::timestamptz,false) as lifetime,
 count(*) over() as total_count
 from public.member_profiles m left join auth.users u on u.id=m.id
 where m.role::text='member' and (coalesce(p_query,'')='' or position(lower(p_query) in lower(coalesce(m.full_name,'')))>0 or position(lower(p_query) in lower(coalesce(u.email,'')))>0)
 order by m.full_name nulls last,m.id offset p_offset limit p_limit) x);
end $$;

create function public.fx_crm_change_membership_v1(p_member uuid,p_action text,p_duration text default null)
returns void language plpgsql security definer set search_path='' as $$
declare m public.member_profiles%rowtype; v_start timestamptz; v_expiry timestamptz; base timestamptz;
begin
 perform public.fx_crm_require_owner_v1();
 select * into m from public.member_profiles where id=p_member and role::text='member' for update;
 if not found or p_member=auth.uid() then raise exception 'Member not found' using errcode='22023'; end if;
 if p_action='deactivate' then
  v_expiry:=m.membership_expiry;
  update public.member_profiles set status='deactivated' where id=p_member and role::text='member';
 elsif p_action in ('activate','extend') and p_duration in ('2_weeks','1_month','2_months','lifetime') then
  if not exists(select 1 from auth.users where id=p_member and email_confirmed_at is not null) then raise exception 'Member must verify email first' using errcode='22023'; end if;
  if p_action='extend' and m.status::text='active' and m.membership_expiry>now() then
   if m.membership_expiry >= '9999-12-31 00:00:00+00'::timestamptz then raise exception 'Lifetime membership does not expire' using errcode='22023'; end if;
   base:=m.membership_expiry; v_start:=coalesce(m.membership_start,now());
  else base:=now(); v_start:=now(); end if;
  v_expiry:=case p_duration when '2_weeks' then base+interval '14 days' when '1_month' then base+interval '1 month' when '2_months' then base+interval '2 months' else '9999-12-31 00:00:00+00'::timestamptz end;
  update public.member_profiles set status='active',approved_at=coalesce(m.approved_at,now()),membership_start=v_start,membership_expiry=v_expiry where id=p_member and role::text='member';
 else raise exception 'Invalid membership action or duration' using errcode='22023'; end if;
 insert into public.fx_crm_audit(actor,action,subject_id,detail) values(auth.uid(),'membership.'||p_action,p_member,jsonb_build_object('duration',p_duration,'previous_status',m.status::text,'previous_expiry',m.membership_expiry,'new_expiry',v_expiry));
end $$;

create function public.fx_crm_overview_v1() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform public.fx_crm_require_owner_v1();
 return jsonb_build_object('as_of',now(),'members',(select count(*) from public.member_profiles where role::text='member'),
 'pending',(select count(*) from public.member_profiles where role::text='member' and status::text='pending'),
 'active',(select count(*) from public.member_profiles where role::text='member' and status::text='active' and membership_expiry>now()),
 'expired',(select count(*) from public.member_profiles where role::text='member' and (status::text='expired' or (status::text='active' and (membership_expiry is null or membership_expiry<=now())))),
 'lessons',(select count(*) from public.fx_member_lessons where published),
 'announcements',(select count(*) from public.fx_member_announcements where published and starts_at<=now() and (ends_at is null or ends_at>now())),
 'settings',(select to_jsonb(s) - 'announcement_id' from public.fx_crm_settings s where id=1),
 'audit',(select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at desc),'[]'::jsonb) from (select action,subject_id,created_at,detail from public.fx_crm_audit order by id desc limit 25) a));
end $$;

create function public.fx_crm_save_lesson_v1(p_id uuid,p_title text,p_category text,p_description text,p_transcript text,p_path text,p_seconds integer,p_published boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 perform public.fx_crm_require_owner_v1();
 if p_published and not exists(select 1 from storage.objects where bucket_id='fxgoldlogic-education' and name=p_path) then raise exception 'Upload video before publishing' using errcode='22023'; end if;
 if p_id is null then
 insert into public.fx_member_lessons(title,category,description,transcript,object_path,duration_seconds,published)
 values(p_title,p_category,p_description,coalesce(p_transcript,''),p_path,p_seconds,p_published) returning id into v_id;
 else
 update public.fx_member_lessons set title=p_title,category=p_category,description=p_description,transcript=coalesce(p_transcript,''),duration_seconds=p_seconds,published=p_published where id=p_id and object_path=p_path returning id into v_id;
 if not found then raise exception 'Lesson or original file not found' using errcode='22023'; end if;
 end if;
 insert into public.fx_crm_audit(actor,action,subject_id,detail) values(auth.uid(),'lesson.save',v_id,jsonb_build_object('published',p_published));
 return v_id;
end $$;
create function public.fx_crm_save_announcement_v1(p_id uuid,p_category text,p_title text,p_body text,p_published boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 perform public.fx_crm_require_owner_v1();
 if p_id is not null and exists(select 1 from public.fx_crm_settings where announcement_id=p_id) then raise exception 'Use maintenance control for this notice' using errcode='22023'; end if;
 if p_id is null then
 insert into public.fx_member_announcements(category,title,body,published) values(p_category,p_title,p_body,p_published) returning id into v_id;
 else
 update public.fx_member_announcements set category=p_category,title=p_title,body=p_body,published=p_published where id=p_id returning id into v_id;
 if not found then raise exception 'Announcement not found' using errcode='22023'; end if;
 end if;
 insert into public.fx_crm_audit(actor,action,subject_id,detail) values(auth.uid(),'announcement.save',v_id,jsonb_build_object('published',p_published));
 return v_id;
end $$;
create function public.fx_crm_set_maintenance_v1(p_enabled boolean,p_message text)
returns void language plpgsql security definer set search_path='' as $$
declare old_id uuid; new_id uuid;
begin
 perform public.fx_crm_require_owner_v1();
 if p_enabled is null or (p_enabled and (p_message is null or length(btrim(p_message)) not between 1 and 2000)) then raise exception 'Maintenance message required' using errcode='22023'; end if;
 select announcement_id into old_id from public.fx_crm_settings where id=1 for update;
 if old_id is not null then update public.fx_member_announcements set published=false where id=old_id; end if;
 if p_enabled then
 insert into public.fx_member_announcements(category,title,body,published) values('maintenance','Scheduled maintenance',btrim(p_message),true) returning id into new_id;
 end if;
 update public.fx_crm_settings set maintenance=p_enabled,maintenance_message=case when p_enabled then btrim(p_message) else '' end,announcement_id=new_id,updated_at=now() where id=1;
 insert into public.fx_crm_audit(actor,action,detail) values(auth.uid(),'maintenance.set',jsonb_build_object('enabled',p_enabled));
end $$;

-- Non-owner member app can read only the public operational status, not owner controls.
create function public.fx_crm_member_state_v1() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.member_profiles where id=auth.uid()) then raise exception 'Member profile required' using errcode='42501'; end if;
 return (select jsonb_build_object('maintenance',maintenance,'message',maintenance_message,'updated_at',updated_at) from public.fx_crm_settings where id=1);
end $$;

-- Storage only: add scoped owner upload capability. Day 6 restrictive policies remain.
create policy fx_crm_education_owner_insert on storage.objects for insert to authenticated
with check(bucket_id='fxgoldlogic-education' and name ~ '^lessons/[a-z0-9][a-z0-9_-]{0,120}[.]mp4$' and (select public.fx_is_owner()) and (select auth.jwt()->>'aal')='aal2' and exists(select 1 from public.member_profiles where id=(select auth.uid()) and role::text='owner' and status::text='active'));
-- Disallow direct metadata edits; owner uses the gated RPCs above. No deletes or broad grants added.
do $$ declare signature text; begin
 foreach signature in array array[
 'fx_crm_owner_session_v1()','fx_crm_list_members_v1(text,integer,integer)','fx_crm_change_membership_v1(uuid,text,text)',
 'fx_crm_overview_v1()','fx_crm_save_lesson_v1(uuid,text,text,text,text,text,integer,boolean)',
 'fx_crm_save_announcement_v1(uuid,text,text,text,boolean)','fx_crm_set_maintenance_v1(boolean,text)','fx_crm_member_state_v1()'] loop
 execute format('revoke all on function public.%s from public,anon,authenticated',signature);
 execute format('grant execute on function public.%s to authenticated',signature);
 end loop;
end $$;
-- Keep maintenance as a member-facing notice; no engine switches or changes to existing access rules.

-- FXGOLDLOGIC Owner CRM V0.2: isolated service inventory, manual observations and budget.
-- Apply only AFTER reviewed/staged migration 01. No research/trading mutations.
create table public.fx_crm_services (
 id uuid primary key default gen_random_uuid(),
 service_key text unique not null check(length(service_key) between 1 and 100),
 name text not null check(length(btrim(name)) between 1 and 100),
 category text not null check(length(category) between 1 and 60),
 purpose text not null default '' check(length(purpose)<=500),
 dependency text not null default '' check(length(dependency)<=200),
 website text not null default '' check(website='' or (website ~ '^https://[^[:space:]]+$' and website !~ '[?&#]' and length(website)<=250)),
 dashboard text not null default '' check(dashboard='' or (dashboard ~ '^https://[^[:space:]]+$' and dashboard !~ '[?&#]' and length(dashboard)<=250)),
 status_url text not null default '' check(status_url='' or (status_url ~ '^https://[^[:space:]]+$' and status_url !~ '[?&#]' and length(status_url)<=250)),
 pricing_url text not null default '' check(pricing_url='' or (pricing_url ~ '^https://[^[:space:]]+$' and pricing_url !~ '[?&#]' and length(pricing_url)<=250)),
 deployment text not null default 'unverified' check(deployment in ('configured','unverified','optional','planned','retired')),
 billing_type text not null default 'unknown' check(billing_type in ('unknown','free','trial','paid','usage','shared','internal')),
 plan text not null default '' check(length(plan)<=120),
 currency text not null default 'USD' check(currency in ('USD','MYR','EUR','GBP','SGD','OTHER')),
 monthly_price numeric(12,2) check(monthly_price>=0),
 yearly_price numeric(12,2) check(yearly_price>=0),
 cycle text not null default 'unknown' check(cycle in ('unknown','monthly','yearly','none')),
 trial_start date, trial_end date check(trial_end is null or trial_start is null or trial_end>=trial_start),
 renewal_date date, auto_renew boolean,
 billing_verified date,
 quota text not null default '' check(length(quota)<=500),
 reference_price text not null default '' check(length(reference_price)<=500),
 notes text not null default '' check(length(notes)<=1500),
 manual_status text not null default 'unknown' check(manual_status in ('unknown','online','degraded','offline','maintenance')),
 manual_note text not null default '' check(length(manual_note)<=500),
 manual_checked_at timestamptz,
 maintenance_due date,
 updated_at timestamptz not null default now()
);
alter table public.fx_crm_services enable row level security;
revoke all on public.fx_crm_services from public,anon,authenticated;
-- Seed service identity and PUBLIC pricing references only. Actual billing/deployment must be verified.
insert into public.fx_crm_services(service_key,name,category,purpose,dependency,website,dashboard,status_url,pricing_url,deployment,billing_type,reference_price,quota) values
('member_app','FXGOLDLOGIC Member App','Application','Member access and chart display','Cloudflare Pages, Supabase, TradingView','https://fxgoldlogic.pages.dev','','','','configured','shared','Included in its hosting account; no separate app fee.',''),
('owner_crm','FXGOLDLOGIC Owner CRM','Application','Private owner console','Cloudflare Pages, Supabase','','','','','planned','shared','Separate staging deployment; same hosting provider.',''),
('supabase','Supabase','Database & Auth','Database, sign-in, MFA, private education storage and RPCs','Critical backend','https://supabase.com','https://supabase.com/dashboard','https://status.supabase.com','https://supabase.com/pricing','configured','unknown','Public Free USD 0/month; Pro from USD 25/month (USD 300 annualized). Verified 2026-12-26; extras apply.','Public Free: 500 MB database, 1 GB storage, 50,000 MAU; inactivity pause may apply.'),
('cloudflare','Cloudflare account','Hosting & Workers','Shared account for Pages and Workers; count account charge once','Member app, CRM, capture and Telegram Workers','https://www.cloudflare.com','https://dash.cloudflare.com','https://www.cloudflarestatus.com','https://developers.cloudflare.com/workers/platform/pricing/','configured','unknown','Public Workers Free USD 0; Paid starts at USD 5/month (USD 60 annualized), usage extra. Verified 2026-12-26.','Usage/limits depend on account plan.'),
('pages','Cloudflare Pages','Hosting','Member app hosting, proposed owner CRM hosting','Cloudflare account','https://pages.cloudflare.com','https://dash.cloudflare.com','https://www.cloudflarestatus.com','https://developers.cloudflare.com/pages/','configured','shared','Count shared account costs under Cloudflare account.','Public Pages Free: 500 builds/month; verify own usage.'),
('github','GitHub','Source control','Stores member/CRM source code and deployment integration','Git deployments','https://github.com','https://github.com/settings/billing','https://www.githubstatus.com','https://github.com/pricing','configured','unknown','Public Free USD 0; Team USD 4/user/month (USD 48/user annualized). Verified 2026-12-26.','Free referenced allowance: 2,000 CI/CD minutes/month.'),
('goldapi','GoldAPI.io','Market API','Research-only sampled gold data','Quote capture worker','https://www.goldapi.io','https://www.goldapi.io','','https://www.goldapi.io/api-documentation','configured','unknown','Public Free USD 0; Pro USD 99/month (USD 1,188 annualized). Verified 2026-12-26. Confirm plan/features.','Public Free cap: 150 shared REST/WebSocket-token requests per calendar month; CRM sampler has a separate local cap.'),
('capture','Quote capture worker','Worker','Scheduled research-only GoldAPI samples and heartbeat','Cloudflare account, GoldAPI, Supabase','','https://dash.cloudflare.com','https://www.cloudflarestatus.com','','unverified','shared','Shared Cloudflare account; no duplicate recurring fee.','Existing monitor shows local attempts versus cap.'),
('mt5','MetaTrader 5 collector','Market feed','Paired demo-market BID/ASK and completed research candle observations','Windows terminal, collector, broker feed, Supabase','https://www.metatrader5.com','','','','unverified','unknown','Terminal/hosting and broker terms must be checked against your own setup.','Laptop/terminal must remain operational; market hours affect freshness.'),
('windows','Windows collector host','Local infrastructure','Runs MT5 and local collection process','Power, network and terminal','','','','','unverified','unknown','Local machine power or optional VPS costs are not verified.','Check terminal connectivity and machine uptime.'),
('tradingview','TradingView widget','Chart','Embedded display-only XAU/USD market chart','Member app','https://www.tradingview.com','https://www.tradingview.com','https://status.tradingview.com','https://www.tradingview.com/pricing/','configured','unknown','Public embedded widget is free; personal Basic USD 0 ongoing; paid personal plans are separate. Verified 2026-12-26.','Widget quotes depend on provider and market hours.'),
('telegram','Telegram Bot API','Messaging','Registration and support assistant','Telegram worker','https://telegram.org','https://t.me/BotFather','','https://core.telegram.org/bots','unverified','unknown','Telegram Bot Platform is free for standard use; separate hosting/optional paid features may cost. Verified 2026-12-26.','Webhook and delivery require independent verification.'),
('telegram_worker','Telegram registration worker','Worker','Fixed replies and member registration link; no approval or trades','Cloudflare account, Telegram','','https://dash.cloudflare.com','https://www.cloudflarestatus.com','','unverified','shared','Shared Cloudflare account; no duplicate recurring fee.','Optional AI remains off unless explicitly enabled.'),
('workers_ai','Cloudflare Workers AI','Optional AI','Optional intent routing for FAQ; not trading AI','Cloudflare account, Telegram worker','https://developers.cloudflare.com/workers-ai/','https://dash.cloudflare.com','https://www.cloudflarestatus.com','https://developers.cloudflare.com/workers-ai/platform/pricing/','optional','unknown','Public allowance 10,000 Neurons/day; Workers Paid overage USD 0.011/1,000 Neurons. Verified 2026-12-26; some models need paid billing.','Not enabled by design in the staging package.'),
('research','FXGOLDLOGIC research engine','Internal system','Private research model evaluation; no published signals','MT5/GoldAPI/Supabase','','','','','configured','internal','No separate subscription recorded; shared infrastructure costs are tracked elsewhere.','Model validation and readiness are separate from infrastructure health.');
create function public.fx_crm_list_services_v1() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform public.fx_crm_require_owner_v1();
 return (select coalesce(jsonb_agg(to_jsonb(s) order by s.category,s.name),'[]'::jsonb) from public.fx_crm_services s);
end $$;
-- Only these metadata fields may be written. No monitor controls, secrets, or endpoint credentials.
create function public.fx_crm_save_service_v1(p_id uuid,p_data jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare v public.fx_crm_services%rowtype; existing public.fx_crm_services%rowtype; out_id uuid;
begin
 perform public.fx_crm_require_owner_v1();
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>12000 then raise exception 'Invalid service details'; end if;
 if p_id is not null then
  select * into existing from public.fx_crm_services where id=p_id for update;
  if not found then raise exception 'Service not found'; end if;
 end if;
 v:=jsonb_populate_record(null::public.fx_crm_services,p_data);
 if v.name is null or v.category is null or v.billing_type is null or v.currency is null or v.cycle is null or v.deployment is null or v.manual_status is null then raise exception 'Required details missing'; end if;
 if v.billing_type in ('shared','internal','free') and (coalesce(v.monthly_price,0)>0 or coalesce(v.yearly_price,0)>0) then raise exception 'A shared, internal or free record cannot duplicate a paid charge'; end if;
 if v.manual_status<>'unknown' and length(btrim(coalesce(v.manual_note,'')))=0 then raise exception 'Give the source or reason for this manual health observation'; end if;
 if p_id is null then
  insert into public.fx_crm_services(service_key,name,category) values('custom-'||gen_random_uuid()::text,v.name,v.category) returning id into out_id;
 else out_id:=p_id; end if;
 update public.fx_crm_services set
 name=v.name,category=v.category,purpose=coalesce(v.purpose,''),dependency=coalesce(v.dependency,''),website=coalesce(v.website,''),dashboard=coalesce(v.dashboard,''),status_url=coalesce(v.status_url,''),pricing_url=coalesce(v.pricing_url,''),
 deployment=v.deployment,billing_type=v.billing_type,plan=coalesce(v.plan,''),currency=v.currency,monthly_price=v.monthly_price,yearly_price=v.yearly_price,cycle=v.cycle,trial_start=v.trial_start,trial_end=v.trial_end,renewal_date=v.renewal_date,auto_renew=v.auto_renew,billing_verified=v.billing_verified,
 quota=coalesce(v.quota,''),reference_price=coalesce(v.reference_price,''),notes=coalesce(v.notes,''),manual_status=v.manual_status,manual_note=coalesce(v.manual_note,''),
 manual_checked_at=case when v.manual_status='unknown' then null when p_id is null or v.manual_status is distinct from existing.manual_status or v.manual_note is distinct from existing.manual_note or p_data->>'record_health'='true' then now() else existing.manual_checked_at end,
 maintenance_due=v.maintenance_due,updated_at=now() where id=out_id;
 insert into public.fx_crm_audit(actor,action,subject_id,detail) values(auth.uid(),'service.save',out_id,jsonb_build_object('billing_type',v.billing_type,'deployment',v.deployment,'manual_status',v.manual_status));
 return out_id;
end $$;
revoke all on function public.fx_crm_list_services_v1(),public.fx_crm_save_service_v1(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.fx_crm_list_services_v1(),public.fx_crm_save_service_v1(uuid,jsonb) to authenticated;

DO $privilege$
BEGIN
 if (select count(*) from public.fx_crm_services)<>15
 or (select count(*) from pg_class c join pg_namespace n on c.relnamespace=n.oid where n.nspname='public' and c.relname in ('fx_crm_audit','fx_crm_settings','fx_crm_services') and c.relrowsecurity)<>3
 or has_function_privilege('anon','public.fx_crm_list_services_v1()','EXECUTE')
 or has_table_privilege('authenticated','public.fx_crm_services','SELECT')
 or has_table_privilege('anon','public.fx_crm_services','SELECT')
 then raise exception 'Initial registry, RLS or grant verification failed'; end if;
END $privilege$;
SAVEPOINT fxcrm_action_tests;

DO $claims$
DECLARE v_uid text:=current_setting('fxcrm.stage_owner_id'); v_jwt text;
BEGIN
 v_jwt:=jsonb_build_object('sub',v_uid,'role','authenticated','aal','aal1')::text;
 perform set_config('request.jwt.claims',v_jwt,true);
 perform set_config('request.jwt.claim',v_jwt,true);
 perform set_config('request.jwt.claim.sub',v_uid,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
END $claims$;
SET LOCAL ROLE authenticated;

DO $denial$
BEGIN
 BEGIN
  perform public.fx_crm_list_services_v1();
  raise exception 'AAL1 owner was incorrectly granted CRM access';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $denial$;
RESET ROLE;

DO $claims$
DECLARE v_uid text:=current_setting('fxcrm.stage_member_id'); v_jwt text;
BEGIN
 v_jwt:=jsonb_build_object('sub',v_uid,'role','authenticated','aal','aal2')::text;
 perform set_config('request.jwt.claims',v_jwt,true);
 perform set_config('request.jwt.claim',v_jwt,true);
 perform set_config('request.jwt.claim.sub',v_uid,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
END $claims$;
SET LOCAL ROLE authenticated;

DO $denial$
BEGIN
 BEGIN
  perform public.fx_crm_list_services_v1();
  raise exception 'Member was incorrectly granted CRM access';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  perform public.fx_crm_save_service_v1(null,'{}');
  raise exception 'Member was incorrectly granted CRM edit access';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $denial$;
RESET ROLE;
-- Only inside staging test savepoint. Ensure the restored test member meets
-- confirmation requirement even if the original account is unverified.
UPDATE auth.users SET email_confirmed_at=coalesce(email_confirmed_at,now())
WHERE id=current_setting('fxcrm.stage_member_id')::uuid;

DO $claims$
DECLARE v_uid text:=current_setting('fxcrm.stage_owner_id'); v_jwt text;
BEGIN
 v_jwt:=jsonb_build_object('sub',v_uid,'role','authenticated','aal','aal2')::text;
 perform set_config('request.jwt.claims',v_jwt,true);
 perform set_config('request.jwt.claim',v_jwt,true);
 perform set_config('request.jwt.claim.sub',v_uid,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
END $claims$;
SET LOCAL ROLE authenticated;

DO $owner_test$
DECLARE v_services jsonb; v_service jsonb; v_id uuid; v_member uuid:=current_setting('fxcrm.stage_member_id')::uuid;
BEGIN
 if (public.fx_crm_owner_session_v1()->>'id') is distinct from current_setting('fxcrm.stage_owner_id') then raise exception 'Verified owner session failed'; end if;
 v_services:=public.fx_crm_list_services_v1();
 if jsonb_array_length(v_services)<>15 then raise exception 'Verified owner service list failed'; end if;
 if (public.fx_crm_overview_v1()->>'members')::integer<1 then raise exception 'Owner overview failed'; end if;
 select value into v_service from jsonb_array_elements(v_services) where value->>'service_key'='supabase';
 v_id:=(v_service->>'id')::uuid;
 if v_id is null then raise exception 'Supabase seed missing'; end if;
 perform public.fx_crm_save_service_v1(v_id,v_service||jsonb_build_object('billing_type','paid','plan','STAGING TEST','currency','MYR','cycle','monthly','monthly_price',12.34,'yearly_price',148.08,'manual_status','maintenance','manual_note','Temporary staging check','record_health',true));
 if not exists(select 1 from jsonb_array_elements(public.fx_crm_list_services_v1()) x where x->>'id'=v_id::text and x->>'plan'='STAGING TEST' and (x->>'monthly_price')::numeric=12.34 and x->>'manual_status'='maintenance') then raise exception 'Owner service save failed'; end if;
 perform public.fx_crm_change_membership_v1(v_member,'activate','2_weeks');
END $owner_test$;
RESET ROLE;
DO $audit_check$
BEGIN
 if not exists(select 1 from public.member_profiles where id=current_setting('fxcrm.stage_member_id')::uuid and role='member' and status='active' and membership_expiry>now())
 or (select count(*) from public.membership_audit)<=current_setting('fxcrm.stage_audit_count')::bigint
 or (select count(*) from public.fx_crm_audit where action in ('membership.activate','service.save'))<>2
 then raise exception 'Membership or audit test failed'; end if;
END $audit_check$;

DO $claims$
DECLARE v_uid text:=current_setting('fxcrm.stage_member_id'); v_jwt text;
BEGIN
 v_jwt:=jsonb_build_object('sub',v_uid,'role','authenticated','aal','aal1')::text;
 perform set_config('request.jwt.claims',v_jwt,true);
 perform set_config('request.jwt.claim',v_jwt,true);
 perform set_config('request.jwt.claim.sub',v_uid,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
END $claims$;
SET LOCAL ROLE authenticated;

DO $member_access$
BEGIN
 if not coalesce(public.fx_has_member_access(),false) then raise exception 'Existing member access function rejected activated member'; end if;
END $member_access$;
RESET ROLE;
ROLLBACK TO SAVEPOINT fxcrm_action_tests;
RELEASE SAVEPOINT fxcrm_action_tests;
DO $after$
BEGIN
 if (select count(*) from public.fx_crm_services)<>15
 or exists(select 1 from public.fx_crm_services where monthly_price is not null or yearly_price is not null or manual_status<>'unknown')
 or (select count(*) from public.fx_crm_audit)<>0
 or (select count(*) from public.membership_audit)<>current_setting('fxcrm.stage_audit_count')::bigint
 or (select md5(coalesce(string_agg(to_jsonb(m)::text,'' order by m.id),'')) from public.member_profiles m) is distinct from current_setting('fxcrm.stage_profile_hash')
 or (select count(*) from public.fx_research_runs)<>current_setting('fxcrm.stage_research_count')::bigint
 or md5(pg_get_functiondef('public.fx_has_member_access()'::regprocedure)) is distinct from current_setting('fxcrm.stage_access_hash')
 or md5(pg_get_functiondef('public.fx_log_membership()'::regprocedure)) is distinct from current_setting('fxcrm.stage_trigger_hash')
 or exists(select 1 from public.fx_ai_models where approved=true)
 or not exists(select 1 from public.fx_engine_state where id=1 and live_publishing_enabled=false)
 then raise exception 'Final rollback or research boundary check failed'; end if;
END $after$;
COMMIT;
SELECT jsonb_build_object(
 'staging_install','passed',
 'service_records',(select count(*) from public.fx_crm_services),
 'owner_mfa_test','passed',
 'member_denied','passed',
 'service_save_test','passed_rolled_back',
 'membership_and_audit_test','passed_rolled_back',
 'research_runs',(select count(*) from public.fx_research_runs),
 'approved_models',(select count(*) from public.fx_ai_models where approved=true),
 'live_publishing_enabled',(select live_publishing_enabled from public.fx_engine_state where id=1),
 'member_profiles',(select count(*) from public.member_profiles),
 'crm_audit_empty',(select count(*)=0 from public.fx_crm_audit)
) as fxcrm_staging_result;
