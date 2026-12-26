-- Read-only, use only after the CRM production migration was applied.
SELECT jsonb_build_object(
  'crm_installed',to_regclass('public.fx_crm_services') is not null,
  'service_records',(select count(*) from public.fx_crm_services),
  'active_owners',(select count(*) from public.member_profiles where role='owner' and status='active'),
  'member_profiles',(select count(*) from public.member_profiles),
  'research_runs',(select count(*) from public.fx_research_runs),
  'approved_models',(select count(*) from public.fx_ai_models where approved is true),
  'live_publishing_enabled',(select live_publishing_enabled from public.fx_engine_state where id=1),
  'maintenance_enabled',(select maintenance from public.fx_crm_settings where id=1)
) as crm_release_verification;
