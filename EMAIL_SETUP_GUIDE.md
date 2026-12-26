# FXGOLDLOGIC · BY DHRUVORA
## Owner CRM V0.4 — email notifications
**Prepared and locally tested. Not deployed or connected to Resend yet. No secrets or real mail are included.**
 
### What changes
- New **Email notifications** sidebar page, status, masked delivery history and eight branded notification types; new Resend entry in System & Services (16 records if the prior 15-record inventory is unchanged).
- Auth signup verification and password reset use Supabase Auth, not the membership queue. Existing `{{ .ConfirmationURL }}` links remain intact. No changes to the member app or existing access logic.
- Future membership approval, pending application rejection, term renewal, seven-day expiry warning, expiry, and CRM maintenance publish/update generate operational mail. Rejected/deactivated/suspended members are excluded from maintenance; operational mail requires confirmed email. Lifetime terms excluded from expiry messages. Existing deactivation behavior remains distinct and sends no rejection email. No historical broadcasts.
- All operational emails start disabled. Owner MFA only; public/member direct access denied. No change to signal engine, research, live publishing or educational data.
- Claim/lease outbox, bounded retries, stable provider idempotency key; signed provider delivery events distinguish accepted, sent, delivered, delayed, bounced, failed, complaint and suppression. Queue uses member ID; history masks recipient; no email body, verification URL or API key logged. No automatic message resends after terminal failure. No marketing emails.
- Worker processes up to 10 jobs per 5-minute run, capped at 60 distinct first-attempt jobs per UTC day (not a provider-wide cap). Four attempts within 20 hours of first attempt; API idempotency is only 24 hours. Delayed or stale jobs are cancelled/failed instead of indefinitely retrying. A pause cancels queued jobs, but cannot recall an in-flight message. A verified sender and credentials/config must remain stable while retrying. No guarantee of perfect exactly-once delivery.
- Email history shows latest 100 records; delivery status is not an inbox/open/read guarantee. An Auth error before the provider accepts a request may only show in Supabase Auth logs. Provider usage/billing data is not automatically imported. Provider webhook support and actual allowance must be verified on your account.
 
### Stage 1 — local existing Docker copy first
1. Extract this archive into a new directory. Keep V0.3 and its independent database backups.
2. Open PowerShell in the extracted `FXGOLDLOGIC_Day8_Owner_CRM` folder (not `owner-crm`). The local container created earlier must still be named `fxgoldlogic-staging-db`, contain your restored test copy plus installed V0.3, and use network mode none.
3. Verify container network:
   ```powershell
   docker inspect --format '{{.HostConfig.NetworkMode}}' fxgoldlogic-staging-db
   ```
   Continue only if it displays **none**. Never use your live Supabase database with this staging script.
4. Run:
   ```powershell
   docker cp ".\supabase\FXGOLDLOGIC_V04_Email_Staging_Install.sql" fxgoldlogic-staging-db:/tmp/email_staging.sql
   docker exec fxgoldlogic-staging-db psql -U supabase_admin -d postgres -X -q -t -v FXCRM_LOCAL_STAGING=1 -f /tmp/email_staging.sql
   ```
   Expected summary: `email_staging: passed_rolled_back`, module installed disabled, queued 0, live publishing false. Staging-only tests are rolled back. Database still contains the new disabled module. **Stop on any error and do not repeat an install.**
5. Share only the JSON summary, not backup contents or secrets.
 
### Stage 2 — production database (only after staging passes)
Use the Supabase SQL Editor for **03_EMAIL_NOTIFICATIONS_INSTALL.sql** only. It is additive and transactional; preserves membership/audit/research boundaries and keeps operational sending disabled. Do **not** replay any V0.3 Reference SQL. Verify the printed disabled result. If the module already exists, stop.
 
### Stage 3 — updated Owner CRM frontend
From the new `owner-crm` folder copy only the existing V0.3 `.env.local` privately into that directory. It contains the project URL and publishable key; not any secret/provider credential.
```powershell
npm.cmd ci
npm.cmd run dev
```
Sign in as existing verified owner. Navigate to **Email notifications**; initially disabled/unverified. No external email requests should occur from the UI. Run `npm.cmd run build` only after local testing. Deploy separate owner frontend as planned; never overwrite the member app site.
 
### Stage 4 — connect your existing Resend account
1. Open https://resend.com/domains. Check if a dedicated sending domain or subdomain that you own is verified. If none, do not purchase any new domain without deciding first. A verified domain belonging to another business must not be reused without authorization; use a dedicated sender so shared-account email events are not confused. DNS verification requires control of the domain. The reserved Resend test sender is not general member delivery.
2. Verify account plan, remaining quota and webhook allowance. Use the existing account; no upgrade is required by this code. Public references (26 Dec 2026): Free $0/month, 3,000/month and 100/day; Pro $20/month ($240 annualized), 50,000/month and potential usage extras. Free is not a fixed trial. Verify actual terms at https://resend.com/pricing. If billing is shared with another project, record it as shared rather than counting the full account charge twice.
3. Create dedicated domain-restricted sending keys (one for Auth SMTP and one for the worker) in Resend; store credentials only in the relevant private dashboards. Never put API keys or a service-role key in `.env.local`, Git, a message, or the CRM service notes.
4. In Supabase Authentication → Email/SMTP settings, confirm Email provider and Confirm email are enabled; preserve site URL and redirect URL allowlist. Save current templates/settings privately for rollback, including any existing provider configuration. Set sender name **FXGOLDLOGIC**, sender email to the dedicated verified address (not a guessed address). SMTP host `smtp.resend.com`, port `465`, username `resend`, password = dedicated Resend sending key. Disable provider link/click tracking for auth verification links. Do not deactivate email confirmation or bypass owner approval. If another Auth email hook already exists, stop and review before changing SMTP.
5. In Auth email templates: paste the **HTML source** from `email-templates/confirm-signup.html` into Confirm signup; Recovery/Reset password uses `email-templates/reset-password.html`. Copy exact subjects from `email-templates/SUBJECTS.json`. These subjects are part of webhook classification. Preserve other Auth templates and flows.
 
### Stage 5 — deploy worker and signed receipts
From package root, with Supabase CLI authenticated to the project, deploy **only** these two Edge Functions:
```powershell
npx.cmd supabase functions deploy fx-email-worker --project-ref zyptxmvhblyvyawovlas --no-verify-jwt
npx.cmd supabase functions deploy fx-email-webhook --project-ref zyptxmvhblyvyawovlas --no-verify-jwt
```
Do not use `db push`, `config push` or deploy other functions. JWT check is disabled only for these server-to-server endpoints. Worker verifies its dedicated shared secret; webhook verifies the Resend HMAC raw body signature and timestamp. Neither accepts a general user JWT as authority.
 
In Supabase Edge Functions Secrets, add these four private variables:
- `FX_RESEND_API_KEY`: dedicated Resend sending key (worker).
- `FX_EMAIL_FROM`: exact verified dedicated sender, e.g. `FXGOLDLOGIC <no-reply@YOUR-VERIFIED-DOMAIN>` where the address matches the SMTP sender. Do not use the literal placeholder.
- `FX_EMAIL_WORKER_SECRET`: random unique secret at least 32 characters; use same value in Vault as `fx_email_worker_secret`. Use a secure generator; do not post it here.
- `FX_RESEND_WEBHOOK_SECRET`: signing secret supplied by Resend for the specific endpoint.
The worker uses Supabase's built-in server-only `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` environment variables. Do not copy those values anywhere public.
 
Create a Resend webhook to `https://zyptxmvhblyvyawovlas.supabase.co/functions/v1/fx-email-webhook`. Subscribe to **email.sent, email.delivered, email.delivery_delayed, email.bounced, email.failed, email.complained** and **email.suppressed** if offered. Copy its signing secret directly into the Supabase secrets field. Do not use a full access Resend key for the worker. Webhook ignores unrelated subject/sender and rejects invalid signatures. No raw provider event bodies are retained.
 
Enable only needed Cron and pg_net extensions through dashboard after checking current project limits. Store the unique worker secret in Vault via secure dashboard workflow, not public SQL/source. Run **04_SCHEDULE_EMAIL_WORKER_REVIEW_FIRST.sql** once after deployed. It schedules only this job every five minutes. PostgreSQL pg_net temporarily holds decrypted request headers; use narrow dedicated secret, restrict database access. If scheduling fails, stop; do not schedule duplicate jobs. Verify recent successful job runs in Supabase Cron dashboard. The worker reports configuration heartbeat even while operational mail is paused. Project pause/sleep or provider downtime can delay jobs.
 
### Stage 6 — controlled end-to-end acceptance
1. Use a fresh, owner-controlled test email account only. Register through the existing member app; confirm received branded email and link opens the app. Confirm membership remains pending. Test password recovery with a controlled address. Verify link directs to the existing reset flow. Never share the links/password.
2. In CRM, verify signed provider receipt shows `delivered` for registration or reset, recent worker heartbeat, and masked recipient. If not, leave operational emails disabled and inspect Auth logs, webhook attempts, sender and DNS. The owner must explicitly enable operational emails only after successful Auth delivery.
3. Test membership approve/renew/reject with controlled pending test account(s). Allow up to five minutes or longer if quota/retry; verify provider delivery and CRM status. Test maintenance only in staging or with clearly authorized recipients; publishing a live maintenance notice emails confirmed non-rejected/non-deactivated/non-suspended members when operational sending is on. Check expiry behavior on isolated staging, not by shortening real memberships.
4. Update **System & Services → Resend** actual plan/cost, trial/renewal, verified deployment, and manual provider health after checking account. Do not invent charges, free trial dates, usage or status.
 
### Pause / rollback
Pause operational email from Owner CRM; queued jobs cancelled, in-flight requests may finish. Auth emails are independent. To stop the background scheduler, use Supabase Cron dashboard to deactivate **fxgoldlogic-email-worker-v1**; do not affect other schedules. Restore prior Auth SMTP/templates if needed; avoid disabling signup confirmations. If credentials leak, revoke scoped keys, rotate worker/webhook secrets, inspect audit and provider records. Preserve records for troubleshooting; no destructive rollback SQL included. Review the provider dashboard for messages failing before webhook delivery.
 
### Official references
- Supabase custom SMTP: https://supabase.com/docs/guides/auth/auth-smtp
- Supabase schedule functions: https://supabase.com/docs/guides/functions/schedule-functions
- Resend pricing: https://resend.com/pricing
- Resend SMTP: https://resend.com/changelog/smtp-service
- Resend webhook information: https://resend.com/features/webhooks
