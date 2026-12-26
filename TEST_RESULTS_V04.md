# V0.4 email notification test results

Local synthetic database (PGlite PostgreSQL-compatible) tests: passed on V0.3 schema fixture plus V0.4 migration. Owner MFA/member denial, service-only job claim and receipt functions; installation paused, sender readiness/Auth-delivery guard, approved/rejected/renewed, maintenance eligibility, within-seven-day reminders, expiry and duplicate scan suppression, status update and masked receipt tracking, pause, existing research-only flag preserved. No real data used.

Template and transport mock tests: passed. Signup and reset each preserve two ConfirmationURL placeholders; transactional template escaping; HMAC signed raw body verification, tampered/stale/other sender rejected; worker auth denied without secret, simulated provider acceptance tracked, stable idempotency key and restricted test sender blocked. No actual provider call.

Browser smoke test: passed with mocked backend; owner-only email page, eight templates, delivery history masked, enable/pause confirmation, filter; desktop and 390px mobile width inspected. Mobile table scrolls horizontally for last-update timestamps.

Production build: TypeScript and Vite build passed (see build warning: JS chunk slightly over 500 kB minified). Final source archive excludes build output and local node_modules.

Limitations: user's restored PostgreSQL instance must pass the staging script; no live account credentials, sender, Supabase deployment, SMTP delivery, actual webhook, cron execution or provider billing tested. A provider configuration heartbeat is not a live email delivery test. Auth errors before provider acceptance require Auth logs. Sending is disabled by default; enable only after controlled real receipt. Provider API and SMTP limits may be shared with other projects. Existing project/member roles/access and research engine unchanged by design.

Staging installer script: passed on synthetic V0.3 fixture, including rolled-back owner approval/queue and pause checks. Not yet run on the restored Docker database.
