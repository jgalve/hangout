create table public.site_notice_settings (
  singleton boolean primary key default true check (singleton),
  notice_title text not null default 'Closed beta.'
    check (char_length(btrim(notice_title)) between 1 and 80),
  notice_message text not null default 'Share only what you are comfortable sharing. Distances and exact live locations are not exposed.'
    check (char_length(btrim(notice_message)) between 1 and 500),
  is_visible boolean not null default false,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.site_notice_settings enable row level security;
revoke all on public.site_notice_settings from public, anon, authenticated;

insert into public.site_notice_settings (singleton)
values (true)
on conflict (singleton) do nothing;

create function public.get_site_notice()
returns table(notice_title text, notice_message text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select notice.notice_title, notice.notice_message
  from public.site_notice_settings notice
  where notice.singleton
    and notice.is_visible
    and public.is_account_active();
$$;

alter function public.get_site_notice() owner to postgres;
alter function public.get_site_notice() set search_path = public, pg_temp;
revoke all on function public.get_site_notice() from public, anon;
grant execute on function public.get_site_notice() to authenticated;

create function public.admin_get_site_notice()
returns table(notice_title text, notice_message text, is_visible boolean, updated_at timestamptz)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin() then
    raise exception 'Admin access required.' using errcode = '42501';
  end if;

  return query
  select notice.notice_title, notice.notice_message, notice.is_visible, notice.updated_at
  from public.site_notice_settings notice
  where notice.singleton;
end;
$$;

alter function public.admin_get_site_notice() owner to postgres;
alter function public.admin_get_site_notice() set search_path = public, pg_temp;
revoke all on function public.admin_get_site_notice() from public, anon;
grant execute on function public.admin_get_site_notice() to authenticated;

create function public.admin_save_site_notice(
  p_notice_title text,
  p_notice_message text,
  p_is_visible boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin() then
    raise exception 'Admin access required.' using errcode = '42501';
  end if;

  p_notice_title := btrim(coalesce(p_notice_title, ''));
  p_notice_message := btrim(coalesce(p_notice_message, ''));

  if p_is_visible is null
    or char_length(p_notice_title) not between 1 and 80
    or char_length(p_notice_message) not between 1 and 500 then
    raise exception 'Enter a heading (up to 80 characters) and message (up to 500 characters), and choose whether it is visible.';
  end if;

  update public.site_notice_settings
  set notice_title = p_notice_title,
      notice_message = p_notice_message,
      is_visible = p_is_visible,
      updated_by = auth.uid(),
      updated_at = now()
  where singleton;
end;
$$;

alter function public.admin_save_site_notice(text, text, boolean) owner to postgres;
alter function public.admin_save_site_notice(text, text, boolean) set search_path = public, pg_temp;
revoke all on function public.admin_save_site_notice(text, text, boolean) from public, anon;
grant execute on function public.admin_save_site_notice(text, text, boolean) to authenticated;
