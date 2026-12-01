alter table public.matches
  add column ended_at timestamptz,
  add column ended_by uuid,
  add constraint matches_end_actor_check check (
    (ended_at is null and ended_by is null)
    or (ended_at is not null and ended_by is not null)
  );

alter table public.matches
  drop constraint if exists matches_user_low_user_high_key;

create unique index matches_active_pair_uidx
  on public.matches (user_low, user_high)
  where ended_at is null;

create or replace function public.are_matched(match_uuid uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.matches m
    join public.profiles low_profile on low_profile.id = m.user_low
    join public.profiles high_profile on high_profile.id = m.user_high
    where m.id = match_uuid
      and m.ended_at is null
      and auth.uid() in (m.user_low, m.user_high)
      and low_profile.account_active
      and high_profile.account_active
      and not public.is_blocked(m.user_low, m.user_high)
  );
$$;

alter function public.are_matched(uuid) owner to postgres;
alter function public.are_matched(uuid) set search_path = public, pg_temp;
revoke all on function public.are_matched(uuid) from public, anon;
grant execute on function public.are_matched(uuid) to authenticated;

create function public.lock_match_pair_for_block()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  low_id uuid := least(new.blocker_id, new.blocked_id);
  high_id uuid := greatest(new.blocker_id, new.blocked_id);
begin
  perform pg_advisory_xact_lock(hashtext(low_id::text), hashtext(high_id::text));
  return new;
end;
$$;

revoke all on function public.lock_match_pair_for_block() from public, anon, authenticated;

create trigger blocks_serialize_with_match_creation
before insert on public.blocks
for each row execute function public.lock_match_pair_for_block();

create or replace function public.record_swipe(target uuid, choice public.swipe_decision)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  low_id uuid;
  high_id uuid;
  common_place uuid;
  match_id uuid;
begin
  if not public.is_account_active() then
    raise exception 'This account is not available for discovery.';
  end if;
  if target is null or target = auth.uid() then
    raise exception 'Invalid swipe target';
  end if;

  low_id := least(auth.uid(), target);
  high_id := greatest(auth.uid(), target);
  perform pg_advisory_xact_lock(hashtext(low_id::text), hashtext(high_id::text));

  if not public.is_account_active()
    or not exists (
      select 1 from public.profiles p where p.id = target and p.account_active
    ) then
    raise exception 'This account is not available for discovery.';
  end if;
  if public.is_blocked(auth.uid(), target) then
    raise exception 'Invalid swipe target';
  end if;

  insert into public.swipes(swiper_id, target_id, decision)
  values (auth.uid(), target, choice)
  on conflict (swiper_id, target_id)
  do update set decision = excluded.decision, created_at = now();

  if choice = 'like'
    and exists (
      select 1
      from public.swipes
      where swiper_id = target
        and target_id = auth.uid()
        and decision = 'like'
    ) then
    select mine.place_id into common_place
    from public.profile_places mine
    join public.profile_places theirs using (place_id)
    where mine.profile_id = auth.uid()
      and theirs.profile_id = target
    order by mine.position
    limit 1;

    insert into public.matches as current_match (
      user_low, user_high, shared_place_id
    )
    values (low_id, high_id, common_place)
    on conflict (user_low, user_high) where ended_at is null
    do update set shared_place_id = coalesce(current_match.shared_place_id, excluded.shared_place_id)
    returning id into match_id;
  end if;

  return match_id;
end;
$$;

alter function public.record_swipe(uuid, public.swipe_decision) owner to postgres;
alter function public.record_swipe(uuid, public.swipe_decision) set search_path = public, pg_temp;
revoke all on function public.record_swipe(uuid, public.swipe_decision) from public, anon;
grant execute on function public.record_swipe(uuid, public.swipe_decision) to authenticated;

create function public.guard_active_match_write()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  low_id uuid;
  high_id uuid;
  current_match public.matches%rowtype;
begin
  select m.user_low, m.user_high
  into low_id, high_id
  from public.matches m
  where m.id = new.match_id;

  if not found then
    raise exception 'Match not found or unavailable.' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(low_id::text), hashtext(high_id::text));

  select m.*
  into current_match
  from public.matches m
  where m.id = new.match_id
  for update;

  if not found
    or current_match.ended_at is not null
    or (
      auth.uid() is not null
      and auth.uid() not in (current_match.user_low, current_match.user_high)
    )
    or not exists (
      select 1
      from public.profiles low_profile
      join public.profiles high_profile
        on high_profile.id = current_match.user_high
      where low_profile.id = current_match.user_low
        and low_profile.account_active
        and high_profile.account_active
    )
    or exists (
      select 1
      from public.blocks b
      where (b.blocker_id = current_match.user_low and b.blocked_id = current_match.user_high)
         or (b.blocker_id = current_match.user_high and b.blocked_id = current_match.user_low)
    ) then
    raise exception 'Match not found or unavailable.' using errcode = '42501';
  end if;

  return new;
end;
$$;

alter function public.guard_active_match_write() owner to postgres;
alter function public.guard_active_match_write() set search_path = public, pg_temp;
revoke all on function public.guard_active_match_write() from public, anon, authenticated;

create trigger messages_require_active_match
before insert on public.messages
for each row execute function public.guard_active_match_write();

create trigger meetup_proposals_require_active_match
before insert or update on public.meetup_proposals
for each row execute function public.guard_active_match_write();

create function public.unmatch(match_uuid uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  low_id uuid;
  high_id uuid;
  ended boolean;
begin
  if not public.is_account_active() then
    raise exception 'This account cannot unmatch.';
  end if;

  select m.user_low, m.user_high
  into low_id, high_id
  from public.matches m
  where m.id = match_uuid
    and auth.uid() in (m.user_low, m.user_high);

  if not found then
    raise exception 'Match not found or unavailable.' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(low_id::text), hashtext(high_id::text));

  update public.matches
  set ended_at = now(), ended_by = auth.uid()
  where id = match_uuid
    and user_low = low_id
    and user_high = high_id
    and ended_at is null
    and auth.uid() in (user_low, user_high)
  returning true into ended;

  if not coalesce(ended, false) then
    raise exception 'Match not found or unavailable.' using errcode = '42501';
  end if;

  delete from public.swipes
  where (swiper_id = low_id and target_id = high_id)
     or (swiper_id = high_id and target_id = low_id);

  return true;
end;
$$;

alter function public.unmatch(uuid) owner to postgres;
alter function public.unmatch(uuid) set search_path = public, pg_temp;
revoke all on function public.unmatch(uuid) from public, anon;
grant execute on function public.unmatch(uuid) to authenticated;

drop policy if exists "matches active participants read" on public.matches;
create policy "matches active or ended participants read"
on public.matches
for select
to authenticated
using (
  public.is_account_active()
  and (
    public.are_matched(id)
    or (
      ended_at is not null
      and auth.uid() in (user_low, user_high)
    )
  )
);

create or replace function public.list_matches()
returns table(
  id uuid,
  other_user_id uuid,
  other_first_name text,
  other_photo_url text,
  shared_place_id uuid,
  shared_place_name text,
  created_at timestamptz,
  unread_count bigint
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select listed.*
  from public.list_matches_before_admin() listed
  join public.matches m on m.id = listed.id
  join public.profiles other_profile on other_profile.id = listed.other_user_id
  where m.ended_at is null
    and public.is_account_active()
    and other_profile.account_active;
$$;

alter function public.list_matches() owner to postgres;
alter function public.list_matches() set search_path = public, pg_temp;
revoke all on function public.list_matches() from public, anon;
grant execute on function public.list_matches() to authenticated;

alter function public.get_match_social_links(uuid) rename to get_match_social_links_before_unmatch;
revoke all on function public.get_match_social_links_before_unmatch(uuid) from public, anon, authenticated;

create function public.get_match_social_links(match_uuid uuid)
returns table(facebook_url text, instagram_url text, tiktok_url text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select previous_links.*
  from public.get_match_social_links_before_unmatch(match_uuid) previous_links
  where public.are_matched(match_uuid);
$$;

alter function public.get_match_social_links(uuid) owner to postgres;
alter function public.get_match_social_links(uuid) set search_path = public, pg_temp;
revoke all on function public.get_match_social_links(uuid) from public, anon;
grant execute on function public.get_match_social_links(uuid) to authenticated;

alter function public.get_match_profile(uuid) rename to get_match_profile_before_unmatch;
revoke all on function public.get_match_profile_before_unmatch(uuid) from public, anon, authenticated;

create function public.get_match_profile(match_uuid uuid)
returns table(
  id uuid,
  first_name text,
  age integer,
  zodiac_sign text,
  bio text,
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
  select previous_profile.*
  from public.get_match_profile_before_unmatch(match_uuid) previous_profile
  where public.are_matched(match_uuid);
$$;

alter function public.get_match_profile(uuid) owner to postgres;
alter function public.get_match_profile(uuid) set search_path = public, pg_temp;
revoke all on function public.get_match_profile(uuid) from public, anon;
grant execute on function public.get_match_profile(uuid) to authenticated;

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'matches'
  ) then
    alter publication supabase_realtime add table public.matches;
  end if;
end;
$$;
