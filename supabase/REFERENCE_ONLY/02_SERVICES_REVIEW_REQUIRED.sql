-- FXGOLDLOGIC Owner CRM V0.2: isolated service inventory, manual observations and budget.
-- Apply only AFTER reviewed/staged migration 01. No research/trading mutations.
begin;
do $$ begin
  raise exception 'Review gate: verify migration 01 and staging owner access before applying services migration.';
end $$;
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
commit;
