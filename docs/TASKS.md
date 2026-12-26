# Task Handoffs

Use this lightweight template per feature.

## Latest local database verification

- `supabase/config.toml` targets PostgreSQL 17 to match the local Supabase database.
- `npm run test:db` passed locally: 17 files, 247 tests. This verifies the local stack only; it does not apply or verify hosted migrations.
- Local app smoke test passed: signup form rendered with local Supabase settings, and local Auth/REST endpoints returned HTTP 200. No account was created.
- Disposable account smoke test passed: a unique local account signed in, the profile setup page rendered, and the account was deleted through the local Auth admin API. Cloudflare Turnstile is disabled for loopback origins.
- Full profile-flow smoke test passed: photo upload and JPEG optimization, profile save, 3 personalities, Makati place pin, and place-story save rendered and persisted locally. The disposable account, uploaded profile photo, and temporary local fixture were removed.
- Local CAPTCHA cause/fix verified: `.env.local` pointed localhost at the hosted Supabase project and included a hosted Turnstile key. It now targets `http://127.0.0.1:54321` with a local publishable key and blank Turnstile site key; `[auth.captcha] enabled = false` remains configured for local Auth. Restarted Vite with no database reset.
- Fresh-browser localhost signup passed: no CAPTCHA widget appeared, the local Auth signup request returned HTTP 200 without `captcha_token`, and the account reached profile setup. The disposable account was deleted. `.env.local` is git-ignored.

## Pending and deferred follow-ups

### Admin-managed signed-in site notice
- Status: App implementation and database migration complete; pgTAP pending
- Goal: Let admins edit the signed-in notice heading and message and control whether it is visible; default to hidden.
- Acceptance criteria:
  - [x] Add an admin-only editor for notice heading, message, and visibility.
  - [x] Serve the notice only to active signed-in users and hide it unless enabled.
  - [x] Default the configuration to hidden and add authorization/default-state database coverage.
  - [x] Apply migration 032 to the linked Supabase project and verify its default-hidden state and privileges.
  - [ ] Run the site notice pgTAP test.
- Files: `src/App.tsx`, `src/components/AdminDashboard.tsx`, `supabase/migrations/032_admin_site_notice.sql`, `supabase/tests/database/site_notice.test.sql`, `docs/UX-FLOWS.md`
- QA results: `npm run build` and `git diff --check` passed. Remote verification confirmed migration 032 is recorded, visibility defaults to false, authenticated users cannot read the settings table directly, and anon cannot execute the notice RPC. The pgTAP runner was not run because it requires Docker Desktop.

### Shared place catalog authorization hardening
- Status: In review
- Goal: Prevent users from changing shared place identities or coordinates and remove direct client access to place writes.
- Acceptance criteria:
  - [x] Move place creation and identity reconciliation behind an account-active server RPC.
  - [x] Revoke direct authenticated INSERT/UPDATE privileges on `places`.
  - [x] Add pgTAP coverage for privileges, canonical reuse, coordinate validation, and inactive-account denial.
- Files: `src/components/Places.tsx`, `supabase/migrations/030_place_catalog_hardening.sql`, `supabase/tests/database/place_catalog_hardening.test.sql`
- Developer notes: Migration 030 was applied manually to the linked production-labeled disposable project and migration ledger entry 030 was repaired as applied. Read-only remote checks confirmed authenticated users cannot INSERT or UPDATE `places`, anon cannot execute the RPC, and authenticated users can execute it.
- QA results: The standard remote pgTAP runner could not execute because Docker Desktop is unavailable. Direct remote SQL execution confirmed the RPC created a canonical place for an active account; the rollback-wrapped pgTAP file requires the standard runner for complete assertion output.

### Geoapify geocoder replacement and database verification
- Status: Active app updated and all 7 linked OSM place rows migrated to Geoapify; full database suite remains unverified
- Goal: Use Geoapify identities in local and deployed environments while retaining valid OSM metadata.
- Acceptance criteria:
  - [x] Use Geoapify for active-app place search and current-location lookup.
  - [x] Add provider-scoped place IDs and retain existing OSM IDs as legacy metadata.
  - [x] Reconcile remote migration history for 001–024 and apply migrations 025–026 without replaying earlier SQL.
  - [x] Convert all 7 legacy OSM rows to Geoapify IDs, merge the duplicate Festival Alabang row, and preserve its profile-place references and OSM metadata.
  - [x] Make the featured-hangout test isolate the mutable sample row and compare coordinates to the canonical place; all 26 assertions pass through remote SQL execution.
  - [ ] Run the full Supabase pgTAP suite; the CLI runner requires Docker even with `--remote`.
- Files: `src/lib/geoapify.ts`, `src/components/Places.tsx`, `supabase/migrations/025_geoapify_place_identity.sql`, `supabase/migrations/026_geoapify_legacy_place_ids.sql`, `supabase/tests/database/featured_hangout.test.sql`
- Developer notes: The user confirmed the linked Supabase project is disposable and migrations 001–024 were already applied. Supabase CLI initially showed an empty remote migration ledger; versions 001–024 were marked applied, then migrations 025 and 026 were applied. Migration 026 merged the duplicate Festival Alabang row into the legacy row UUID and moved its pin references before deleting the duplicate. The CLI labels this project `production`.
- QA results: The provider-integrity query returned zero missing, mismatched, unsupported, or Geoapify-with-OSM identities. The featured-hangout test now resets its sample row transactionally and compares returned coordinates to the canonical place; all 26 assertions passed remotely. With Docker skipped, direct remote SQL runs also passed six other files, found assertions failing in five files, and could not execute two files through the SQL-query interface (`admin_dashboard` fixture guard and `place_stories` data-modifying CTE). This is not a clean full-suite result; the standard `supabase test db --remote` runner still requires Docker.

### Manual ID verification deployment and database tests
- Status: Deferred per user
- Goal: Verify and safely apply migration 018 for the manual ID review flow.
- Acceptance criteria:
  - [ ] Start a disposable local Supabase stack and run `npm run test:db`; the identity-verification pgTAP file has 19 assertions.
  - [ ] Reconcile the hosted migration history before applying migration 018.
  - [ ] Confirm ID upload, admin/moderator review, cleanup retries, and badge behavior after migration.
- Files: `supabase/migrations/018_manual_identity_verification.sql`, `supabase/tests/database/identity_verification.test.sql`
- Developer notes: Earlier checks found the remote migration ledger empty despite existing schema markers. The user later confirmed migrations 001–024 were already applied to the linked disposable project; the ledger was reconciled and migrations 025–026 were applied. The CLI labels the linked project `production`; full database tests remain unverified.

### Google and Facebook OAuth configuration and validation
- Status: App implementation complete; provider setup and live credentials pending
- Goal: Enable and verify social sign-up/login in Supabase Auth.
- Acceptance criteria:
  - [ ] Create Google and Meta/Facebook OAuth apps and enable the providers in Supabase Auth.
  - [ ] Configure provider callback URLs and allowlist local and deployed app return URLs.
  - [x] Add a public privacy policy page for Meta's Privacy Policy URL field.
  - [x] Add public instructions for Meta's Data Deletion Instructions URL field.
  - [ ] Test successful login, cancellation/errors, new-account first-name and 18+ completion, and existing-account behavior.
- Files: `src/components/Auth.tsx`, `src/App.tsx`, `README.md`
- Developer notes: Provider credentials belong only in Supabase Auth settings, not client environment variables.
- QA results: `npm run build` passed. Live local checks against the configured Supabase project returned HTTP 400 for both Google and Facebook: `Unsupported provider: provider is not enabled`. Provider credentials and redirects could not be completed in this app session. The policy and deletion instructions are available at `/privacy-policy.html` and `/data-deletion.html`; deploy the site before entering their public URLs in Meta.

### Discover match-success card animation
- Status: Deferred per user
- Goal: Celebrate a mutual match on the Discover card before switching to Matches.
- Acceptance criteria:
  - [ ] Animate only after the server confirms a mutual match.
  - [ ] Respect reduced-motion preferences and preserve the existing no-match behavior.
- Files: `src/components/Discovery.tsx`, `src/App.tsx`, `src/styles.css`
- Developer notes: Plan discussed; no implementation has been made.

## Feature: <title>
- Status: Planned / In progress / In QA / In review / Done
- Goal:
- Assumptions:
- Acceptance criteria:
  - [ ] ...
- Planned files:
- API/data considerations:
- Security considerations:
- Tests to run:
- Developer notes:
- QA results:
- Reviewer findings:
- Unresolved items:

## Feature: Turnstile CAPTCHA for email authentication
- Status: App integration complete; Cloudflare and Supabase configuration pending
- Goal: Protect email sign-up, password login, and password reset with Cloudflare Turnstile and Supabase Auth CAPTCHA verification.
- Acceptance criteria:
  - [x] Add managed, interaction-only Turnstile widgets and submit their single-use tokens with email sign-up, password login, and password-reset requests.
  - [x] Reset token/widget state after each attempt and report challenge loading, expiration, and verification errors accessibly.
  - [x] Document the public site-key and private Supabase secret-key setup without exposing secrets.
  - [x] Keep Google and Facebook OAuth unchanged because the installed Supabase OAuth method does not accept CAPTCHA tokens; this limitation is documented.
  - [ ] Configure the Turnstile widget site key for each app environment and enable Turnstile CAPTCHA with its secret in Supabase Auth.
  - [ ] Verify signup, login, reset, challenge expiry, and widget-load error paths against a configured environment.
- Files: `src/components/Auth.tsx`, `src/components/TurnstileCaptcha.tsx`, `src/styles.css`, `.env.example`, `README.md`, `docs/UX-FLOWS.md`
- Developer notes: No secret keys or hosted Supabase settings were changed. Auth endpoints remain dependent on the existing Supabase default rate limits; per-account likes/messages limits are a separate feature.
- QA results: `npm run build` and `git diff --check` passed. Live token verification remains pending until the site key and Supabase CAPTCHA secret are configured.

## Feature: Multiple custom HangOut personalities
- Status: In QA
- Goal: Allow up to three comma-separated custom one-word personalities and show each separately in Discover.
- Acceptance criteria:
  - [x] Profile input accepts up to three unique entries, with up to 30 characters per entry.
  - [x] Discover renders each custom entry as a separate personality.
  - [x] Database validation preserves one-word, predefined-choice, count, and uniqueness rules.
  - [ ] Run the database personality tests against the local Supabase stack.
- Files: `src/components/ProfileEditor.tsx`, `src/components/Discovery.tsx`, `supabase/migrations/019_multiple_custom_hangout_personalities.sql`, `supabase/tests/database/hangout_personality.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: TypeScript and production build passed. Database tests could not connect because local Postgres at `127.0.0.1:54322` is unavailable. Migration 019 has not been applied to any database.

## Feature: Match-only social profile links
- Status: In QA
- Goal: Let users share optional Facebook, Instagram, and TikTok profile URLs with active mutual matches only.
- Acceptance criteria:
  - [x] Users can save validated HTTPS profile URLs from the supported social platforms.
  - [x] A server-authorized match function returns links only for active, unblocked mutual matches.
  - [x] Links are rendered in chat and excluded from Discover profile data.
  - [ ] Run the social-link database tests against the local Supabase stack.
- Files: `src/components/ProfileEditor.tsx`, `src/components/MatchesChat.tsx`, `supabase/migrations/020_match_only_social_profiles.sql`, `supabase/tests/database/match_social_profiles.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: TypeScript and production build passed. Database tests could not connect because local Postgres at `127.0.0.1:54322` is unavailable. Migration 020 has not been applied to any database.

## Feature: View match profile from chat
- Status: In QA
- Goal: Let users reopen each active match's profile from its chat.
- Acceptance criteria:
  - [x] Each active conversation has a View profile action that opens the shared profile dialog.
  - [x] Profile data is returned only for an active, unblocked mutual match and omits the exact birth date and private discovery preferences.
  - [ ] Run match-profile authorization tests against the local Supabase stack.
- Files: `src/components/MatchesChat.tsx`, `src/components/Discovery.tsx`, `src/components/ProfileDialog.tsx`, `supabase/migrations/022_match_profile_view.sql`, `supabase/tests/database/match_profile_view.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: The profile dialog is shared with Discover. The new RPC returns only mutual shared-place stories and is separate from the match-only social-link RPC.
- QA results: `npm run build` and `git diff --check` passed. `npm run test:db` could not connect because local Postgres at `127.0.0.1:54322` is unavailable; migration 022 and its authorization tests remain unverified.

## Feature: Unmatch and fresh rematch
- Status: In QA
- Goal: Let either participant end an active match without deleting safety history and allow a later fresh mutual match.
- Acceptance criteria:
  - [x] Unmatching is participant-authorized, ends the active match, hides old chat/meetup access, and retains message, meetup, and report evidence.
  - [x] Clear both swipe decisions for rediscovery; a later mutual like creates a distinct match and chat.
  - [x] Serialize message/meetup writes with unmatching and close the other participant's active chat in real time.
  - [x] Add a confirmed Unmatch chat action, focused pgTAP coverage, and UX-flow documentation.
  - [x] Run the rollback-wrapped unmatch pgTAP test against the linked Supabase project.
- Files: `src/components/MatchesChat.tsx`, `supabase/migrations/027_unmatch_and_fresh_rematch.sql`, `supabase/tests/database/unmatch.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: Migration 027 was applied to the linked project manually. After the user confirmed application, its remote migration-history entry was repaired without re-running the SQL.
- QA results: `npm run build` and `git diff --check` passed. The rollback-wrapped remote pgTAP run completed with exit code 0 and final assertion `ok 23`; a read-only check confirmed no test fixtures remained. Review identified and the implementation addressed concurrent message/meetup writes and stale remote chat state.
- Unresolved items: The full database suite remains unverified; prior direct remote runs found failures in other database test files.

## Feature: Profile occupation
- Status: Implemented; applied locally and hosted
- Goal: Let users add an optional occupation to their profile and show it in Discover and match profile dialogs.
- Acceptance criteria:
  - [x] Profile editor loads, validates, saves, and clears occupation.
  - [x] Occupation is limited to 50 characters in the UI and database.
  - [x] Discover and match profile RPCs return occupation only through authorized profile flows.
  - [x] Profile dialog displays occupation when it is present.
  - [x] Apply migration 036 and run occupation match-profile pgTAP coverage against the local Supabase database.
  - [x] Apply migrations 034–036 to the linked hosted Supabase project and verify the occupation column and RPC signatures.
- Files: `src/types.ts`, `src/components/ProfileEditor.tsx`, `src/components/ProfileDialog.tsx`, `supabase/migrations/036_profile_occupation.sql`, `supabase/tests/database/match_profile_view.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: Migration 036 recreates the discovery and match-profile RPC chains so the new field is returned consistently without changing private preferences or birth-date exposure.
- QA results: `npm run typecheck`, `npm run test:compatibility`, `npm run build`, and `git diff --check` passed. Local migrations 035 and 036 were applied successfully. The targeted match-profile pgTAP test passed all 9 assertions. The full 256-test local suite passed 254 assertions; `admin_dashboard.test.sql` had 2 fixture-count failures because the local database contains 5 users where that test expects 4. Migrations 034–036 are applied both locally and on the linked hosted project. Read-only hosted checks confirmed the occupation column and all three profile RPC signatures exist; responsive UI verification remains pending.

## Feature: Self-serve account deletion
- Status: In QA; immediate-deletion policy is applied, but automatic processing is paused pending a safe scheduler
- Goal: Give users a recent-auth-gated deletion request, immediate access lockout, deletion eligibility on the next worker run, and retryable permanent cleanup while retaining only anonymized report/moderation safety evidence.
- Acceptance criteria:
  - [x] Deletion requests are gated by a server-verified sign-in within 15 minutes, disable profile access immediately, and have no cancellation period.
  - [x] Migration 029 makes pending and failed requests immediately due, removes the cancellation RPC, and updates the access-lock error.
  - [x] Migration 028 adds service-role-only request/status/claim/failure/completion RPCs and narrowly scoped evidence anonymization with nullable/set-null references for retained records.
  - [x] Authenticated and worker Edge Functions separate user authorization from the server-only service key; worker removes both storage buckets, deletes Auth users, and retries idempotently.
  - [x] Profile settings explain irreversible deletion and require explicit confirmation; accepted requests sign out immediately, and App shows locked deletion status without a cancel action.
  - [x] Moderator report queue and action flow support deleted reporter/subject identifiers while retaining safety reports and evidence.
  - [x] Run `supabase/tests/database/account_deletion.test.sql` against the disposable Supabase project; all 32 pgTAP assertions pass and rollback leaves no fixtures.
  - [x] Deploy both Edge Functions after migration review and configure the worker secret and Vault entries.
  - [ ] Restore automatic processing with a scheduler that does not expose the worker secret through pg_net's public queue.
  - [x] Smoke-test the worker's invalid-secret and authorized empty-queue paths.
  - [ ] Exercise storage cleanup, Auth deletion, and retry failures using disposable fixtures.
- Files: `src/App.tsx`, `src/components/ProfileEditor.tsx`, `src/components/AdminDashboard.tsx`, `src/styles.css`, `supabase/migrations/028_self_serve_account_deletion.sql`, `supabase/migrations/029_immediate_account_deletion.sql`, `supabase/functions/account-deletion/`, `supabase/functions/account-deletion-worker/`, `supabase/tests/database/account_deletion.test.sql`, `docs/ACCOUNT-DELETION-SETUP.md`, `docs/UX-FLOWS.md`
- Developer notes: Migrations 028–029 are applied and recorded on the approved disposable Supabase project. No deletion requests existed when migration 029 was applied. Both Edge Functions are deployed. A random 256-bit worker secret is configured in Function secrets and Vault; Vault also contains the project URL and public anon key. Cron job 1 was removed after the public queue grant was confirmed; no worker schedule is currently active.
- QA results: `npm run build` and `git diff --check` passed; Vite retains the existing oversized initial-chunk warning. The rollback-wrapped remote pgTAP run passed all 32 assertions and left no fixtures. The worker returned 401 for an invalid secret and 200 with zero claimed/completed/failed requests for the configured secret. Before removal, cron job 1 ran successfully and its matching `pg_net` response was HTTP 200 with zero claimed/completed/failed requests. Migration 029 is recorded, the cancel RPC is absent, and the post-unschedule check found no pending, failed, or processing requests. No deletion was performed. `net.http_request_queue` retains a `PUBLIC SELECT` grant: revocation through the current `postgres` role did not change it because the grant is owned by `supabase_admin`. `npm run test:db` cannot connect to local Postgres at `127.0.0.1:54322`; Deno is unavailable for Edge Function type-check/runtime validation.
- Unresolved items: Choose and configure a safe automatic scheduler before accepting deletion requests; without it, locked accounts will remain pending until the worker is invoked manually. Deploy the updated frontend when authorized, and exercise storage cleanup, Auth deletion, and retry behavior using disposable fixtures. Verify mobile/keyboard UX.

## Feature: Discover popular and trending hangouts
- Status: In QA
- Goal: Show the five most-pinned places and five places with the most new pins in the last seven days at the top of Discover.
- Assumptions: Counts are distinct active profiles; existing `profile_places.created_at` timestamps define new pins. Rankings are global and expose counts only.
- Acceptance criteria:
  - [x] Popular and trending lists are limited to five and use active accounts only.
  - [x] Trending counts pins created in the last seven days.
  - [x] Ranked-place names are informational; a separate action pins the place to the signed-in user's profile.
  - [x] Already-pinned places and the five-place limit are handled without duplicates.
  - [ ] Run ranking database tests against the local Supabase stack.
- Files: `src/components/Discovery.tsx`, `src/components/Places.tsx`, `src/lib/profilePlaces.ts`, `src/styles.css`, `supabase/migrations/021_discover_hangout_rankings.sql`, `supabase/tests/database/place_rankings.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: The existing place-pin timestamp supports the requested seven-day window; the new migration adds only a read-only aggregate RPC. The migration has not been applied.
- QA results: `npm run build` and `git diff --check` passed. `npm run test:db` could not connect because local Postgres at `127.0.0.1:54322` is unavailable; the ranking database tests remain unverified.

## Feature: Featured hangout promo on Discover
- Status: In QA
- Goal: Show one admin-configurable featured hangout and pair-focused promo between the Popular and Trending sections.
- Acceptance criteria:
  - [x] Discover renders Popular, Featured, and Trending in that order, with a responsive photo placeholder.
  - [x] Admins can edit the venue, promo copy, terms, optional HTTPS photo and call-to-action, demo-only marker, and publish state.
  - [x] The Featured Hangout defaults to hidden and admins can make it visible with the Publish on Discover control.
  - [x] The published Solaire Pasay sample is clearly labeled as a demo and not redeemable or venue-affiliated.
  - [x] Admins select a catalog place; the featured card links to its OpenStreetMap element and pins that same place to the signed-in user's profile.
  - [x] Featured pin controls show already-pinned, pinning, five-place-limit, and error states.
  - [x] Draft content is hidden from Discover, and database functions enforce admin-only configuration access.
  - [ ] Run featured-hangout pgTAP authorization, place association, and publish-state tests against local Supabase.
- Files: `src/components/Discovery.tsx`, `src/components/AdminDashboard.tsx`, `src/components/FeaturedHangoutCard.tsx`, `src/styles.css`, `supabase/migrations/023_featured_hangout.sql`, `supabase/migrations/024_featured_hangout_place_link.sql`, `supabase/migrations/031_featured_hangout_hidden_default.sql`, `supabase/tests/database/featured_hangout.test.sql`, `docs/UX-FLOWS.md`
- Developer notes: The initial promo is explicitly demo-only. No real discount, package, venue benefit, or partnership is claimed. Migration 023 was applied by the user with the original nine-argument save function; migration 024 upgrades it to the place-linked function without editing the applied migration. Migration 031 was applied and records migration 031 as applied; it sets the existing single Featured Hangout and fresh Solaire seed to hidden.
- QA results: `npm run build` and `git diff --check` passed; the build retains Vite's existing large-chunk warning. Remote verification confirmed `is_published=false` for the live Featured Hangout and migration 031 is recorded. The local public page and authenticated Discover/admin states were not visually verified. Docker is unavailable for the pgTAP runner.

## Feature: Discover invite sharing
- Status: In QA
- Goal: Let signed-in users share HangOut's public marketing homepage from the bottom of Discover.
- Acceptance criteria:
  - [x] Share only the public `/` destination, without profile data or signed-in Discover content.
  - [x] Offer the device share sheet when supported, copy link, WhatsApp, Facebook, X, and email.
  - [x] Show accessible copy success/error and share-sheet error states; do not treat cancellation as an error.
  - [x] Use responsive, keyboard-accessible controls with at least 44px touch targets.
  - [x] Defer a direct Messenger button; Messenger may be available from the device share sheet.
  - [ ] Verify rendered behavior at narrow mobile, tablet, and desktop widths.
- Files: `src/components/Discovery.tsx`, `src/components/DiscoveryShare.tsx`, `src/styles.css`, `docs/UX-FLOWS.md`
- Developer notes: Share URLs are static public destinations; no backend changes or new dependencies are required.
- QA results: `npm run build` and `git diff --check` passed. The authenticated Discover panel and its responsive layout were not visually verified because no signed-in test session was available.

## Completed features

### Match compatibility percentage
- Status: Done
- Goal: Show the existing compatibility estimate as plain text beside the shared place in the active chat header only, not the left match list.
- Files: `src/components/MatchesChat.tsx`, `docs/DESIGN-SYSTEM.md`, `docs/UX-FLOWS.md`
- QA results: `npm run build`, `npm run test:compatibility`, and `git diff --check` passed. The build retains the existing oversized initial-chunk warning.

### Profile photo gallery
- Status: Done
- Goal: Match profile photo previews to Discover card sizing, unify photo uploads, and allow choosing an extra photo as the default.
- Acceptance criteria:
  - [x] Main photo uses the Discover card's 1.08:1 crop; extra photos use the Discover thumbnail dimensions.
  - [x] Primary and extra photo controls share one profile photos section.
  - [x] Selecting an extra photo as default keeps the former default in the gallery.
  - [x] Photo storage cleanup follows each photo's URL so changing defaults cannot delete or overwrite the wrong image.
- Files: `src/components/ProfileEditor.tsx`, `src/styles.css`
- QA results: Local TypeScript build and Vite production build passed. `git diff --check` passed. npm's global launcher is missing required modules; local binaries were used for validation.

## Feature: Chat emoji picker
- Status: Implemented
- Goal: Let users insert predefined emojis into chat messages without leaving the composer.
- Acceptance criteria:
  - [x] Add an accessible emoji button beside the message Send button.
  - [x] Insert emojis at the input cursor position and restore cursor focus.
  - [x] Close the picker after insertion or outside/Escape dismissal.
  - [x] Respect the 1,000-character message limit and existing busy states.
  - [x] Provide 44px emoji and toggle targets with responsive styling.
- Files: `src/components/MatchesChat.tsx`, `src/styles.css`, `docs/UX-FLOWS.md`
- QA results: `npm run typecheck`, `npm run build`, and `git diff --check` passed. Build retains the existing oversized initial-chunk warning.

## Feature: 20 daily discovery actions
- Status: Implemented in source; database migration and pgTAP verification pending
- Goal: Apply one combined daily limit of 20 to both Not now and Interested.
- Acceptance criteria:
  - [x] The 20-action counter uses UTC calendar-day boundaries.
  - [x] Both discovery choices consume the same server-enforced counter.
  - [x] Repeated decisions on the same target do not consume another action.
  - [x] Discovery UI displays remaining actions and disables both actions at zero.
  - [x] Direct authenticated swipe inserts are revoked.
  - [ ] Apply migration 035 and run its pgTAP test against the local or disposable Supabase project.
- Files: `src/components/Discovery.tsx`, `src/styles.css`, `supabase/migrations/035_daily_swipe_limit.sql`, `supabase/tests/database/daily_swipe_limit.test.sql`, `docs/UX-FLOWS.md`
- QA results: `npm run typecheck`, `npm run build`, and `git diff --check` passed.

## Feature: Discovery interest chip icons
- Status: Implemented
- Goal: Add recognizable icons to predefined HangOut interests and a generic Sparkles icon to custom interests.
- Acceptance criteria:
  - [x] Discovery cards and profile dialogs share one icon helper.
  - [x] Predefined personalities use matching Lucide icons.
  - [x] Custom personalities use a generic Sparkles icon.
  - [x] Icons are decorative and do not change accessible chip names.
  - [x] Chip layout remains compact and responsive.
- Files: `src/components/ProfileDialog.tsx`, `src/components/Discovery.tsx`, `src/styles.css`, `docs/UX-FLOWS.md`
- QA results: `npm run typecheck`, `npm run build`, and `git diff --check` passed.
