# FXGOLDLOGIC Owner CRM V0.4 — BY DHRUVORA

Email notifications upgrade for the existing installed V0.3 CRM. Start with **EMAIL_SETUP_GUIDE.md**, Stage 1: network-isolated staging validation.

This package retains existing owner features, member-app integration reference and Telegram code. Email-specific files: `owner-crm/src/EmailNotifications.tsx`, `email-templates/`, `supabase/03_EMAIL_NOTIFICATIONS_INSTALL.sql`, staging-only script, two Edge Functions and reviewed scheduler SQL. Eight templates — registration, password reset, approval, rejection, expiring, expired, renewed, maintenance.

No real messages sent; provider account not connected; production installation still pending your staged verification. Do not rerun the prior V0.3 installer files in REFERENCE_ONLY. No secrets, real customer data, node_modules or prebuilt assets are included.

See TEST_RESULTS_V04.md for local synthetic checks and limitations.
