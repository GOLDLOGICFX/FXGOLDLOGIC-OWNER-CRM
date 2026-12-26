-- FXGOLDLOGIC BY DHRUVORA • OWNER CRM V0.2 SCHEMA-ADAPTED • REVIEW REQUIRED
-- DO NOT RUN UNTIL 00_READ_ONLY_PREFLIGHT HAS BEEN REVIEWED AND SUPABASE BACKUP/STAGING CONFIRMED.
-- No research, paper-signal, AI model, capture-worker or engine-state mutations.
-- Matched to the 26 December 2026 preflight: status and membership_expiry control member access.
-- No additional membership entitlement field, existing function replacement or audit trigger changes.
begin;
do $$ begin
  raise exception 'Review gate: verify the actual schema and access-function output first. Remove only this block after explicit review.';
end $$;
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
commit;
-- Keep maintenance as a member-facing notice; no engine switches or changes to existing access rules.
