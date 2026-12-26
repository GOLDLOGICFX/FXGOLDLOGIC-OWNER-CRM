FXGOLDLOGIC BY DHRUVORA — Telegram registration assistant
This is a separate Cloudflare Worker, NOT the market capture worker.

1. In Telegram, open the official @BotFather account and create a new bot with /newbot. Keep its private token out of chat, GitHub and the browser app.
2. Deploy worker.mjs as a new module Worker (e.g. fxgoldlogic-registration-bot). The /telegram webhook is HTTPS POST only.
3. In that Worker's Variables and Secrets, add TELEGRAM_BOT_TOKEN (Secret) and TELEGRAM_WEBHOOK_SECRET (Secret, a random URL-safe string at least 32 chars). You can generate one in PowerShell using 32 random bytes and a hex string. Save the same value for webhook setup. Set AI_ENABLED (plain text) to false initially.
4. Run Set-Telegram-Webhook.ps1 locally, enter the worker URL, and supply the secret values only to the hidden prompts. Do not share them. Alternatively use the official Telegram setWebhook API locally. 
5. In your MEMBER APP Cloudflare Pages project, set the public build environment variable VITE_TELEGRAM_BOT_USERNAME to the public username without @. Trigger a new app deployment.
6. Test privately: /start, /register, /membership, /install, /support, /education, /signals. Register button must open https://fxgoldlogic.pages.dev/?register=1. Passwords are only submitted to Supabase Auth in the member app.

Optional AI FAQ (not enabled by default): configure Workers AI binding AI and TWO rate-limit bindings FAQ_PER_CHAT and FAQ_GLOBAL using separate namespaces. Suggested limits 2 / 60 seconds per chat and 10 / 60 seconds for the shared key per Cloudflare location. Only then set AI_ENABLED=true. /ask accepts short non-personal platform questions; AI selects an allowlisted intent, while all replies remain fixed verified text. If not configured, local keyword routing works. Rate limits are approximate, not a hard monthly spending cap. Review Workers AI usage before enabling. No free-text AI trading advice, account linking, approval, push or membership status lookup. User-submitted messages must not contain private or payment details.

Sources:
https://core.telegram.org/bots/api
https://developers.cloudflare.com/workers-ai/configuration/bindings/
https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/

The webhook may repeat a reply if Telegram retries delivery after a network error. All secrets are server-side. No database or service-role key is used.
