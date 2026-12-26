# FXGOLDLOGIC — BY DHRUVORA
## Day 8 · Owner CRM V0.3

### Current deployment status (26 December 2026)
- Production database migration **installed**, confirmed by the owner’s SQL result: 15 service records, 1 active owner, 2 profiles, 602 research runs, 0 approved models, publishing disabled, maintenance off, existing membership audit trigger preserved, no actual billing entered.
- Backup exports (roles, schema, data, managed schema exports) were created on the owner's Windows laptop. The backup was restored into a network-disabled local PostgreSQL Docker container and verified: 2 profiles, 602 research runs, 0 approved models and private education bucket metadata. Actual Storage objects/files are not included in database exports.
- Staging CRM installation passed verified-owner/AAL2, AAL1 and member denial, service edit and member approval/audit tests; test actions were rolled back. Production installation used the same CRM DDL and did not mutate existing member or research rows.
- Frontend source is ready for local owner-login verification. It has NOT been deployed or tested using the actual owner's production credentials. It does not contain account credentials or payment details.
- **Do not run installation SQL again.** The reference-only scripts are retained for documentation. See supabase/README.md.

### Run the owner CRM locally (Windows)
1. Extract this ZIP into a new folder, not into the live member-app repository. Open the `owner-crm` subfolder in File Explorer. Type `powershell` into the File Explorer address bar and press Enter.
2. Run `Copy-Item .env.example .env.local`, then `notepad .env.local`.
3. Confirm the project URL against the FXGOLDLOGIC project dashboard. Replace the placeholder only with the project's **publishable** public key (prefix `sb_publishable_`). No service-role key or database password. You may leave the Telegram username blank if no bot has been deployed. The .env.local file is ignored by Git.
4. Save the file. Run `npm.cmd ci`, then `npm.cmd run dev`. Open the local URL printed by Vite, usually http://localhost:5173. Use your existing owner account and registered TOTP authenticator. If no verified TOTP factor is present, enroll through the existing member app first.
5. Confirm that the owner signs in, System & Services lists 15 records, and unknown billing remains clearly unverified. Do not activate or deactivate actual members for initial testing. Use read-only checks first. If you add an actual billing or health observation, confirm it against the vendor dashboard before saving.
6. Run `npm.cmd run build` and verify the frontend. Local dev tooling requires Node compatible with Vite 7 (Node 20.19+ or 22.12+).
7. After verifying the local production connection, deploy a **separate** Cloudflare Pages project (not the existing member app). Use a separate owner CRM Git repository, project root `owner-crm` if importing this whole release, build command `npm run build`, output directory `dist`. Set build-time VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY to the intended project's public values. Actual owner credentials must never appear in the repo or environment variables. A separate website address and noindex do not replace authentication: the existing database authorization and TOTP gate are the security boundary.

### Main features
- Owner-only in-memory Auth session with verified active owner + AAL2 MFA. No public registration; no permanent deletion.
- Manage membership durations, activation/deactivation, education and announcements. Existing production membership status and expiry determine access; the existing membership audit trigger remains.
- Separate System & Services inventory: 15 initial dependencies, editable service records, current plan, trial dates and countdown, monthly/yearly prices and billing cycles, currency, renewal dates, usage notes, maintenance dates, public pricing references, official links and manual evidence. Fixed costs grouped by currency, shared account charges not double-counted. Public price references are not account invoices. No automatic billing or provider-setting changes.
- Read-only Supabase, GoldAPI capture, MT5 and research monitors. Poll every minute while the applicable view is open. A response does not prove continuous health or data readiness. External services still need manual verification or individual monitoring integrations.
- Maintenance notice publishes an in-app announcement; this is not hard platform shutdown or a push notice. The optional member-app integration is a separate patch, not deployed automatically.
- Telegram optional separate Worker; no auto-approval or trading signals, AI opt-in. See telegram-bot/README.txt and member-app-integration/README.md. Do not deploy those extras as part of the CRM frontend.
- No AI training, model approval, trading, research mutation, signal publishing, billing purchases, or automatic service credentials in the CRM.

### Verified vs outstanding
The actual database install and disconnected staging tests are complete. Real owner login, real browser check, Cloudflare deployment, member banner integration, Telegram deployment, automated 24/7 monitoring and actual invoice synchronization remain separate tasks. External uptime, account plan, trial, and charge values are unverified until recorded by the owner.

### Read these companion notes
- SYSTEM_SERVICES_GUIDE.md — feature and cost management.
- TEST_RESULTS.md — historical fixture/build tests and real staging/production results.
- supabase/README.md — SQL is already applied.
