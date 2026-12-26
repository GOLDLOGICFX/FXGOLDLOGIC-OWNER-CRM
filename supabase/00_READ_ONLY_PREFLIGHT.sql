-- FXGOLDLOGIC — BY DHRUVORA | DAY 8 OWNER CRM
-- Read-only. Run this entire query in the existing Supabase SQL Editor.
-- Copy the single preflight JSON result to the chat (do not share keys or passwords).
select jsonb_build_object(
 'columns',(select coalesce(jsonb_agg(to_jsonb(c) order by c.table_name,c.ordinal_position),'[]'::jsonb) from
 (select table_name,column_name,data_type,udt_name,is_nullable,column_default,ordinal_position
 from information_schema.columns where table_schema='public' and table_name in
 ('member_profiles','fx_member_lessons','fx_member_announcements','fx_member_help_requests')) c),
 'constraints',(select coalesce(jsonb_agg(to_jsonb(c)),'[]'::jsonb) from
 (select conrelid::regclass::text as table_name,conname,pg_get_constraintdef(oid) as definition from pg_constraint
 where conrelid in (to_regclass('public.member_profiles'),to_regclass('public.fx_member_lessons'),to_regclass('public.fx_member_announcements'))) c),
 'profile_enums',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from
 (select t.typname,e.enumlabel from pg_type t join pg_enum e on e.enumtypid=t.oid
 where t.oid in (select atttypid from pg_attribute where attrelid=to_regclass('public.member_profiles') and attnum>0)) x),
 'profile_triggers',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from
 (select tgname,pg_get_triggerdef(oid) as definition from pg_trigger where tgrelid=to_regclass('public.member_profiles') and not tgisinternal) x),
 'access_functions',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from
 (select p.proname,pg_get_function_identity_arguments(p.oid) as args,pg_get_functiondef(p.oid) as definition
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('fx_is_owner','fx_has_member_access')) x),
 'rls',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from
 (select c.relname,c.relrowsecurity,c.relforcerowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relname in ('member_profiles','fx_member_lessons','fx_member_announcements','fx_member_help_requests')) x),
 'policies',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from
 (select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check from pg_policies where
 (schemaname='public' and tablename in ('member_profiles','fx_member_lessons','fx_member_announcements','fx_member_help_requests'))
 or (schemaname='storage' and tablename='objects' and policyname like 'fx_education%')) x),
 'education_bucket',(select to_jsonb(b) from (select id,public,file_size_limit,allowed_mime_types from storage.buckets where id='fxgoldlogic-education') b),
 'crm_monitor_functions',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from
 (select p.proname,pg_get_function_identity_arguments(p.oid) as args from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and (p.proname in ('fx_owner_capture_status_v1','fx_owner_mt5_research_status_v1') or p.proname like 'fx_crm_%')) x),
 'research_baseline',(select jsonb_build_object('saved_runs',count(*),'approved_runs',count(*) filter(where approved is true)) from public.fx_research_runs),
 'approved_models',(select count(*) from public.fx_ai_models where approved is true),
 'live_publishing_enabled',(select live_publishing_enabled from public.fx_engine_state where id=1)
) as day8_owner_crm_preflight;
