# Careers administrator setup

## Prepared

- External Supabase Auth identity: **e.baumann@sync-talent.io**.
- Protected Careers role: **Admin**, active, stored separately from Auth metadata.
- No additional profile table, hardcoded password, email notification or production deployment.
- Preview entry: `/admin/login`; dashboard: `/admin`; client directory: `/admin/clients`; positions: `/admin/jobs`.

## Supabase settings (dashboard → Authentication)

Nothing below was changed by this work; these are the values to confirm.

1. **URL Configuration → Site URL:** `https://sync-talent.io`
2. **URL Configuration → Redirect URLs:** add
   - `https://id-preview--576827f6-0a63-4b47-882f-1a6db1d213fc.lovable.app/reset-password` (preview)
   - `https://mexico-talent-guide.lovable.app/reset-password` (public staging address; the preview address above only opens in a browser signed in to Lovable)
   - `https://sync-talent.io/reset-password` (production, used once the portal is deployed)
3. **Sign In / Providers → Email:** enabled (confirmed on). Turn **Allow new users to sign up** off: the portal has no sign-up screen, and although a self-registered account gets no Careers role and sees nothing, there is no reason to accept registrations.
4. **Emails → SMTP Settings:** confirm which sender is used. Whether a custom SMTP sender is configured could not be seen from here. If recovery emails do not arrive, configure a custom SMTP sender for the sync-talent.io mailbox there.
5. Optional: **Multi-Factor → TOTP** enabled, so the authenticator setup on the Account Security page works.

## Password setup and first login

Status on December 16, 2026: the account exists and is confirmed, but no recovery email has been requested and nobody has signed in yet. No usable password is known to anyone, so start with step 1.

1. Open `/admin/login` on the preview, choose **Forgot password?**, enter e.baumann@sync-talent.io and send.
2. Open the email link; it lands on `/reset-password`. Set a password of at least 12 characters. The page signs you out afterwards.
3. Sign in at `/admin/login`. You should land on the Dashboard with the role label "admin".

## Private acceptance checklist (to be done by Elias; no automated signed-in test is possible on this backend)

1. Clients → Add Client, save, edit, search.
2. Positions → New Position: save a draft, reopen, Preview.
3. Publish a confidential position; confirm it appears on `/careers` within about 15 seconds without reloading.
4. Edit, Pause, Reactivate, Close, Archive, Restore Draft, Duplicate; check Activity History under the editor after each step.
5. Named client: set visibility to named and save; reopen, tick the approval box, save; then publish.
6. Salary: tick "Show salary publicly" and confirm it appears; untick and confirm it disappears.
7. Account Security: change password, optional authenticator; Sign out, then confirm `/admin` returns to sign-in.

## Named-client publication

Save the named client identity in a non-active position first. Reopen it, approve named-client publication as Admin, save, then publish. Changing the client, public name, website or logo resets approval. If an active position needs an identity change, pause it first, save the new identity, then approve and reactivate. Confidential positions must not identify the client in public text or application destinations.

## Verified and pending

- 56 hosted SQL security assertions passed, including confidentiality, salary redaction, Admin/Editor limits, outsider denials, audit history, publication lifecycle and anonymous expiry filtering.
- Public changes are read from Supabase in the browser and require no Netlify redeployment. Existing public pages refetch on navigation/window focus; an already-open unfocused page is not a push subscription.
- Private browser acceptance, password recovery receipt, Auth redirect settings and SMTP remain unverified. The preview session service does not mint sessions for this external, user-managed Supabase project.
- HTTP 526 (December 16): returned by the network edge in front of `https://whshftshatlasonqjsxe.supabase.co/rest/v1/rpc/careers_public_jobs` on one sandbox probe and the browser requests around it. Rechecked the same day: `/auth/v1/health` 200, the public feed 200, certificate valid under normal verification (TLS 1.3). The project URL and publishable key in the app are correct. Nothing was changed; the error has not recurred. If it returns, check the project status page in the Supabase dashboard (a paused or restoring project produces this kind of error).
- Public browser acceptance passed with one labelled temporary vacancy that was deleted afterwards: draft not public; publish, edit, pause, reactivate, salary hide and close all reached the open page without reload; search and filters; detail page title, index/noindex, JobPosting, apply link; empty, error and retry states; 1440/390/320 widths.
- Job detail metadata and JobPosting are browser-generated. Dynamic server rendering and a live job sitemap remain deferred; static job titles/social previews and search-engine processing are not guaranteed without the separately discussed Netlify-compatible infrastructure.
- Netlify hosting, production website and unrelated integrations remain unchanged. This preview work has **not** been deployed.
## Password recovery fix (17 Dec 2026)

Cause: the sign-in client verifies the recovery link and removes it from the address bar while the app is still loading. The reset page looked for the link only after it mounted, so it found nothing and showed "Open a valid password recovery link" although the link had been accepted (auth log: `/verify` 303 followed by `/user` 200).

Fix: `src/lib/careers/recovery.ts` records the recovery at startup (imported by the root route); `/reset-password` waits for the client to finish, then shows the form only when a recovery was recorded **and** a signed-in session exists. Used or expired links show their own message. No backend, policy or sign-in setting changed.

Each recovery link works once. A link opened before this fix was consumed and cannot be reused; a new one is needed after the corrected page is on the address used for activation.
