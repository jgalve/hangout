begin;

create extension if not exists pgtap with schema extensions;
select extensions.plan(32);

insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('11111111-1111-4111-8111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'deletion-reporter@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Reporter"}', now(), now()),
  ('22222222-2222-4222-8222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'deletion-subject@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Subject"}', now(), now()),
  ('33333333-3333-4333-8333-333333333333', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'deletion-moderator@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Moderator"}', now(), now());

insert into public.moderator_roles (user_id, role)
values ('33333333-3333-4333-8333-333333333333', 'moderator');

set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

insert into public.reports (id, reporter_id, reported_id, reason, details)
values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222',
  'unsafe',
  'Please preserve this safety report.'
);

insert into public.report_evidence (report_id, reported_profile_snapshot, message_snapshot)
values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '{"first_name":"Subject","bio":"Private profile details","photo_url":"https://example.test/subject.jpg"}',
  '[{"id":7,"sender_id":"22222222-2222-4222-8222-222222222222","body":"Selected safety evidence","created_at":"2026-11-30T12:00:00Z"}]'
);

insert into public.moderation_actions (report_id, moderator_id, reported_id, action, note)
values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '33333333-3333-4333-8333-333333333333',
  '22222222-2222-4222-8222-222222222222',
  'warn',
  'Safety action retained.'
);

select extensions.ok(
  not has_function_privilege('authenticated', 'public.request_account_deletion(uuid)', 'execute'),
  'authenticated clients cannot execute service-only deletion RPCs'
);
select extensions.ok(
  has_function_privilege('service_role', 'public.request_account_deletion(uuid)', 'execute'),
  'the service role can execute the deletion request RPC'
);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
select extensions.throws_ok(
  $$select * from public.request_account_deletion('22222222-2222-4222-8222-222222222222')$$,
  '42501', null, 'authenticated clients cannot request deletion through the RPC directly'
);
reset role;

set local role service_role;
set local request.jwt.claim.role = 'service_role';
select extensions.is(
  (select state from public.request_account_deletion('22222222-2222-4222-8222-222222222222')),
  'pending',
  'service-authorized request starts in pending state'
);
select extensions.is(
  (select account_active from public.profiles where id = '22222222-2222-4222-8222-222222222222'),
  false,
  'request immediately locks app access'
);
select extensions.ok(
  (select scheduled_for >= requested_at
      and scheduled_for <= clock_timestamp()
   from public.account_deletion_requests
   where user_id = '22222222-2222-4222-8222-222222222222' and state = 'pending'),
  'deletion is eligible immediately after the request'
);
select extensions.ok(
  to_regprocedure('public.cancel_account_deletion(uuid)') is null,
  'the cancellation RPC is removed'
);
reset role;
select extensions.throws_ok(
  $$update public.profiles set account_active = true where id = '22222222-2222-4222-8222-222222222222'$$,
  '42501', 'Account deletion is in progress. Access cannot be restored.',
  'pending deletion cannot be bypassed by reactivating the profile'
);
set local role service_role;
set local request.jwt.claim.role = 'service_role';
select extensions.is(
  (select request_id from public.request_account_deletion('22222222-2222-4222-8222-222222222222')),
  (select id from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'pending'),
  'a repeated request reuses the existing pending deletion'
);

reset role;
update public.account_deletion_requests
set scheduled_for = clock_timestamp() - interval '1 minute'
where user_id = '22222222-2222-4222-8222-222222222222' and state = 'pending';
set local role service_role;
set local request.jwt.claim.role = 'service_role';
select public.claim_account_deletions(1);
select extensions.is(
  (select state from public.account_deletion_requests
   where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing'),
  'processing',
  'worker can claim due requests for processing'
);
select extensions.is(
  public.mark_account_deletion_failed(
    (select id from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing'),
    (select claim_token from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing'),
    'Simulated retryable worker failure.'
  ),
  true,
  'worker can record a retryable failure for its active claim'
);
select extensions.is(
  (select state from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'failed'),
  'failed',
  'failed cleanup remains in the retry queue'
);
select extensions.ok(
  (select next_attempt_at > now() from public.account_deletion_requests
   where user_id = '22222222-2222-4222-8222-222222222222' and state = 'failed'),
  'retry is delayed with backoff'
);
reset role;
update public.account_deletion_requests
set next_attempt_at = now() - interval '1 minute'
where user_id = '22222222-2222-4222-8222-222222222222' and state = 'failed';
set local role service_role;
set local request.jwt.claim.role = 'service_role';
select public.claim_account_deletions(1);
select extensions.is(
  (select state from public.account_deletion_requests
   where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing'),
  'processing',
  'worker reclaims a failed request after its retry time'
);
select public.prepare_account_deletion(
  (select id from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing'),
  (select claim_token from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing')
);
select extensions.is(
  public.prepare_account_deletion(
    (select id from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing'),
    (select claim_token from public.account_deletion_requests where user_id = '22222222-2222-4222-8222-222222222222' and state = 'processing')
  ),
  '22222222-2222-4222-8222-222222222222'::uuid,
  'evidence anonymization is safe to retry for the same claim'
);

select extensions.is(
  (select count(*) from public.account_status_events where user_id is null and actor_id is null and reason = 'Account deleted'),
  1::bigint,
  'account status history is retained with user and actor anonymized'
);
select extensions.is(
  (select reported_id from public.reports where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  null::uuid,
  'report remains while deleted subject identity is removed'
);
select extensions.is(
  (select reporter_id from public.reports where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  '11111111-1111-4111-8111-111111111111'::uuid,
  'unrelated report identities are not anonymized'
);
select extensions.is(
  (select reported_profile_snapshot->>'first_name'
   from public.report_evidence where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  'Deleted account',
  'profile snapshot displays a deleted-account label'
);
select extensions.ok(
  (select not (reported_profile_snapshot ? 'bio')
      and not (reported_profile_snapshot ? 'photo_url')
   from public.report_evidence where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  'profile snapshot removes personal profile fields'
);
select extensions.is(
  (select message_snapshot->0->>'sender_id'
   from public.report_evidence where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  null::text,
  'selected evidence no longer contains the deleted sender identifier'
);
select extensions.is(
  (select message_snapshot->0->>'body'
   from public.report_evidence where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  'Selected safety evidence',
  'selected message content remains available for safety review'
);
select extensions.is(
  (select reported_id from public.moderation_actions where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  null::uuid,
  'moderation action survives with deleted subject identity removed'
);
select extensions.ok(
  (select not (details ? 'reported_id') from public.moderation_audit_log),
  'immutable moderation audit permits only anonymization of the deleted subject id'
);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
select extensions.is(
  (select reported_name from public.moderator_report_queue(null, 10) where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  'Deleted account',
  'moderator report queue retains reports and labels deleted subjects'
);
select public.moderate_report('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'reviewing', 'Continue safety review.');
reset role;

select extensions.is(
  (select count(*) from public.moderation_actions where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  2::bigint,
  'moderators can continue the normal report workflow for deleted subjects'
);
select extensions.is(
  (select count(*) from public.report_evidence where report_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  1::bigint,
  'report evidence remains attached to its report'
);

delete from auth.users where id = '22222222-2222-4222-8222-222222222222';
select extensions.is(
  (select user_id from public.account_deletion_requests where state = 'processing'),
  null::uuid,
  'request loses its auth identifier when the Auth user is removed'
);

set local role service_role;
set local request.jwt.claim.role = 'service_role';
select extensions.is(
  public.complete_account_deletion(
    (select id from public.account_deletion_requests where state = 'processing'),
    (select claim_token from public.account_deletion_requests where state = 'processing')
  ),
  true,
  'worker records completion after Auth deletion'
);
select extensions.is(
  (select state from public.account_deletion_requests where completed_at is not null),
  'completed',
  'completed state is durable'
);
select extensions.is(
  (select count(*) from public.moderation_audit_log),
  2::bigint,
  'moderation audit records remain after Auth deletion'
);
select extensions.is(
  (select count(*) from public.reports where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  1::bigint,
  'report remains after Auth deletion'
);

select * from extensions.finish();
rollback;
