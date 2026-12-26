# Member app integration (after backend review and staging)
This is a narrow patch against the **Day 7 Market Chart Update App.tsx** saved in your Library. It does not change research screens, model data, chart/worker collectors or the existing member access RPC. Do not overwrite your live app or blindly apply it to a newer file.

1. Back up your current member-app repository branch. Copy `MemberMaintenanceBanner.tsx` to `member-app/src/`.
2. From the current **member-app** folder run `git apply --check PATH_TO/Day7_App.patch`. If it succeeds, run `git apply PATH_TO/Day7_App.patch`. If it fails, stop and merge the four textual changes manually with the current source; do not force it. If the existing Git root is above member-app, run from that folder or use the appropriate `--directory` path.
3. Build/test the member app on a private staging deployment. The signed-in user sees maintenance messages from the new status RPC, with 30-second polling. The already-existing Day 6 announcements remain the primary in-app broadcast; no automatic push is provided. The banner is a notice only and does not impose backend downtime.
4. Test all four membership durations using disposable staging accounts, including expiry, manual deactivation and lifetime presentation. Existing server-side RLS and `fx_has_member_access()` remain authoritative; the patch does not grant access.
5. Wait for owner approval before merging to production.
