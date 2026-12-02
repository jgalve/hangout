begin;

lock table public.account_deletion_requests in share row exclusive mode;

alter table public.account_deletion_requests
  alter column scheduled_for set default clock_timestamp();

update public.account_deletion_requests
set scheduled_for = clock_timestamp()
where state in ('pending', 'failed');

create or replace function public.guard_account_deletion_access_lock()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if old.account_active is false
    and new.account_active is true
    and exists (
      select 1
      from public.account_deletion_requests r
      where r.user_id = old.id
        and r.state in ('pending', 'processing', 'failed')
    ) then
    raise exception 'Account deletion is in progress. Access cannot be restored.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

alter function public.guard_account_deletion_access_lock() owner to postgres;
alter function public.guard_account_deletion_access_lock() set search_path = public, pg_temp;
revoke all on function public.guard_account_deletion_access_lock() from public, anon, authenticated;

create or replace function public.request_account_deletion(target_user_id uuid)
returns table(request_id uuid, state text, scheduled_for timestamptz)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  existing_request public.account_deletion_requests%rowtype;
  new_request_id uuid;
  deletion_date timestamptz;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  if target_user_id is null then
    raise exception 'Choose an account.';
  end if;

  perform 1 from public.profiles where id = target_user_id for update;
  if not found then
    raise exception 'This account is not available for deletion.';
  end if;

  select r.* into existing_request
  from public.account_deletion_requests r
  where r.user_id = target_user_id
    and r.state in ('pending', 'processing', 'failed')
  order by r.requested_at desc
  limit 1
  for update;
  if found then
    return query select existing_request.id, existing_request.state, existing_request.scheduled_for;
    return;
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = target_user_id and p.account_active
  ) then
    raise exception 'This account is not available for deletion.';
  end if;

  deletion_date := clock_timestamp();
  insert into public.account_deletion_requests (user_id, state, scheduled_for)
  values (target_user_id, 'pending', deletion_date)
  returning id into new_request_id;

  update public.profiles set account_active = false where id = target_user_id;
  insert into public.account_status_events (user_id, actor_id, account_active, reason)
  values (target_user_id, target_user_id, false, 'Account deletion requested.');

  return query select new_request_id, 'pending'::text, deletion_date;
end;
$$;

alter function public.request_account_deletion(uuid) owner to postgres;
alter function public.request_account_deletion(uuid) set search_path = public, pg_temp;
revoke all on function public.request_account_deletion(uuid) from public, anon, authenticated;
grant execute on function public.request_account_deletion(uuid) to service_role;

drop function public.cancel_account_deletion(uuid);

commit;
