begin;

create extension if not exists pgtap with schema extensions;
select extensions.plan(10);

insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('11111111-1111-4111-8111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'notice-admin@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Admin"}', now(), now()),
  ('22222222-2222-4222-8222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'notice-member@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Member"}', now(), now()),
  ('33333333-3333-4333-8333-333333333333', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'notice-inactive@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Inactive"}', now(), now());

insert into public.moderator_roles (user_id, role, granted_by)
values ('11111111-1111-4111-8111-111111111111', 'admin', '11111111-1111-4111-8111-111111111111');

update public.profiles
set account_active = false
where id = '33333333-3333-4333-8333-333333333333';

update public.site_notice_settings
set notice_title = 'Test notice',
    notice_message = 'This is a test notice.',
    is_visible = false;

select extensions.is(
  (select column_default
   from information_schema.columns
   where table_schema = 'public'
     and table_name = 'site_notice_settings'
     and column_name = 'is_visible'),
  'false',
  'site notice visibility defaults to hidden'
);
select extensions.ok(
  not has_table_privilege('authenticated', 'public.site_notice_settings', 'SELECT'),
  'authenticated users cannot read notice configuration directly'
);
select extensions.ok(
  not has_function_privilege('anon', 'public.get_site_notice()', 'EXECUTE'),
  'anonymous users cannot read the site notice'
);

set local role authenticated;
set local request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

select extensions.is(
  (select count(*) from public.get_site_notice()),
  0::bigint,
  'hidden notice is not returned to signed-in users'
);
select extensions.throws_ok(
  $$select * from public.admin_get_site_notice()$$,
  '42501', null,
  'non-admin users cannot read notice configuration'
);
select extensions.throws_ok(
  $$select public.admin_save_site_notice('Title', 'Message', true)$$,
  '42501', null,
  'non-admin users cannot edit notice configuration'
);

set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';
select public.admin_save_site_notice('Important update', 'Please read this update.', true);
select extensions.is(
  (select notice_title from public.get_site_notice()),
  'Important update',
  'active users can read the notice when an admin enables visibility'
);

set local request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
select extensions.is(
  (select count(*) from public.get_site_notice()),
  0::bigint,
  'inactive users cannot read the notice'
);

set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';
select extensions.throws_ok(
  $$select public.admin_save_site_notice('', 'Message', true)$$,
  'P0001', null,
  'admins cannot save an empty notice heading'
);
select public.admin_save_site_notice('Important update', 'Please read this update.', false);
select extensions.is(
  (select count(*) from public.get_site_notice()),
  0::bigint,
  'admin can hide the notice'
);

select * from extensions.finish();
rollback;
