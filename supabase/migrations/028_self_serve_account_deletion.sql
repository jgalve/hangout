begin;

create table public.account_deletion_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete set null,
  state text not null default 'pending'
    check (state in ('pending', 'cancelled', 'processing', 'failed', 'completed')),
  requested_at timestamptz not null default now(),
  scheduled_for timestamptz not null default (now() + interval '7 days'),
  cancelled_at timestamptz,
  claimed_at timestamptz,
  claim_token uuid,
  next_attempt_at timestamptz not null default now(),
  attempt_count integer not null default 0 check (attempt_count >= 0),
  last_error text,
  completed_at timestamptz,
  check ((state = 'cancelled') = (cancelled_at is not null)),
  check ((state = 'completed') = (completed_at is not null))
);

create unique index account_deletion_one_live_request_idx
  on public.account_deletion_requests(user_id)
  where user_id is not null and state in ('pending', 'processing', 'failed');
create index account_deletion_due_idx
  on public.account_deletion_requests(next_attempt_at, scheduled_for)
  where state in ('pending', 'failed', 'processing');

create function public.guard_account_deletion_access_lock()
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
    raise exception 'Cancel the deletion request before restoring account access.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

alter function public.guard_account_deletion_access_lock() owner to postgres;
alter function public.guard_account_deletion_access_lock() set search_path = public, pg_temp;
revoke all on function public.guard_account_deletion_access_lock() from public, anon, authenticated;

create trigger profiles_guard_pending_account_deletion
before update of account_active on public.profiles
for each row execute function public.guard_account_deletion_access_lock();

alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from public, anon, authenticated;

-- Reports and moderation history outlive accounts, but no longer retain their IDs.
do $$
declare
  fk_name text;
begin
  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.reports'::regclass
    and c.confrelid = 'public.profiles'::regclass
    and a.attname = 'reporter_id';
  if fk_name is null then raise exception 'Could not locate reports.reporter_id foreign key.'; end if;
  execute format('alter table public.reports drop constraint %I', fk_name);

  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.reports'::regclass
    and c.confrelid = 'public.profiles'::regclass
    and a.attname = 'reported_id';
  if fk_name is null then raise exception 'Could not locate reports.reported_id foreign key.'; end if;
  execute format('alter table public.reports drop constraint %I', fk_name);

  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.account_status_events'::regclass
    and c.confrelid = 'public.profiles'::regclass
    and a.attname = 'user_id';
  if fk_name is null then raise exception 'Could not locate account_status_events.user_id foreign key.'; end if;
  execute format('alter table public.account_status_events drop constraint %I', fk_name);

  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.account_status_events'::regclass
    and c.confrelid = 'auth.users'::regclass
    and a.attname = 'actor_id';
  if fk_name is null then raise exception 'Could not locate account_status_events.actor_id foreign key.'; end if;
  execute format('alter table public.account_status_events drop constraint %I', fk_name);

  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.moderation_actions'::regclass
    and c.confrelid = 'public.profiles'::regclass
    and a.attname = 'reported_id';
  if fk_name is null then raise exception 'Could not locate moderation_actions.reported_id foreign key.'; end if;
  execute format('alter table public.moderation_actions drop constraint %I', fk_name);

  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.moderation_actions'::regclass
    and c.confrelid = 'public.moderator_roles'::regclass
    and a.attname = 'moderator_id';
  if fk_name is null then raise exception 'Could not locate moderation_actions.moderator_id foreign key.'; end if;
  execute format('alter table public.moderation_actions drop constraint %I', fk_name);

  select c.conname into fk_name
  from pg_constraint c
  join unnest(c.conkey) as key_column(attnum) on true
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = key_column.attnum
  where c.contype = 'f'
    and c.conrelid = 'public.moderation_audit_log'::regclass
    and c.confrelid = 'auth.users'::regclass
    and a.attname = 'actor_id';
  if fk_name is null then raise exception 'Could not locate moderation_audit_log.actor_id foreign key.'; end if;
  execute format('alter table public.moderation_audit_log drop constraint %I', fk_name);
end;
$$;

alter table public.reports
  alter column reporter_id drop not null,
  alter column reported_id drop not null,
  add constraint reports_reporter_account_deletion_fkey
    foreign key (reporter_id) references public.profiles(id) on delete set null,
  add constraint reports_reported_account_deletion_fkey
    foreign key (reported_id) references public.profiles(id) on delete set null;

alter table public.account_status_events
  alter column user_id drop not null,
  alter column actor_id drop not null,
  add constraint account_status_user_account_deletion_fkey
    foreign key (user_id) references public.profiles(id) on delete set null,
  add constraint account_status_actor_account_deletion_fkey
    foreign key (actor_id) references auth.users(id) on delete set null;

alter table public.moderation_actions
  alter column reported_id drop not null,
  alter column moderator_id drop not null,
  add constraint moderation_actions_reported_account_deletion_fkey
    foreign key (reported_id) references public.profiles(id) on delete set null,
  add constraint moderation_actions_moderator_account_deletion_fkey
    foreign key (moderator_id) references public.moderator_roles(user_id) on delete set null;

alter table public.moderation_audit_log
  alter column actor_id drop not null,
  add constraint moderation_audit_actor_account_deletion_fkey
    foreign key (actor_id) references auth.users(id) on delete set null;

create or replace function public.prevent_account_status_event_mutation()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  deleting_user uuid := nullif(current_setting('app.account_deletion_user_id', true), '')::uuid;
begin
  if tg_op = 'UPDATE'
    and current_setting('app.account_deletion_anonymization', true) = 'on'
    and deleting_user is not null
    and (old.user_id = deleting_user or old.actor_id = deleting_user)
    and new.id = old.id
    and new.account_active = old.account_active
    and new.created_at = old.created_at
    and (
      (old.user_id = deleting_user and new.user_id is null)
      or (
        old.user_id is distinct from deleting_user
        and new.user_id is not distinct from old.user_id
      )
    )
    and (
      (old.actor_id = deleting_user and new.actor_id is null)
      or (
        old.actor_id is distinct from deleting_user
        and new.actor_id is not distinct from old.actor_id
      )
    )
    and new.reason = 'Account deleted' then
    return new;
  end if;
  raise exception 'Account status events are immutable.';
end;
$$;

create or replace function public.prevent_moderation_audit_mutation()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  deleting_user uuid := nullif(current_setting('app.account_deletion_user_id', true), '')::uuid;
  actor_unchanged_or_anonymized boolean;
  details_unchanged_or_anonymized boolean;
begin
  if tg_op = 'UPDATE'
    and current_setting('app.account_deletion_anonymization', true) = 'on'
    and deleting_user is not null then
    actor_unchanged_or_anonymized :=
      new.actor_id is not distinct from old.actor_id
      or (old.actor_id = deleting_user and new.actor_id is null);
    details_unchanged_or_anonymized :=
      new.details = old.details
      or (
        old.details->>'reported_id' = deleting_user::text
        and new.details = old.details - 'reported_id'
      );
    if new.id = old.id
      and new.action_id = old.action_id
      and new.event = old.event
      and new.created_at = old.created_at
      and actor_unchanged_or_anonymized
      and details_unchanged_or_anonymized
      and (old.actor_id = deleting_user or old.details->>'reported_id' = deleting_user::text) then
      return new;
    end if;
  end if;
  raise exception 'Moderation audit records are immutable.';
end;
$$;

create function public.request_account_deletion(target_user_id uuid)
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

  deletion_date := now() + interval '7 days';
  insert into public.account_deletion_requests (user_id, state, scheduled_for)
  values (target_user_id, 'pending', deletion_date)
  returning id into new_request_id;

  update public.profiles set account_active = false where id = target_user_id;
  insert into public.account_status_events (user_id, actor_id, account_active, reason)
  values (target_user_id, target_user_id, false, 'Account deletion requested.');

  return query select new_request_id, 'pending'::text, deletion_date;
end;
$$;

create function public.get_account_deletion_status(target_user_id uuid)
returns table(request_id uuid, state text, requested_at timestamptz, scheduled_for timestamptz, completed_at timestamptz)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  return query
  select r.id, r.state, r.requested_at, r.scheduled_for, r.completed_at
  from public.account_deletion_requests r
  where r.user_id = target_user_id
  order by r.requested_at desc
  limit 1;
end;
$$;

create function public.cancel_account_deletion(target_user_id uuid)
returns table(request_id uuid, state text, scheduled_for timestamptz)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  deletion_request public.account_deletion_requests%rowtype;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  perform 1 from public.profiles where id = target_user_id for update;
  if not found then
    raise exception 'The cancellation window has ended or no deletion is pending.';
  end if;
  select r.* into deletion_request
  from public.account_deletion_requests r
  where r.user_id = target_user_id
    and r.state = 'pending'
  order by r.requested_at desc
  limit 1
  for update;
  if not found or deletion_request.scheduled_for <= clock_timestamp() then
    raise exception 'The cancellation window has ended or no deletion is pending.';
  end if;

  update public.account_deletion_requests
  set state = 'cancelled', cancelled_at = now(), claim_token = null, last_error = null
  where id = deletion_request.id;
  update public.profiles set account_active = true where id = target_user_id;
  insert into public.account_status_events (user_id, actor_id, account_active, reason)
  values (target_user_id, target_user_id, true, 'Account deletion request cancelled.');

  return query select deletion_request.id, 'cancelled'::text, deletion_request.scheduled_for;
end;
$$;

create function public.claim_account_deletions(batch_size integer default 20)
returns table(request_id uuid, user_id uuid, claim_token uuid)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  return query
  with due as (
    select r.id
    from public.account_deletion_requests r
    where (
      (r.state = 'pending' and r.scheduled_for <= now())
      or (r.state = 'failed' and r.next_attempt_at <= now() and r.scheduled_for <= now())
      or (r.state = 'processing' and r.claimed_at < now() - interval '15 minutes')
    )
    order by r.scheduled_for, r.requested_at
    limit greatest(1, least(coalesce(batch_size, 20), 100))
    for update skip locked
  )
  update public.account_deletion_requests r
  set state = 'processing',
      claimed_at = now(),
      claim_token = gen_random_uuid(),
      attempt_count = r.attempt_count + 1,
      last_error = null
  from due
  where r.id = due.id
  returning r.id, r.user_id, r.claim_token;
end;
$$;

create function public.prepare_account_deletion(target_request_id uuid, target_claim_token uuid)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  target_user_id uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  select r.user_id into target_user_id
  from public.account_deletion_requests r
  where r.id = target_request_id
    and r.state = 'processing'
    and r.claim_token = target_claim_token
  for update;
  if not found then
    raise exception 'Deletion request claim is no longer valid.';
  end if;
  if target_user_id is null then
    return null;
  end if;

  perform set_config('app.account_deletion_anonymization', 'on', true);
  perform set_config('app.account_deletion_user_id', target_user_id::text, true);

  update public.account_status_events
  set user_id = case when user_id = target_user_id then null else user_id end,
      actor_id = case when actor_id = target_user_id then null else actor_id end,
      reason = 'Account deleted'
  where user_id = target_user_id or actor_id = target_user_id;

  update public.report_evidence e
  set reported_profile_snapshot = '{"first_name":"Deleted account","account_deleted":true}'::jsonb
  where exists (
    select 1 from public.reports r
    where r.id = e.report_id and r.reported_id = target_user_id
  );

  update public.report_evidence e
  set message_snapshot = (
    select coalesce(
      jsonb_agg(
        case
          when message.value->>'sender_id' = target_user_id::text
            then jsonb_set(message.value, '{sender_id}', 'null'::jsonb, true)
          else message.value
        end
        order by message.ordinality
      ),
      '[]'::jsonb
    )
    from jsonb_array_elements(e.message_snapshot) with ordinality as message(value, ordinality)
  )
  where exists (
    select 1
    from jsonb_array_elements(e.message_snapshot) as message(value)
    where message.value->>'sender_id' = target_user_id::text
  );

  update public.reports
  set reporter_id = case when reporter_id = target_user_id then null else reporter_id end,
      reported_id = case when reported_id = target_user_id then null else reported_id end
  where reporter_id = target_user_id or reported_id = target_user_id;

  update public.moderation_actions
  set reported_id = null
  where reported_id = target_user_id;

  update public.moderation_audit_log a
  set actor_id = case when a.actor_id = target_user_id then null else a.actor_id end,
      details = case
        when a.details->>'reported_id' = target_user_id::text then a.details - 'reported_id'
        else a.details
      end
  where a.actor_id = target_user_id
     or a.details->>'reported_id' = target_user_id::text;

  return target_user_id;
end;
$$;

create function public.mark_account_deletion_failed(
  target_request_id uuid,
  target_claim_token uuid,
  failure_message text
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  update public.account_deletion_requests
  set state = 'failed',
      claimed_at = null,
      claim_token = null,
      next_attempt_at = now() + make_interval(
        mins => least(360, 5 * power(2, least(attempt_count - 1, 6))::integer)
      ),
      last_error = left(coalesce(nullif(btrim(failure_message), ''), 'Deletion attempt failed.'), 1000)
  where id = target_request_id
    and state = 'processing'
    and claim_token = target_claim_token;
  return found;
end;
$$;

create function public.complete_account_deletion(target_request_id uuid, target_claim_token uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required.' using errcode = '42501';
  end if;
  update public.account_deletion_requests
  set state = 'completed',
      user_id = null,
      completed_at = coalesce(completed_at, now()),
      claimed_at = null,
      claim_token = null,
      last_error = null
  where id = target_request_id
    and state = 'processing'
    and claim_token = target_claim_token;
  return found;
end;
$$;

create or replace function public.moderator_report_queue(
  status_filter text default null,
  limit_count integer default 50
)
returns table(
  id uuid,
  reporter_id uuid,
  reporter_name text,
  reported_id uuid,
  reported_name text,
  reason text,
  details text,
  status text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_moderator() then
    raise exception 'Moderator access required.' using errcode = '42501';
  end if;
  if status_filter is not null and status_filter not in ('open', 'reviewing', 'resolved', 'dismissed') then
    raise exception 'Invalid report status.';
  end if;

  return query
  select r.id, r.reporter_id,
    coalesce(reporter.first_name, case when r.reporter_id is null then 'Deleted account' else 'Unavailable account' end),
    r.reported_id,
    coalesce(reported.first_name, case when r.reported_id is null then 'Deleted account' else 'Unavailable account' end),
    r.reason, r.details, r.status::text, r.created_at
  from public.reports r
  left join public.profiles reporter on reporter.id = r.reporter_id
  left join public.profiles reported on reported.id = r.reported_id
  where status_filter is null or r.status::text = status_filter
  order by
    case r.status when 'open' then 0 when 'reviewing' then 1 else 2 end,
    r.created_at asc
  limit greatest(1, least(coalesce(limit_count, 50), 100));
end;
$$;

alter function public.moderator_report_queue(text, integer) owner to postgres;
alter function public.moderator_report_queue(text, integer) set search_path = public, pg_temp;
revoke all on function public.moderator_report_queue(text, integer) from public, anon;
grant execute on function public.moderator_report_queue(text, integer) to authenticated;

do $$
declare
  function_signature text;
begin
  foreach function_signature in array array[
    'public.request_account_deletion(uuid)',
    'public.get_account_deletion_status(uuid)',
    'public.cancel_account_deletion(uuid)',
    'public.claim_account_deletions(integer)',
    'public.prepare_account_deletion(uuid,uuid)',
    'public.mark_account_deletion_failed(uuid,uuid,text)',
    'public.complete_account_deletion(uuid,uuid)'
  ] loop
    execute format('alter function %s owner to postgres', function_signature);
    execute format('alter function %s set search_path = public, pg_temp', function_signature);
    execute format('revoke all on function %s from public, anon, authenticated', function_signature);
    execute format('grant execute on function %s to service_role', function_signature);
  end loop;
end;
$$;

commit;
