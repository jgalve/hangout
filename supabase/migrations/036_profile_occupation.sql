alter table public.profiles
  add column if not exists occupation text;

alter table public.profiles
  drop constraint if exists profiles_occupation_length;

alter table public.profiles
  add constraint profiles_occupation_length check (
    occupation is null or char_length(occupation) <= 50
  );

drop function if exists public.discover_candidates(int);
drop function if exists public.discover_candidates_before_admin(int);
drop function if exists public.get_match_profile(uuid);

create function public.discover_candidates_before_admin(limit_count int default 20)
returns table(
  id uuid,
  first_name text,
  bio text,
  occupation text,
  photo_url text,
  hangout_personality text[],
  additional_photo_urls text[],
  dating_intention text,
  gender_identity text,
  gender_identity_detail text,
  age integer,
  zodiac_sign text,
  shared_places jsonb
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    p.id,
    p.first_name,
    p.bio,
    p.occupation,
    p.photo_url,
    p.hangout_personality,
    p.additional_photo_urls,
    p.dating_intention,
    p.gender_identity,
    p.gender_identity_detail,
    extract(year from age(current_date, p.birth_date))::integer,
    case
      when (extract(month from p.birth_date) = 1 and extract(day from p.birth_date) >= 20)
        or (extract(month from p.birth_date) = 2 and extract(day from p.birth_date) <= 18) then 'Aquarius'
      when (extract(month from p.birth_date) = 2 and extract(day from p.birth_date) >= 19)
        or (extract(month from p.birth_date) = 3 and extract(day from p.birth_date) <= 20) then 'Pisces'
      when (extract(month from p.birth_date) = 3 and extract(day from p.birth_date) >= 21)
        or (extract(month from p.birth_date) = 4 and extract(day from p.birth_date) <= 20) then 'Aries'
      when (extract(month from p.birth_date) = 4 and extract(day from p.birth_date) >= 21)
        or (extract(month from p.birth_date) = 5 and extract(day from p.birth_date) <= 20) then 'Taurus'
      when (extract(month from p.birth_date) = 5 and extract(day from p.birth_date) >= 21)
        or (extract(month from p.birth_date) = 6 and extract(day from p.birth_date) <= 20) then 'Gemini'
      when (extract(month from p.birth_date) = 6 and extract(day from p.birth_date) >= 21)
        or (extract(month from p.birth_date) = 7 and extract(day from p.birth_date) <= 22) then 'Cancer'
      when (extract(month from p.birth_date) = 7 and extract(day from p.birth_date) >= 23)
        or (extract(month from p.birth_date) = 8 and extract(day from p.birth_date) <= 22) then 'Leo'
      when (extract(month from p.birth_date) = 8 and extract(day from p.birth_date) >= 23)
        or (extract(month from p.birth_date) = 9 and extract(day from p.birth_date) <= 22) then 'Virgo'
      when (extract(month from p.birth_date) = 9 and extract(day from p.birth_date) >= 23)
        or (extract(month from p.birth_date) = 10 and extract(day from p.birth_date) <= 22) then 'Libra'
      when (extract(month from p.birth_date) = 10 and extract(day from p.birth_date) >= 23)
        or (extract(month from p.birth_date) = 11 and extract(day from p.birth_date) <= 21) then 'Scorpio'
      when (extract(month from p.birth_date) = 11 and extract(day from p.birth_date) >= 22)
        or (extract(month from p.birth_date) = 12 and extract(day from p.birth_date) <= 21) then 'Sagittarius'
      else 'Capricorn'
    end,
    (
      select jsonb_agg(
        jsonb_build_object(
          'id', pl.id,
          'name', pl.name,
          'story', theirs.place_story
        )
        order by mine.position
      )
      from public.profile_places theirs
      join public.profile_places mine
        on mine.place_id = theirs.place_id
       and mine.profile_id = viewer.id
      join public.places pl on pl.id = mine.place_id
      where theirs.profile_id = p.id
    )
  from public.profiles p
  join public.profiles viewer on viewer.id = auth.uid()
  where p.id <> viewer.id
    and p.birth_date is not null
    and p.photo_url is not null
    and cardinality(p.hangout_personality) between 3 and 8
    and cardinality(viewer.hangout_personality) between 3 and 8
    and exists (
      select 1
      from public.profile_places theirs
      join public.profile_places mine
        on mine.place_id = theirs.place_id
       and mine.profile_id = viewer.id
      where theirs.profile_id = p.id
    )
    and (
      viewer.open_to_all_genders
      or p.gender_identity is null
      or p.gender_identity = any(viewer.interested_in_genders)
    )
    and (
      p.open_to_all_genders
      or viewer.gender_identity is null
      or viewer.gender_identity = any(p.interested_in_genders)
    )
    and not exists (
      select 1
      from public.swipes s
      where s.swiper_id = viewer.id and s.target_id = p.id
    )
    and not public.is_blocked(viewer.id, p.id)
  order by (
    select count(*)
    from public.profile_places theirs
    join public.profile_places mine
      on mine.place_id = theirs.place_id
     and mine.profile_id = viewer.id
    where theirs.profile_id = p.id
  ) desc, p.created_at desc
  limit greatest(1, least(limit_count, 50));
$$;

alter function public.discover_candidates_before_admin(int) owner to postgres;
alter function public.discover_candidates_before_admin(int) set search_path = public, pg_temp;
revoke all on function public.discover_candidates_before_admin(int) from public, anon, authenticated;

create function public.discover_candidates(limit_count int default 20)
returns table(
  id uuid,
  first_name text,
  bio text,
  occupation text,
  photo_url text,
  hangout_personality text[],
  custom_hangout_personality text,
  additional_photo_urls text[],
  dating_intention text,
  gender_identity text,
  gender_identity_detail text,
  age integer,
  zodiac_sign text,
  shared_places jsonb,
  is_verified boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    candidates.id,
    candidates.first_name,
    candidates.bio,
    candidates.occupation,
    candidates.photo_url,
    candidates.hangout_personality,
    p.custom_hangout_personality,
    candidates.additional_photo_urls,
    candidates.dating_intention,
    candidates.gender_identity,
    candidates.gender_identity_detail,
    candidates.age,
    candidates.zodiac_sign,
    candidates.shared_places,
    exists (
      select 1
      from public.identity_verification_requests v
      where v.user_id = candidates.id
        and v.status = 'verified'
        and v.storage_path is null
    )
  from public.discover_candidates_before_admin(limit_count) candidates
  join public.profiles p on p.id = candidates.id
  where public.is_account_active()
    and p.account_active;
$$;

alter function public.discover_candidates(int) owner to postgres;
alter function public.discover_candidates(int) set search_path = public, pg_temp;
revoke all on function public.discover_candidates(int) from public, anon;
grant execute on function public.discover_candidates(int) to authenticated;

create function public.get_match_profile(match_uuid uuid)
returns table(
  id uuid,
  first_name text,
  age integer,
  zodiac_sign text,
  bio text,
  occupation text,
  photo_url text,
  hangout_personality text[],
  custom_hangout_personality text,
  additional_photo_urls text[],
  dating_intention text,
  gender_identity text,
  gender_identity_detail text,
  shared_places jsonb,
  is_verified boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    other_profile.id,
    other_profile.first_name,
    case
      when other_profile.birth_date is not null
        then extract(year from age(current_date, other_profile.birth_date))::integer
    end,
    case when other_profile.birth_date is null then null else case
      when (extract(month from other_profile.birth_date) = 1 and extract(day from other_profile.birth_date) >= 20)
        or (extract(month from other_profile.birth_date) = 2 and extract(day from other_profile.birth_date) <= 18) then 'Aquarius'
      when (extract(month from other_profile.birth_date) = 2 and extract(day from other_profile.birth_date) >= 19)
        or (extract(month from other_profile.birth_date) = 3 and extract(day from other_profile.birth_date) <= 20) then 'Pisces'
      when (extract(month from other_profile.birth_date) = 3 and extract(day from other_profile.birth_date) >= 21)
        or (extract(month from other_profile.birth_date) = 4 and extract(day from other_profile.birth_date) <= 20) then 'Aries'
      when (extract(month from other_profile.birth_date) = 4 and extract(day from other_profile.birth_date) >= 21)
        or (extract(month from other_profile.birth_date) = 5 and extract(day from other_profile.birth_date) <= 20) then 'Taurus'
      when (extract(month from other_profile.birth_date) = 5 and extract(day from other_profile.birth_date) >= 21)
        or (extract(month from other_profile.birth_date) = 6 and extract(day from other_profile.birth_date) <= 20) then 'Gemini'
      when (extract(month from other_profile.birth_date) = 6 and extract(day from other_profile.birth_date) >= 21)
        or (extract(month from other_profile.birth_date) = 7 and extract(day from other_profile.birth_date) <= 22) then 'Cancer'
      when (extract(month from other_profile.birth_date) = 7 and extract(day from other_profile.birth_date) >= 23)
        or (extract(month from other_profile.birth_date) = 8 and extract(day from other_profile.birth_date) <= 22) then 'Leo'
      when (extract(month from other_profile.birth_date) = 8 and extract(day from other_profile.birth_date) >= 23)
        or (extract(month from other_profile.birth_date) = 9 and extract(day from other_profile.birth_date) <= 22) then 'Virgo'
      when (extract(month from other_profile.birth_date) = 9 and extract(day from other_profile.birth_date) >= 23)
        or (extract(month from other_profile.birth_date) = 10 and extract(day from other_profile.birth_date) <= 21) then 'Libra'
      when (extract(month from other_profile.birth_date) = 10 and extract(day from other_profile.birth_date) >= 23)
        or (extract(month from other_profile.birth_date) = 11 and extract(day from other_profile.birth_date) <= 21) then 'Scorpio'
      when (extract(month from other_profile.birth_date) = 11 and extract(day from other_profile.birth_date) >= 22)
        or (extract(month from other_profile.birth_date) = 12 and extract(day from other_profile.birth_date) <= 21) then 'Sagittarius'
      else 'Capricorn'
    end end,
    other_profile.bio,
    other_profile.occupation,
    other_profile.photo_url,
    other_profile.hangout_personality,
    other_profile.custom_hangout_personality,
    other_profile.additional_photo_urls,
    other_profile.dating_intention,
    other_profile.gender_identity,
    other_profile.gender_identity_detail,
    coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', place.id,
          'name', place.name,
          'story', other_place.place_story
        )
        order by viewer_place.position
      )
      from public.profile_places other_place
      join public.profile_places viewer_place
        on viewer_place.place_id = other_place.place_id
       and viewer_place.profile_id = auth.uid()
      join public.places place on place.id = viewer_place.place_id
      where other_place.profile_id = other_profile.id
    ), '[]'::jsonb),
    exists (
      select 1
      from public.identity_verification_requests verification
      where verification.user_id = other_profile.id
        and verification.status = 'verified'
        and verification.storage_path is null
    )
  from public.matches matched
  join public.profiles other_profile
    on other_profile.id = case
      when matched.user_low = auth.uid() then matched.user_high
      else matched.user_low
    end
  where matched.id = match_uuid
    and matched.ended_at is null
    and auth.uid() in (matched.user_low, matched.user_high)
    and public.is_account_active()
    and other_profile.account_active
    and not public.is_blocked(matched.user_low, matched.user_high);
$$;

alter function public.get_match_profile(uuid) owner to postgres;
alter function public.get_match_profile(uuid) set search_path = public, pg_temp;
revoke all on function public.get_match_profile(uuid) from public, anon;
grant execute on function public.get_match_profile(uuid) to authenticated;
