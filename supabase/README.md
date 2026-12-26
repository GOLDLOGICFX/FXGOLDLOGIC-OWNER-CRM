# Database installation — already completed

Owner-reported production result on 26 December 2026: production CRM installed; 15 service records; 1 active owner; 2 profiles; 602 research runs; 0 approved models; live publishing disabled; membership audit trigger present; maintenance disabled; CRM audit empty; no actual billing verified.

**Do not execute normal installation migrations again.** The applied production and staging scripts and earlier reviewed candidate scripts are retained in REFERENCE_ONLY to document the release and support future review. They are not deployment steps for this project. New environments require a fresh compatibility review.

00_READ_ONLY_PREFLIGHT.sql is read-only and can be used for future schema inspection. VERIFY_INSTALLED_CRM.sql checks whether this release's CRM database objects exist and reports aggregate data only. No secrets or individual membership records are returned.
