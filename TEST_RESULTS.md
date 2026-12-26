# Day 8 V0.1 verification (26 December 2026)

## Passed in isolated development
- React/TypeScript compilation and Vite production build with npm dependencies installed from the existing lockfile.
- Five static safety-boundary tests: read-only preflight, deliberate review gate, no research-table mutations, owner authorization requirements, durations and storage scoping.
- Isolated PostgreSQL-compatible PGlite fixture: preflight query, deliberate migration review gate, anon denial, non-owner AAL2 denial, active owner AAL1 denial, verified owner authorization, member listing, verified-email check, 14-day activation, month extension, 2-month activation, lifetime grant and non-extension, deactivation, storage insert denial for members and success for verified owner, lesson publication only with matching storage object, announcement publication, maintenance on/off, restricted audit table, unchanged synthetic research counts/live flag.
- Headless Chromium mock-backend tests: non-owner denied, owner AAL1 gated, AAL2 owner can view dashboard, lifetime activation sends the correct RPC arguments, no document-level horizontal overflow at 1440/820/390 px, mobile Overview navigation. The test used a fake project hostname and intercepted all requests; no production Supabase interaction.
- Existing Telegram security and routing tests passed for updated worker, including unauthorized webhook rejection, private chats only, fixed replies, optional AI intent routing and rate limits.
- Member app patch dry-run against the saved Day 7 App.tsx passed.

## Still required before production
The production database, owner account, actual MFA factor, deployed member app, iPhone/iPad physical devices, Telegram webhook and external Cloudflare deployment were not connected or tested. Fixture schema is intentionally synthetic; confirm real columns/types, constraints, triggers, RLS and functions using the separate read-only preflight. No migration was applied to any live database. The guarded candidate depends on that review. The displayed research baseline is recorded handover data, not a newly verified live query. No research data or live publishing flag was modified.

## Reproduction
- `python tests/check_boundaries.py`
- `node telegram-bot/test.mjs`
- For isolated DB test, install `@electric-sql/pglite` separately and set PGLITE_PATH to its module entry, or use a locally resolvable package: `node tests/mock_database.mjs`.
- For optional browser smoke test, install playwright-core and a working Chromium separately. Start the dev server with **only fake test config**: VITE_SUPABASE_URL=https://crm-test.invalid and VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_mock_test_only on port 4178. Set CHROMIUM_PATH and PLAYWRIGHT_CORE_PATH if necessary, then `node tests/browser_smoke.mjs`. Do not run these synthetic tests against a live project.

## V0.2 — System & Services (26 December 2026)
Passed in isolated fixtures:
- TypeScript and Vite production build.
- PostgreSQL-compatible PGlite schema/migration fixture: review gate blocks application, 15 seed services, no actual prices supplied by seeding, anonymous/member/AAL1 denied, verified AAL2 owner can create/update via gated RPC, direct table access denied, negative charge and shared-account duplicate charge rejected, manual evidence required, manual timestamp preserved on unrelated edit, invalid URL scheme rejected, research state unchanged.
- Browser mock smoke: owner navigation to System & Services, authenticated RPC endpoint indication, MYR 25 monthly / MYR 300 annualized (synthetic fixture only), edit and save price through correct RPC, no page errors, desktop/tablet/mobile no horizontal page overflow. Prior membership and MFA checks still pass.
- Existing five static boundary tests pass.

Outstanding: actual Supabase schema/preflight review, staging migrations and actual owner sessions; real external provider dashboards, account billing, 24/7 monitoring, notifications, and device-specific Safari tests. No production deployment or provider changes.

## V0.3 — owner-reported production and staging results (26 December 2026)
- Production backup created on user's Windows laptop using Supabase CLI. Network-disabled local Docker PostgreSQL restored roles, schema, auth/storage/private schemas, and data. Aggregate restoration check: 2 profiles, 602 research records, 0 approved models, live publishing false, private education bucket metadata true. Storage binary objects are not included.
- Staging install result reported by the user: member_denied passed, owner_mfa_test passed, service_save_test passed_rolled_back, membership_and_audit_test passed_rolled_back, service_records 15, member_profiles 2, research_runs 602, approved_models 0, live_publishing_enabled false, crm_audit_empty true.
- Production result reported by the user: production_crm installed, 15 services, 1 active owner, 2 profiles, 602 runs, zero approved models, maintenance off, publishing disabled, membership_audit_trigger true, actual_billing_unverified true.
- Original access and audit definitions and existing member/research rows were checked during migration. No test member or billing data was written in production.
- Actual live frontend login, production Cloudflare deployment, external monitoring and billing integration remain outstanding.
- V0.3 release verification: TypeScript/Vite production build passed; updated database fixture and five static boundary tests passed; mock browser checks repeated for owner/member/MFA, service save, annualized budget, and desktop/tablet/mobile layout. Actual production browser verification remains pending.
