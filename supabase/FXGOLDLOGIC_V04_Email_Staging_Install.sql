-- LOCAL STAGING ONLY: network isolated Docker container.
\set ON_ERROR_STOP on
\if :{?FXCRM_LOCAL_STAGING}
\else
\echo 'STOP: required local staging flag missing'
\quit
\endif
-- FXGOLDLOGIC V0.4 additive installation. Run in restored local staging first.
-- No external requests, cron, billing changes or live publishing changes.
begin;
set local lock_timeout='3s';
do $$
begin
 if to_regclass('public.fx_crm_services') is null or to_regclass('public.fx_crm_settings') is null or
 to_regprocedure('public.fx_crm_require_owner_v1()') is null or
 to_regprocedure('public.fx_crm_change_membership_v1(uuid,text,text)') is null or
 not exists(select 1 from pg_trigger where tgrelid='public.member_profiles'::regclass and tgname='fx_membership_audit_trigger' and tgenabled in ('O','A')) then
 raise exception 'Install and verify CRM V0.3 first'; end if;
 if to_regclass('public.fx_email_settings') is not null then raise exception 'Email module already installed; do not repeat'; end if;
 if not exists(select 1 from public.fx_engine_state where id=1 and live_publishing_enabled=false) then raise exception 'Research-only boundary not verified'; end if;
 perform set_config('fxemail.profile_hash',(select md5(coalesce(string_agg(to_jsonb(m)::text,'' order by m.id),'')) from public.member_profiles m),true);
 perform set_config('fxemail.research_count',(select count(*)::text from public.fx_research_runs),true);
 perform set_config('fxemail.audit_count',(select count(*)::text from public.membership_audit),true);
 perform set_config('fxemail.access_hash',md5(pg_get_functiondef('public.fx_has_member_access()'::regprocedure)),true);
 perform set_config('fxemail.trigger_hash',md5(pg_get_functiondef('public.fx_log_membership()'::regprocedure)),true);
end $$;
create table public.fx_email_settings (
 id smallint primary key check(id=1), enabled boolean not null default false,
 enabled_since timestamptz, worker_at timestamptz, worker_state text not null default 'unconfigured' check(worker_state in ('unconfigured','ready','attention')),
 webhook_at timestamptz, worker_note text not null default '', updated_at timestamptz not null default now()
);
insert into public.fx_email_settings(id) values(1);
create table public.fx_email_jobs (
 id uuid primary key default gen_random_uuid(), member_id uuid not null references public.member_profiles(id) on delete cascade,
 kind text not null check(kind in ('approved','rejected','renewed','expiring','expired','maintenance')),
 dedupe text not null unique, expiry timestamptz, announcement_id uuid, maintenance_message text,
 status text not null default 'queued' check(status in ('queued','sending','accepted','failed','cancelled')),
 attempts int not null default 0, first_attempt timestamptz, next_attempt timestamptz not null default now(),
 lease uuid, lease_until timestamptz, provider_id text unique, recipient_mask text,
 error_code text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index fx_email_jobs_queue on public.fx_email_jobs(status,next_attempt,created_at);
create index fx_email_jobs_first_attempt on public.fx_email_jobs(first_attempt);
create table public.fx_email_receipts (
 provider_id text primary key, kind text not null, recipient_mask text not null,
 status text not null check(status in ('accepted','sent','delivered','delayed','bounced','failed','complained','suppressed')),
 event_at timestamptz not null, created_at timestamptz not null default now()
);
alter table public.fx_email_settings enable row level security;
alter table public.fx_email_jobs enable row level security;
alter table public.fx_email_receipts enable row level security;
revoke all on public.fx_email_settings,public.fx_email_jobs,public.fx_email_receipts from public,anon,authenticated,service_role;
-- No API key, email body, Auth token, reset URL or raw provider error is stored here.
create function public.fx_email_mask(p_email text) returns text language sql immutable set search_path='' as $$
 select case when position('@' in coalesce(p_email,''))>1 then left(split_part(p_email,'@',1),1)||'***@'||split_part(p_email,'@',2) else 'hidden' end
$$;
create function public.fx_email_member_change() returns trigger language plpgsql security definer set search_path='' as $$
declare k text;
begin
 if new.role::text<>'member' or old.role::text<>'member' or not exists(select 1 from public.fx_email_settings where enabled) then return new; end if;
 if not exists(select 1 from auth.users u where u.id=new.id and u.email_confirmed_at is not null and u.email is not null) then return new; end if;
 if new.status::text='rejected' and old.status::text='pending' then k:='rejected';
 elsif new.status::text='active' and new.membership_expiry>now() and (old.status is distinct from new.status or old.membership_expiry is distinct from new.membership_expiry) then
  if old.status::text in ('active','expired') then k:='renewed'; else k:='approved'; end if;
 end if;
 if k is not null then
 insert into public.fx_email_jobs(member_id,kind,dedupe,expiry) values(new.id,k,k||':'||new.id::text||':'||gen_random_uuid()::text,new.membership_expiry);
 end if;
 return new;
end $$;
create trigger fx_email_membership_trigger after update of status,membership_expiry on public.member_profiles for each row execute function public.fx_email_member_change();
create function public.fx_email_maintenance_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.maintenance and new.announcement_id is not null and old.announcement_id is distinct from new.announcement_id and exists(select 1 from public.fx_email_settings where enabled) then
 insert into public.fx_email_jobs(member_id,kind,dedupe,announcement_id,maintenance_message)
 select m.id,'maintenance','maintenance:'||new.announcement_id::text||':'||m.id::text,new.announcement_id,new.maintenance_message
 from public.member_profiles m join auth.users u on u.id=m.id
 where m.role::text='member' and m.status::text not in ('rejected','deactivated','suspended') and u.email_confirmed_at is not null and u.email is not null
 on conflict(dedupe) do nothing;
 end if;
 return new;
end $$;
create trigger fx_email_maintenance_trigger after update on public.fx_crm_settings for each row execute function public.fx_email_maintenance_change();
-- Explicit rejection is separate from deactivation; only pending applicants can be rejected.
create function public.fx_crm_reject_member_v1(p_member uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 perform public.fx_crm_require_owner_v1();
 update public.member_profiles set status='rejected' where id=p_member and role::text='member' and status::text='pending';
 if not found then raise exception 'Only pending member applications can be rejected' using errcode='22023'; end if;
 insert into public.fx_crm_audit(actor,action,subject_id,detail) values(auth.uid(),'membership.reject',p_member,'{}');
end $$;
create function public.fx_email_owner_status_v1() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform public.fx_crm_require_owner_v1();
 return jsonb_build_object('settings',(select to_jsonb(s) from public.fx_email_settings s where id=1),
 'auth_test_delivered',exists(select 1 from public.fx_email_receipts where kind in ('registration','password_reset') and status='delivered'),
 'queued',(select count(*) from public.fx_email_jobs where status in ('queued','sending')),
 'accepted_today',(select count(*) from public.fx_email_receipts where created_at >= (date_trunc('day',now() at time zone 'UTC') at time zone 'UTC') and status in ('accepted','sent','delivered','delayed')),
 'delivered',(select count(*) from public.fx_email_receipts where status='delivered'),
 'attention',(select count(*) from public.fx_email_jobs where status='failed')+(select count(*) from public.fx_email_receipts where status in ('bounced','failed','complained','suppressed')),
 'items',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from
 (select j.id::text as id,j.kind,coalesce(j.recipient_mask,'Pending lookup') as recipient,coalesce(r.status,j.status) as status,j.created_at,coalesce(r.event_at,j.updated_at) as updated_at,j.attempts,j.error_code
 from public.fx_email_jobs j left join public.fx_email_receipts r on j.provider_id=r.provider_id
 union all select r.provider_id,r.kind,r.recipient_mask,r.status,r.created_at,r.event_at,0,null::text from public.fx_email_receipts r where not exists(select 1 from public.fx_email_jobs j where j.provider_id=r.provider_id)
 order by created_at desc limit 100) x));
end $$;
create function public.fx_email_owner_enable_v1(p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
declare s public.fx_email_settings%rowtype;
begin
 perform public.fx_crm_require_owner_v1();
 select * into s from public.fx_email_settings where id=1 for update;
 if p_enabled is null then raise exception 'Invalid setting'; end if;
 if p_enabled and (s.worker_state<>'ready' or s.worker_at is null or s.worker_at<now()-interval '20 minutes') then raise exception 'Configure and check the scheduled worker first'; end if;
 if p_enabled and not exists(select 1 from public.fx_email_receipts where kind in ('registration','password_reset') and status='delivered') then raise exception 'Confirm a signed Auth test delivery first'; end if;
 update public.fx_email_settings set enabled=p_enabled,enabled_since=case when p_enabled and not s.enabled then now() else enabled_since end,updated_at=now() where id=1;
 if not p_enabled then update public.fx_email_jobs set status='cancelled',error_code='paused',updated_at=now() where status='queued'; end if;
 insert into public.fx_crm_audit(actor,action,detail) values(auth.uid(),'email.enabled',jsonb_build_object('enabled',p_enabled));
end $$;
-- Service role only: readiness is a worker/config heartbeat, never an assertion of successful delivery.
create function public.fx_email_worker_health_v1(p_state text,p_note text) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_state not in ('unconfigured','ready','attention') then raise exception 'Invalid state'; end if;
 update public.fx_email_settings set worker_at=now(),worker_state=p_state,worker_note=left(coalesce(p_note,''),150) where id=1;
end $$;
-- At most ten claims per call, sixty distinct first attempts per UTC day, independent of provider allowance.
create function public.fx_email_claim_v1() returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.fx_email_settings%rowtype; allowance int; result jsonb;
begin
 select * into s from public.fx_email_settings where id=1 for update;
 if not s.enabled then return '[]'::jsonb; end if;
 update public.fx_email_jobs set status='cancelled',error_code='previous_enablement',updated_at=now()
 where status in ('queued','sending') and (status='queued' or lease_until<=now()) and created_at<s.enabled_since;
 -- Expiry jobs only for this forward-looking enablement period. Never send a backlog of historical expirations.
 insert into public.fx_email_jobs(member_id,kind,dedupe,expiry)
 select m.id,case when m.membership_expiry<=now() then 'expired' else 'expiring' end,
 (case when m.membership_expiry<=now() then 'expired' else 'expiring' end)||':'||m.id::text||':'||extract(epoch from m.membership_expiry)::text,m.membership_expiry
 from public.member_profiles m join auth.users u on u.id=m.id
 where m.role::text='member' and m.status::text in ('active','expired') and u.email_confirmed_at is not null and u.email is not null
 and m.membership_expiry>=s.enabled_since and m.membership_expiry>now()-interval '7 days'
 and m.membership_expiry<=now()+interval '7 days' and m.membership_expiry<'9999-12-31 00:00:00+00'::timestamptz
 and (m.membership_expiry<=now() or m.status::text='active')
 on conflict(dedupe) do nothing;
 -- Recheck eligibility and term before claiming. Expired leases are retryable only inside the provider idempotency period.
 update public.fx_email_jobs j set status='cancelled',error_code='no_longer_applicable',updated_at=now()
 where j.status in ('queued','sending') and (j.status='queued' or j.lease_until<=now()) and not exists (
 select 1 from public.member_profiles m join auth.users u on u.id=m.id
 where m.id=j.member_id and m.role::text='member' and u.email_confirmed_at is not null and u.email is not null
 and ((j.kind='rejected' and m.status::text='rejected') or
 (j.kind in ('approved','renewed','expiring') and m.status::text='active' and m.membership_expiry is not distinct from j.expiry and m.membership_expiry>now()) or
 (j.kind='expired' and m.status::text in ('active','expired') and m.membership_expiry is not distinct from j.expiry and m.membership_expiry<=now()) or
 (j.kind='maintenance' and m.status::text not in ('rejected','suspended','deactivated') and exists(select 1 from public.fx_crm_settings c where c.maintenance and c.announcement_id=j.announcement_id))));
 update public.fx_email_jobs set status='failed',error_code='retry_window_ended',updated_at=now()
 where status in ('queued','sending') and (status='queued' or lease_until<=now()) and (attempts>=4 or first_attempt<now()-interval '20 hours' or created_at<now()-interval '7 days');
 select greatest(0,60-count(*))::int into allowance from public.fx_email_jobs where first_attempt>=(date_trunc('day',now() at time zone 'UTC') at time zone 'UTC');
 with selected as (
 select j.id from public.fx_email_jobs j where (j.status='queued' or (j.status='sending' and j.lease_until<=now())) and j.next_attempt<=now()
 and (j.first_attempt is not null or allowance>0)
 order by (j.first_attempt is null),j.created_at
 limit least(10,allowance) for update skip locked
 ), claimed as (
 update public.fx_email_jobs j set status='sending',attempts=j.attempts+1,first_attempt=coalesce(j.first_attempt,now()),lease=gen_random_uuid(),lease_until=now()+interval '5 minutes',
 recipient_mask=public.fx_email_mask(u.email),updated_at=now()
 from selected c,auth.users u where j.id=c.id and u.id=j.member_id
 returning j.id,j.kind,j.expiry,j.maintenance_message,j.lease,j.attempts,u.email
 ) select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
 return result;
end $$;
create function public.fx_email_finish_v1(p_id uuid,p_lease uuid,p_provider text,p_outcome text,p_error text default null) returns void language plpgsql security definer set search_path='' as $$
declare j public.fx_email_jobs%rowtype;
begin
 select * into j from public.fx_email_jobs where id=p_id and lease=p_lease and status='sending' for update;
 if not found then raise exception 'Invalid or expired job claim'; end if;
 if p_outcome='accepted' and p_provider is not null and length(p_provider) between 1 and 100 then
 update public.fx_email_jobs set status='accepted',provider_id=p_provider,error_code=null,updated_at=now() where id=p_id;
 insert into public.fx_email_receipts(provider_id,kind,recipient_mask,status,event_at) values(p_provider,j.kind,coalesce(j.recipient_mask,'hidden'),'accepted',now()) on conflict(provider_id) do nothing;
 elsif p_outcome in ('retry','failed') then
 update public.fx_email_jobs set status=case when p_outcome='retry' and not exists(select 1 from public.fx_email_settings where enabled) then 'cancelled' when p_outcome='retry' and j.attempts<4 then 'queued' else 'failed' end,next_attempt=now()+make_interval(mins=>5*j.attempts),error_code=left(coalesce(p_error,'provider_error'),80),updated_at=now() where id=p_id;
 else raise exception 'Invalid outcome'; end if;
end $$;
-- Only the signed webhook function calls this; timestamps prevent older delivery events from overwriting newer ones.
create function public.fx_email_receipt_v1(p_provider text,p_kind text,p_recipient text,p_status text,p_at timestamptz) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_kind not in ('registration','password_reset','approved','rejected','renewed','expiring','expired','maintenance') or p_status not in ('sent','delivered','delayed','bounced','failed','complained','suppressed') or length(p_provider) not between 1 and 100 or p_at is null then raise exception 'Invalid delivery receipt'; end if;
 insert into public.fx_email_receipts(provider_id,kind,recipient_mask,status,event_at) values(p_provider,p_kind,public.fx_email_mask(p_recipient),p_status,p_at)
 on conflict(provider_id) do update set status=excluded.status,event_at=excluded.event_at
 where public.fx_email_receipts.status='accepted' or (public.fx_email_receipts.event_at<=excluded.event_at and not (public.fx_email_receipts.status in ('delivered','bounced','failed','complained','suppressed') and excluded.status in ('sent','delayed')));
 update public.fx_email_settings set webhook_at=now() where id=1;
end $$;
do $$
declare sig text;
begin
 foreach sig in array array['fx_email_mask(text)','fx_email_member_change()','fx_email_maintenance_change()','fx_crm_reject_member_v1(uuid)','fx_email_owner_status_v1()','fx_email_owner_enable_v1(boolean)','fx_email_worker_health_v1(text,text)','fx_email_claim_v1()','fx_email_finish_v1(uuid,uuid,text,text,text)','fx_email_receipt_v1(text,text,text,text,timestamptz)'] loop
 execute format('revoke all on function public.%s from public,anon,authenticated,service_role',sig);
 end loop;
end $$;
grant execute on function public.fx_crm_reject_member_v1(uuid),public.fx_email_owner_status_v1(),public.fx_email_owner_enable_v1(boolean) to authenticated;
grant execute on function public.fx_email_worker_health_v1(text,text),public.fx_email_claim_v1(),public.fx_email_finish_v1(uuid,uuid,text,text,text),public.fx_email_receipt_v1(text,text,text,text,timestamptz) to service_role;
insert into public.fx_crm_services(service_key,name,category,purpose,dependency,website,dashboard,status_url,pricing_url,deployment,billing_type,reference_price,quota,notes)
 values('resend_email','Resend','Email delivery','Registration, password reset and member service notifications','Supabase Auth SMTP, Edge Functions, scheduled worker','https://resend.com','https://resend.com/overview','https://status.resend.com','https://resend.com/pricing','planned','unknown','Public Free USD 0/month (free-forever); Pro USD 20/month (USD 240 annualized). Reference 2026-12-26; verify current plan and extras.','Free reference: 3,000 emails/month, 100/day. All account usage may share quota.','Actual plan, sender domain, billing and transport not verified. Review Email notifications for worker/webhook health.') on conflict(service_key) do nothing;
-- Test actions are rolled back; no worker or HTTP calls.
savepoint fxemail_tests;
do $stage$
declare own uuid; mem uuid;
begin
 if current_user<>'supabase_admin' then raise exception 'Use isolated staging supabase_admin'; end if;
 select id into own from public.member_profiles where role='owner' and status='active' order by id limit 1;
 select id into mem from public.member_profiles where role='member' order by id limit 1;
 if own is null or mem is null then raise exception 'A restored owner and test member are required'; end if;
 perform set_config('fxemail.owner',own::text,true);
 perform set_config('fxemail.member',mem::text,true);
 update auth.users set email_confirmed_at=coalesce(email_confirmed_at,now()) where id=mem;
 update public.member_profiles set status='pending' where id=mem;
end $stage$;
select set_config('request.jwt.claim.sub',current_setting('fxemail.member'),true) as stage_claim \gset
select set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('fxemail.member'),'role','authenticated','aal','aal2')::text,true) as stage_claim \gset
set local role authenticated;
do $denied$
begin
 begin perform public.fx_email_owner_status_v1(); raise exception 'Member unexpectedly allowed'; exception when insufficient_privilege then null; end;
 begin perform public.fx_email_claim_v1(); raise exception 'Member claim unexpectedly allowed'; exception when insufficient_privilege then null; end;
end $denied$;
reset role;
update public.fx_email_settings set worker_state='ready',worker_at=now() where id=1;
insert into public.fx_email_receipts(provider_id,kind,recipient_mask,status,event_at) values('staging-fixture','registration','t***@example.invalid','delivered',now());
select set_config('request.jwt.claim.sub',current_setting('fxemail.owner'),true) as stage_claim \gset
select set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('fxemail.owner'),'role','authenticated','aal','aal2')::text,true) as stage_claim \gset
set local role authenticated;
do $owner_test$
begin
 perform public.fx_email_owner_enable_v1(true);
 perform public.fx_crm_change_membership_v1(current_setting('fxemail.member')::uuid,'activate','2_weeks');
 if (public.fx_email_owner_status_v1()->>'queued')::int<>1 then raise exception 'Expected one test approval job'; end if;
 perform public.fx_email_owner_enable_v1(false);
 if (public.fx_email_owner_status_v1()->>'queued')::int<>0 then raise exception 'Pause did not cancel queued job'; end if;
end $owner_test$;
reset role;
rollback to savepoint fxemail_tests;
release savepoint fxemail_tests;
do $after$
begin
 if (select md5(coalesce(string_agg(to_jsonb(m)::text,'' order by m.id),'')) from public.member_profiles m) is distinct from current_setting('fxemail.profile_hash')
 or (select count(*) from public.fx_research_runs)<>current_setting('fxemail.research_count')::bigint
 or (select count(*) from public.membership_audit)<>current_setting('fxemail.audit_count')::bigint
 or md5(pg_get_functiondef('public.fx_has_member_access()'::regprocedure)) is distinct from current_setting('fxemail.access_hash')
 or md5(pg_get_functiondef('public.fx_log_membership()'::regprocedure)) is distinct from current_setting('fxemail.trigger_hash')
 or exists(select 1 from public.fx_email_settings where enabled)
 or exists(select 1 from public.fx_email_jobs)
 or exists(select 1 from public.fx_email_receipts)
 or not exists(select 1 from public.fx_engine_state where id=1 and live_publishing_enabled=false)
 then raise exception 'Preservation or disabled-send safety check failed; installation rolled back'; end if;
end $after$;
commit;
select jsonb_build_object('email_staging','passed_rolled_back','email_module','installed_disabled','service_records',(select count(*) from public.fx_crm_services),'queued',(select count(*) from public.fx_email_jobs),'live_publishing_enabled',(select live_publishing_enabled from public.fx_engine_state limit 1)) as fxgoldlogic_email_install;
