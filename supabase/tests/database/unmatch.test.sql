begin;

create extension if not exists pgtap with schema extensions;
select extensions.plan(23);

insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('11111111-1111-4111-8111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'unmatch-a@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Alpha"}', now(), now()),
  ('22222222-2222-4222-8222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'unmatch-b@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Bravo"}', now(), now()),
  ('33333333-3333-4333-8333-333333333333', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'unmatch-c@example.test', '', now(), '{"provider":"email","providers":["email"]}', '{"first_name":"Charlie"}', now(), now());

update public.profiles
set birth_date = date '1990-01-01',
    photo_url = 'https://example.test/bravo.jpg',
    hangout_personality = array['Coffee', 'Explore', 'Foodie']::text[]
where id = '22222222-2222-4222-8222-222222222222';

update public.profiles
set hangout_personality = array['Coffee', 'Explore', 'Foodie']::text[]
where id = '11111111-1111-4111-8111-111111111111';

insert into public.places (id, osm_type, osm_id, name, display_name, lat, lon)
values ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 'node', 'unmatch-test', 'Test cafe', 'Test cafe', 14.55, 121.02);

insert into public.profile_places (profile_id, place_id, position)
values
  ('11111111-1111-4111-8111-111111111111', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 1),
  ('22222222-2222-4222-8222-222222222222', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 1);

insert into public.swipes (swiper_id, target_id, decision)
values
  ('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', 'like'),
  ('22222222-2222-4222-8222-222222222222', '11111111-1111-4111-8111-111111111111', 'like');

insert into public.matches (id, user_low, user_high, shared_place_id)
values (
  '44444444-4444-4444-8444-444444444444',
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222',
  'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'
);

insert into public.messages (match_id, sender_id, body)
values ('44444444-4444-4444-8444-444444444444', '11111111-1111-4111-8111-111111111111', 'Retained safety history');

insert into public.meetup_proposals (id, match_id, proposer_id, place_id, proposed_for)
values (
  '55555555-5555-4555-8555-555555555555',
  '44444444-4444-4444-8444-444444444444',
  '11111111-1111-4111-8111-111111111111',
  'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
  now() + interval '1 day'
);

set local role authenticated;
set local request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
select extensions.throws_ok(
  $$select public.unmatch('44444444-4444-4444-8444-444444444444')$$,
  '42501', null, 'a nonparticipant cannot unmatch'
);

set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';
select public.submit_report(
  '22222222-2222-4222-8222-222222222222',
  '44444444-4444-4444-8444-444444444444',
  'other'
);

select extensions.lives_ok(
  $$select public.unmatch('44444444-4444-4444-8444-444444444444')$$,
  'a participant can unmatch'
);

select extensions.is(
  (select count(*) from public.list_matches()),
  0::bigint,
  'the ended match is removed from the active match list'
);

select extensions.is(
  (select count(*) from public.matches where id = '44444444-4444-4444-8444-444444444444'),
  1::bigint,
  'participants can read the ended-match status for realtime updates'
);

select extensions.is(
  (select count(*) from public.get_match_profile('44444444-4444-4444-8444-444444444444')),
  0::bigint,
  'the ended match cannot retrieve its former profile'
);

select extensions.is(
  (select count(*) from public.get_match_social_links('44444444-4444-4444-8444-444444444444')),
  0::bigint,
  'the ended match cannot retrieve former social links'
);

select extensions.is(
  (select count(*) from public.messages where match_id = '44444444-4444-4444-8444-444444444444'),
  0::bigint,
  'participants cannot read the ended chat history'
);

select extensions.throws_ok(
  $$insert into public.messages (match_id, sender_id, body)
    values ('44444444-4444-4444-8444-444444444444', auth.uid(), 'A new message')$$,
  '42501', null, 'participants cannot send messages after unmatching'
);

select extensions.is(
  (select count(*) from public.meetup_proposals where match_id = '44444444-4444-4444-8444-444444444444'),
  0::bigint,
  'participants cannot read meetups for the ended match'
);

select extensions.throws_ok(
  $$insert into public.meetup_proposals (match_id, proposer_id, place_id, proposed_for)
    values (
      '44444444-4444-4444-8444-444444444444',
      auth.uid(),
      'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
      now() + interval '2 days'
    )$$,
  '42501', null, 'participants cannot create meetups after unmatching'
);

select extensions.is(
  (select count(*) from public.swipes
   where swiper_id = auth.uid() and target_id = '22222222-2222-4222-8222-222222222222'),
  0::bigint,
  'the caller swipe is cleared to permit rediscovery'
);

select extensions.is(
  (select count(*) from public.swipes
   where swiper_id = '22222222-2222-4222-8222-222222222222'
     and target_id = auth.uid()),
  0::bigint,
  'the other participant swipe is cleared to permit rediscovery'
);

select extensions.ok(
  exists (
    select 1
    from public.discover_candidates()
    where id = '22222222-2222-4222-8222-222222222222'
  ),
  'the former match can appear in Discover again'
);

select extensions.is(
  (select public.record_swipe('22222222-2222-4222-8222-222222222222', 'like')),
  null::uuid,
  'the first new like does not reactivate the old match'
);

set local request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';
select extensions.isnt(
  (select public.record_swipe('11111111-1111-4111-8111-111111111111', 'like')),
  '44444444-4444-4444-8444-444444444444'::uuid,
  'a later mutual like creates a new match id'
);

select extensions.is(
  (select count(*) from public.messages m
   join public.matches matched on matched.id = m.match_id
   where matched.user_low = '11111111-1111-4111-8111-111111111111'
     and matched.user_high = '22222222-2222-4222-8222-222222222222'
     and matched.ended_at is null),
  0::bigint,
  'the fresh match has no old chat history'
);

set local request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';
select extensions.lives_ok(
  $$select public.unmatch((
    select id from public.matches
    where user_low = '11111111-1111-4111-8111-111111111111'
      and user_high = '22222222-2222-4222-8222-222222222222'
      and ended_at is null
  ))$$,
  'the rematched pair can end its fresh match independently'
);

insert into public.blocks (blocker_id, blocked_id)
values (auth.uid(), '22222222-2222-4222-8222-222222222222');

select extensions.ok(
  not exists (
    select 1
    from public.discover_candidates()
    where id = '22222222-2222-4222-8222-222222222222'
  ),
  'a block prevents rediscovery after unmatching'
);

select extensions.throws_ok(
  $$select public.record_swipe('22222222-2222-4222-8222-222222222222', 'like')$$,
  'P0001', 'Invalid swipe target', 'a block prevents a later rematch'
);

reset role;
select extensions.ok(
  exists (
    select 1 from public.matches
    where id = '44444444-4444-4444-8444-444444444444'
      and ended_at is not null
      and ended_by = '11111111-1111-4111-8111-111111111111'
  ),
  'the old match and unmatching actor are retained'
);

select extensions.is(
  (select count(*) from public.messages where match_id = '44444444-4444-4444-8444-444444444444'),
  1::bigint,
  'the old message remains in retained safety history'
);

select extensions.is(
  (select count(*) from public.meetup_proposals where match_id = '44444444-4444-4444-8444-444444444444'),
  1::bigint,
  'the old meetup remains associated with the retained match'
);

select extensions.is(
  (select count(*) from public.reports where match_id = '44444444-4444-4444-8444-444444444444'),
  1::bigint,
  'the report remains associated with the retained match'
);

select * from extensions.finish();
rollback;
