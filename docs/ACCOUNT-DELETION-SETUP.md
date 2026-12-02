# Self-serve account deletion setup

The deletion flow is not automatically applied or scheduled by this repository. Before enabling it, review the migrations and functions, verify the existing migration history, and test the complete lifecycle in a non-production project.

## What the flow does

- A recent sign-in (within 15 minutes) is required to request deletion.
- The request immediately sets `profiles.account_active` to `false`, blocking normal app access. There is no cancellation period; the request is eligible for the worker immediately.
- A scheduled Edge Function worker claims due requests, removes all objects under the user's ID in the `profile-photos` and `identity-documents` buckets, anonymizes retained safety evidence, deletes the Supabase Auth user, and records completion.
- Failures are retained and retried with backoff. A worker claim that is interrupted can be reclaimed after its lease expires.
- Ordinary profile, match, chat, meetup, verification, and storage data are deleted by the Auth/profile cascades and explicit storage cleanup. Reports, selected report evidence, moderation actions, moderation audit rows, and anonymized account-status audit history are retained as described in migration 028.

## Apply the database migration

1. Confirm migrations through `028_self_serve_account_deletion.sql` have been applied and that the linked project's migration history is accurate.
2. Review `supabase/migrations/029_immediate_account_deletion.sql`, back up the target database, and run the project's normal reviewed migration process. This migration removes the cancellation RPC and makes existing pending/failed requests immediately due; verify the target project and request counts before applying it.
3. For Supabase CLI workflows, inspect `supabase migration list --project-ref <PROJECT_REF>` and `supabase db push --dry-run --project-ref <PROJECT_REF>` first; apply only when the dry run shows exactly the expected migration and the operator explicitly approves the change.
4. Verify that migration 029 is recorded as applied before deploying the updated `account-deletion` function.

The migration does not create a cron schedule or delete any user data by itself.

## Deploy the Edge Functions

Link the CLI to the intended Supabase project, verify the project reference, then deploy:

```sh
supabase functions deploy account-deletion --project-ref <PROJECT_REF>
supabase functions deploy account-deletion-worker --project-ref <PROJECT_REF>
```

`account-deletion` requires a valid user JWT and a recent sign-in to request deletion. The worker disables platform JWT verification and instead requires the private `x-worker-secret` header. Both functions use `SUPABASE_SERVICE_ROLE_KEY` only in the Edge Function runtime; never add it to Vite variables, browser code, or a committed file.

## Configure the worker secret

1. Generate a high-entropy random secret of at least 32 characters and set it as the Edge Function secret using the Supabase Dashboard's Edge Function secrets UI or an approved secret-management workflow. The required name is `ACCOUNT_DELETION_WORKER_SECRET`.
2. Store the same secret in Supabase Vault under `account_deletion_worker_secret`, the project URL as `account_deletion_project_url`, and the project's public publishable/anon key as `account_deletion_project_apikey`. The public key is only used for API gateway routing; it does not authorize the worker. Prefer the Dashboard's Vault UI or an approved secure provisioning workflow. If entering values in the SQL Editor, be aware that query history may retain the worker secret; do not save or commit completed statements:

```sql
select vault.create_secret('<SUPABASE_PROJECT_URL>', 'account_deletion_project_url');
select vault.create_secret('<PUBLIC_PUBLISHABLE_OR_ANON_KEY>', 'account_deletion_project_apikey');
select vault.create_secret('<SAME_RANDOM_WORKER_SECRET>', 'account_deletion_worker_secret');
```

If a Vault secret already exists, update it using the approved Vault secret-rotation process instead of creating duplicates. Do not put the worker secret in migration files, this guide, shell history, or source control. Restrict Vault and function-secret access to trusted operators.

## Optional scheduled worker

Enable the `pg_cron` and `pg_net` extensions in the Supabase project if they are not already enabled. Only after migration 028, both functions, and all required Function/Vault secrets are verified, an operator may explicitly create a schedule such as this in the SQL Editor:

```sql
select cron.schedule(
  'account-deletion-worker',
  '*/10 * * * *',
  $job$
    select net.http_post(
      url := (
        select decrypted_secret
        from vault.decrypted_secrets
        where name = 'account_deletion_project_url'
      ) || '/functions/v1/account-deletion-worker',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'apikey', (
          select decrypted_secret
          from vault.decrypted_secrets
          where name = 'account_deletion_project_apikey'
        ),
        'x-worker-secret', (
          select decrypted_secret
          from vault.decrypted_secrets
          where name = 'account_deletion_worker_secret'
        )
      ),
      body := '{}'::jsonb
    );
  $job$
);
```

This schedule is an example only; it is not installed automatically. Confirm the returned schedule ID and inspect `cron.job_run_details` after a test run. To remove an explicitly installed schedule, use `cron.unschedule(<JOB_ID>)` after verifying the matching job. Keep the worker secret in Vault and the Edge Function secret synchronized during rotation.

The `apikey` header should use the project's public publishable/anon API key; it is for API gateway routing, not worker authorization. The worker independently requires the private `x-worker-secret`. Supabase's `pg_net` queue stores decrypted request headers until sending; database roles that can read `net.http_request_queue` can therefore see the worker secret. Restrict database login and queue access to trusted operators before enabling this schedule. If that exposure is not acceptable, use a separately approved scheduler that does not place the worker secret in a database request queue.

Verify effective grants on `net.http_request_queue`, including whether `PUBLIC` can select from it. A `REVOKE` command may not remove grants made by a different owner/grantor; check `has_table_privilege` after any ACL change. If broad read access remains, do not assume the queue is private: get explicit operator acceptance of that exposure or use a scheduler that does not queue the secret in Postgres.

## Operational verification

In a disposable project, test: recent-auth request rejection; request and immediate lockout; immediate worker eligibility; absence of the cancellation RPC; worker authorization; object removal from both buckets; retained and anonymized report evidence; moderator queue/actions for a deleted subject; retry after storage/Auth failures; and idempotent completion after Auth deletion has already succeeded. Do not run these destructive lifecycle checks against real user accounts.
