begin;

create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('11111111-1111-4111-8111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'place-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Alpha"}', now(), now()),
  ('22222222-2222-4222-8222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'place-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Bravo"}', now(), now());

update public.profiles set account_active = false
where id = '22222222-2222-4222-8222-222222222222';

select extensions.ok(
  not has_table_privilege('authenticated', 'public.places', 'INSERT'),
  'authenticated users cannot insert places directly'
);
select extensions.ok(
  not has_table_privilege('authenticated', 'public.places', 'UPDATE'),
  'authenticated users cannot update places directly'
);
select extensions.ok(
  not has_function_privilege('anon', 'public.get_or_create_place(text,text,text,text,text,text,double precision,double precision)', 'EXECUTE'),
  'anonymous users cannot create place catalog rows'
);

set local role authenticated;
set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

select set_config(
  'test.place_id',
  public.get_or_create_place(
    'geoapify',
    'place-security-test',
    'node',
    '12345',
    'Security Cafe',
    'Security Cafe, Makati',
    14.55,
    121.02
  )::text,
  true
);
select extensions.is(
  current_setting('test.place_id')::uuid,
  (select id from public.places where provider = 'geoapify' and provider_place_id = 'place-security-test'),
  'active user can create a validated place through the RPC'
);

select extensions.is(
  public.get_or_create_place(
    'geoapify',
    'place-security-test',
    'node',
    '12345',
    'Security Cafe',
    'Security Cafe, Makati',
    14.55,
    121.02
  ),
  current_setting('test.place_id')::uuid,
  'repeated place requests return the canonical place'
);

select extensions.is(
  (select name from public.places where provider = 'geoapify' and provider_place_id = 'place-security-test'),
  'Security Cafe',
  'repeated requests do not rename a shared place'
);

select extensions.throws_ok(
  $$select public.get_or_create_place('geoapify','bad-coordinates','node','123','Bad Place','Bad Place',91,121)$$,
  'P0001',
  null,
  'RPC rejects invalid coordinates'
);

select extensions.throws_ok(
  $$select public.get_or_create_place('openstreetmap','wrong-id','node','123','OSM Place','OSM Place',14.55,121.02)$$,
  'P0001',
  null,
  'RPC rejects inconsistent OpenStreetMap identities'
);

set local request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';
select extensions.throws_ok(
  $$select public.get_or_create_place('geoapify','inactive-place','node','456','Inactive Place','Inactive Place',14.55,121.02)$$,
  '42501',
  null,
  'inactive users cannot create place catalog rows'
);

select * from extensions.finish();
rollback;
