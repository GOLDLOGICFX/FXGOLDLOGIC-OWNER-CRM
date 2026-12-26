# FXGOLDLOGIC · BY DHRUVORA
## Owner CRM V0.3 — System & Services

Production database installation was confirmed on 26 December 2026, following a verified isolated backup restore and staging test. The frontend still needs its actual owner-login test and separate deployment.

### What's included
- A private service registry in the owner CRM with 15 initial entries. Edit existing entries or add future vendors and infrastructure. Retire obsolete services without deleting their records.
- Service purpose, dependencies, deployment status, provider website, account dashboard, official status and pricing links.
- Health: online, attention/degraded, offline, maintenance, unknown, stale manual verification. An authenticated endpoint response is not full service availability. A manual health observation requires evidence/reason and is timestamped; ordinary edits do not refresh its age. Manual observations expire after 24 hours except an explicitly marked maintenance state.
- Separate actual current plan and public pricing reference, currency, monthly and yearly listed costs, actual billing cycle, trial dates, total trial duration, countdown, renewal date, auto-renewal, quota/usage notes, billing verification date, maintenance review date and owner notes.
- Owner dashboard flags services due in the next 30 days or overdue; costs are aggregated per currency and annualized by actual recorded billing cycle. No conversion rates or fake account costs. Unknown and usage-based costs are not included in fixed totals. Shared costs are recorded once on the billing account (for example, Cloudflare account), not duplicated on Pages and its workers.
- Existing Supabase owner-session, GoldAPI capture and MT5 research RPCs are read-only checks every 60 seconds while the page is open. The GoldAPI health indicator uses the last stored sampling attempt, not a new paid API call. A five-minute MT5 heartbeat freshness threshold is a conservative UI assumption, not a market-open check. Provider-status links and manual checks cover the others; no overnight/closed-browser automation yet.
- No service role keys, account passwords, API tokens, card numbers, or automatic purchases. Do not paste secrets in URLs or notes. No auto-renewal settings are changed at providers; the owner records the observed setting only. The registry is server-gated by the existing owner/MFA guard. No engine switches or trade actions.

### Deployment order
The CRM database is already installed in production. Do not repeat migrations. Follow the root README to connect and test the frontend. For every registered service, open its provider dashboard and verify the real account plan, actual charge, currency, free period, renewal, quota, health and notes before saving. Permanent external health probes, continuous monitoring when the browser is closed, push alerts, and invoice imports are future integrations.

### Public pricing references (checked 26 December 2026, not the owner's actual billing)
- Supabase: https://supabase.com/pricing
- Cloudflare Workers: https://developers.cloudflare.com/workers/platform/pricing/
- Cloudflare Pages limits: https://developers.cloudflare.com/pages/platform/limits/
- Cloudflare Workers AI: https://developers.cloudflare.com/workers-ai/platform/pricing/
- GitHub: https://github.com/pricing
- GoldAPI: https://www.goldapi.io/api-documentation and https://www.goldapi.io/price/XAU/USD/curl
- TradingView: https://www.tradingview.com/widget/ and https://www.tradingview.com/pricing/
- Telegram: https://core.telegram.org/bots

Free tiers generally remain available subject to current plan terms/quotas; they are not the same as a fixed-length trial. Annualized monthly list prices are not discounted annual contract quotes. Taxes, exchange rates, additional projects, plan limits and usage charges can change actual bills. No invoice, account entitlement, renewal date or external service uptime was verified from provider accounts.
