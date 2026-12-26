-- Run ONLY after the worker is deployed and its unique shared secret exists in Supabase Vault.
-- Review scheduling separately. This does not enable email sending.
-- A narrow worker-only secret is used, NOT the service role key.
do $$
begin
 if to_regclass('public.fx_email_settings') is null then raise exception 'Install email module first'; end if;
 if not exists(select 1 from pg_extension where extname='pg_cron') or not exists(select 1 from pg_extension where extname='pg_net') or to_regclass('vault.decrypted_secrets') is null then raise exception 'Enable Cron, pg_net and Vault first after review'; end if;
end $$;
do $$
begin
 if (select count(*) from vault.decrypted_secrets where name='fx_email_worker_secret' and length(decrypted_secret)>=32)<>1 then raise exception 'Create exactly one worker secret in Vault first'; end if;
 if exists(select 1 from cron.job where jobname='fxgoldlogic-email-worker-v1') then raise exception 'Worker schedule already exists'; end if;
end $$;
select cron.schedule('fxgoldlogic-email-worker-v1','*/5 * * * *',$$
 select net.http_post(
 url:='https://zyptxmvhblyvyawovlas.supabase.co/functions/v1/fx-email-worker',
 headers:=jsonb_build_object('Content-Type','application/json','x-fx-email-worker',(select decrypted_secret from vault.decrypted_secrets where name='fx_email_worker_secret')),
 body:='{}'::jsonb,
 timeout_milliseconds:=120000
 );
$$) as worker_job_id;
