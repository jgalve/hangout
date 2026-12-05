begin;

create extension if not exists pgtap with schema extensions;
select extensions.plan(5);

insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('11111111-1111-4111-8111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'swipe-limit-user@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());

insert into public.profiles (id, first_name, birth_date, account_active)
values ('11111111-1111-4111-8111-111111111111', 'Swipe User', '1995-01-01', true)
on conflict (id) do update set first_name = excluded.first_name, account_active = true;

do $$
declare
  target_id uuid;
begin
  for target_id in
    select ('00000000-0000-4000-8000-' || lpad(target_number::text, 12, '0'))::uuid
    from generate_series(1, 21) target_number
  loop
    insert into auth.users (
      id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at
    ) values (
      target_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
      'swipe-target-' || target_id::text || '@example.test', '', now(),
      '{"provider":"email","providers":["email"]}', '{}', now(), now()
    );
    insert into public.profiles (id, first_name, birth_date, account_active)
    values (target_id, 'Target', '1995-01-01', true)
    on conflict (id) do update set account_active = true;
  end loop;
end;
$$;

set local role authenticated;
set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

select extensions.is(
  (select remaining_count from public.get_swipe_daily_status()),
  20,
  'new users start with 20 daily actions'
);

do $$
declare
  target_id uuid;
begin
  for target_id in
    select ('00000000-0000-4000-8000-' || lpad(target_number::text, 12, '0'))::uuid
    from generate_series(1, 20) target_number
  loop
    perform public.record_swipe(target_id, 'pass');
  end loop;
end;
$$;

select extensions.is(
  (select remaining_count from public.get_swipe_daily_status()),
  0,
  '20 combined actions exhaust the daily limit'
);

select extensions.throws_ok(
  $$insert into public.swipes (swiper_id, target_id, decision)
    values (
      auth.uid(),
      '00000000-0000-4000-8000-000000000016',
      'pass'
    )$$,
  '42501',
  null,
  'clients cannot bypass the limit with direct swipe inserts'
);

select extensions.is(
  public.record_swipe('00000000-0000-4000-8000-000000000015', 'like'),
  null::uuid,
  'an existing target can change its decision without adding an action'
);

select extensions.throws_ok(
  format(
    'select public.record_swipe(%L, %L)',
    '00000000-0000-4000-8000-000000000021',
    'like'
  )::text,
  'P0001',
  null,
  'the 21st unique action is rejected'
);

select * from extensions.finish();
rollback;
