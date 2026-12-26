create table if not exists public.swipe_daily_usage (
  user_id uuid not null references public.profiles(id) on delete cascade,
  usage_date date not null,
  swipe_count integer not null default 0 check (swipe_count between 0 and 20),
  primary key (user_id, usage_date)
);

alter table public.swipe_daily_usage enable row level security;
revoke all on public.swipe_daily_usage from anon, authenticated;

create or replace function public.get_swipe_daily_status()
returns table (used_count integer, limit_count integer, remaining_count integer, reset_at timestamptz)
language sql stable security definer set search_path = public, pg_temp
as $$
  select
    coalesce(usage.swipe_count, 0),
    20,
    greatest(0, 20 - coalesce(usage.swipe_count, 0)),
    (date_trunc('day', now() at time zone 'UTC') + interval '1 day') at time zone 'UTC'
  from (select 1) seed
  left join public.swipe_daily_usage usage
    on usage.user_id = auth.uid()
   and usage.usage_date = (now() at time zone 'UTC')::date
  where public.is_account_active();
$$;

alter function public.get_swipe_daily_status() owner to postgres;
alter function public.get_swipe_daily_status() set search_path = public, pg_temp;
revoke all on function public.get_swipe_daily_status() from public, anon;
grant execute on function public.get_swipe_daily_status() to authenticated;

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
  today date := (now() at time zone 'UTC')::date;
  existing_swipe boolean;
  usage integer;
begin
  if not public.is_account_active() then
    raise exception 'This account is not available for discovery.';
  end if;
  if target is null or target = auth.uid() then
    raise exception 'Invalid swipe target';
  end if;

  low_id := least(auth.uid(), target);
  high_id := greatest(auth.uid(), target);
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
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

  select exists (
    select 1
    from public.swipes
    where swiper_id = auth.uid() and target_id = target
  ) into existing_swipe;

  if not existing_swipe then
    select swipe_count into usage
    from public.swipe_daily_usage
    where user_id = auth.uid() and usage_date = today
    for update;

    if coalesce(usage, 0) >= 20 then
      raise exception 'You reached today''s 20 action limit. Please try again after midnight UTC.';
    end if;

    insert into public.swipe_daily_usage (user_id, usage_date, swipe_count)
    values (auth.uid(), today, 1)
    on conflict (user_id, usage_date)
    do update set swipe_count = public.swipe_daily_usage.swipe_count + 1;
  end if;

  insert into public.swipes (swiper_id, target_id, decision)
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

revoke insert, update, delete on public.swipes from authenticated;
grant select on public.swipes to authenticated;
