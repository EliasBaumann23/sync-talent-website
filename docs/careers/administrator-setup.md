# Careers administrator setup

## Prepared

- External Supabase Auth identity: **e.baumann@sync-talent.io**.
- Protected Careers role: **Admin**, active, stored separately from Auth metadata.
- No additional profile table, hardcoded password, email notification or production deployment.
- Preview entry: `/admin/login`; dashboard: `/admin`; client directory: `/admin/clients`; positions: `/admin/jobs`.

## Owner configuration before publishing

1. In Supabase **Authentication → URL Configuration**, preserve existing settings and allow the recovery destination for the editor preview: `https://id-preview--576827f6-0a63-4b47-882f-1a6db1d213fc.lovable.app/reset-password`. Add `https://sync-talent.io/reset-password` for production when the portal is deployed; do not change the site's Netlify hosting.
2. Verify the existing Supabase email/SMTP delivery configuration. No delivery settings were changed or email sent by this task.
3. Open the editor preview's `/admin/login`, choose **Forgot password?**, enter **e.baumann@sync-talent.io**, and open the recovery email. Set a password of at least 12 characters. Keep passwords private.
4. Sign in at `/admin/login`. Confirm Dashboard, Clients and Positions are accessible.
5. Verify a private draft can be saved, reopened and previewed. Do not publish fictional test vacancies. Use a genuine approved vacancy for production publication acceptance after deployment is separately authorized.

## Named-client publication

Save the named client identity in a non-active position first. Reopen it, approve named-client publication as Admin, save, then publish. Changing the client, public name, website or logo resets approval. If an active position needs an identity change, pause it first, save the new identity, then approve and reactivate. Confidential positions must not identify the client in public text or application destinations.

## Verified and pending

- 56 hosted SQL security assertions passed, including confidentiality, salary redaction, Admin/Editor limits, outsider denials, audit history, publication lifecycle and anonymous expiry filtering.
- Public changes are read from Supabase in the browser and require no Netlify redeployment. Existing public pages refetch on navigation/window focus; an already-open unfocused page is not a push subscription.
- Private browser acceptance, password recovery receipt, Auth redirect settings and SMTP remain unverified. The preview session service does not mint sessions for this external, user-managed Supabase project.
- Latest sandbox check of the public Supabase endpoint returned HTTP 526, blocking connected listing/detail verification. Check the Supabase project's endpoint availability/certificate before acceptance testing; no hosting or security workaround was applied. Whether the same error occurs outside the sandbox is unverified.
- Sign-in and recovery screens passed desktop/phone layout and form-switching checks; nine focused confidentiality/approval/JobPosting tests passed. No email was submitted.
- Job detail metadata and JobPosting are browser-generated. Dynamic server rendering and a live job sitemap remain deferred; static job titles/social previews and search-engine processing are not guaranteed without the separately discussed Netlify-compatible infrastructure.
- Netlify hosting, production website and unrelated integrations remain unchanged. This preview work has **not** been deployed.