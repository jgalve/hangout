alter table public.places
  add column provider text,
  add column provider_place_id text;

update public.places
set provider = 'openstreetmap',
    provider_place_id = 'osm:' || osm_type || ':' || osm_id
where provider is null
   or provider_place_id is null;

alter table public.places
  alter column provider set default 'openstreetmap',
  alter column provider set not null,
  alter column provider_place_id set not null,
  alter column osm_type drop not null,
  alter column osm_id drop not null,
  add constraint places_provider_check
    check (provider in ('openstreetmap', 'geoapify')),
  add constraint places_osm_identity_pair_check
    check ((osm_type is null and osm_id is null) or (osm_type is not null and osm_id is not null)),
  add constraint places_provider_identity_unique
    unique (provider, provider_place_id);

create or replace function public.set_place_provider_identity()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.provider_place_id is null then
    if new.provider <> 'openstreetmap' or new.osm_type is null or new.osm_id is null then
      raise exception 'A provider place ID is required.';
    end if;
    new.provider_place_id := 'osm:' || new.osm_type || ':' || new.osm_id;
  end if;

  return new;
end;
$$;

create trigger set_place_provider_identity_before_write
before insert or update on public.places
for each row execute function public.set_place_provider_identity();

drop function if exists public.get_featured_hangout();
create function public.get_featured_hangout()
returns table(
  place_id uuid,
  osm_type text,
  osm_id text,
  lat double precision,
  lon double precision,
  venue_name text,
  promo_title text,
  promo_description text,
  promo_terms text,
  photo_url text,
  promo_cta_label text,
  promo_cta_url text,
  demo_only boolean,
  is_published boolean,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    featured.place_id,
    place.osm_type,
    place.osm_id,
    place.lat,
    place.lon,
    featured.venue_name,
    featured.promo_title,
    featured.promo_description,
    featured.promo_terms,
    featured.photo_url,
    featured.promo_cta_label,
    featured.promo_cta_url,
    featured.demo_only,
    featured.is_published,
    featured.updated_at
  from public.featured_hangout_settings featured
  left join public.places place on place.id = featured.place_id
  where featured.singleton
    and featured.is_published
    and public.is_account_active();
$$;

alter function public.get_featured_hangout() owner to postgres;
alter function public.get_featured_hangout() set search_path = public, pg_temp;
revoke all on function public.get_featured_hangout() from public, anon;
grant execute on function public.get_featured_hangout() to authenticated;

drop function if exists public.admin_get_featured_hangout();
create function public.admin_get_featured_hangout()
returns table(
  place_id uuid,
  osm_type text,
  osm_id text,
  lat double precision,
  lon double precision,
  venue_name text,
  promo_title text,
  promo_description text,
  promo_terms text,
  photo_url text,
  promo_cta_label text,
  promo_cta_url text,
  demo_only boolean,
  is_published boolean,
  updated_at timestamptz
)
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
  select
    featured.place_id,
    place.osm_type,
    place.osm_id,
    place.lat,
    place.lon,
    featured.venue_name,
    featured.promo_title,
    featured.promo_description,
    featured.promo_terms,
    featured.photo_url,
    featured.promo_cta_label,
    featured.promo_cta_url,
    featured.demo_only,
    featured.is_published,
    featured.updated_at
  from public.featured_hangout_settings featured
  left join public.places place on place.id = featured.place_id
  where featured.singleton;
end;
$$;

alter function public.admin_get_featured_hangout() owner to postgres;
alter function public.admin_get_featured_hangout() set search_path = public, pg_temp;
revoke all on function public.admin_get_featured_hangout() from public, anon;
grant execute on function public.admin_get_featured_hangout() to authenticated;

drop function if exists public.admin_save_featured_hangout(uuid, text, text, text, text, text, text, text, boolean, boolean);
create function public.admin_save_featured_hangout(
  p_place_id uuid,
  p_venue_name text,
  p_promo_title text,
  p_promo_description text,
  p_promo_terms text,
  p_photo_url text,
  p_promo_cta_label text,
  p_promo_cta_url text,
  p_demo_only boolean,
  p_is_published boolean
)
returns table(
  place_id uuid,
  osm_type text,
  osm_id text,
  lat double precision,
  lon double precision,
  venue_name text,
  promo_title text,
  promo_description text,
  promo_terms text,
  photo_url text,
  promo_cta_label text,
  promo_cta_url text,
  demo_only boolean,
  is_published boolean,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin() then
    raise exception 'Admin access required.' using errcode = '42501';
  end if;

  if p_place_id is null or not exists (
    select 1 from public.places where id = p_place_id
  ) then
    raise exception 'Select a valid place from the place catalog.';
  end if;

  p_venue_name := btrim(p_venue_name);
  p_promo_title := btrim(p_promo_title);
  p_promo_description := btrim(p_promo_description);
  p_promo_terms := btrim(p_promo_terms);
  p_photo_url := nullif(btrim(p_photo_url), '');
  p_promo_cta_label := nullif(btrim(p_promo_cta_label), '');
  p_promo_cta_url := nullif(btrim(p_promo_cta_url), '');

  if p_venue_name is null
    or p_promo_title is null
    or p_promo_description is null
    or p_promo_terms is null
    or p_demo_only is null
    or p_is_published is null
    or char_length(p_venue_name) not between 2 and 120
    or char_length(p_promo_title) not between 3 and 120
    or char_length(p_promo_description) not between 10 and 500
    or char_length(p_promo_terms) not between 3 and 1000 then
    raise exception 'Check the required text lengths before saving.';
  end if;

  if p_photo_url is not null
    and (char_length(p_photo_url) > 2048 or lower(p_photo_url) !~ '^https://[^/[:space:]]+([/?#][^[:space:]]*)?$') then
    raise exception 'Photo URL must be a valid HTTPS URL.';
  end if;

  if (p_promo_cta_label is null) <> (p_promo_cta_url is null) then
    raise exception 'Provide both a call-to-action label and URL, or leave both blank.';
  end if;

  if p_promo_cta_label is not null and char_length(p_promo_cta_label) not between 2 and 60 then
    raise exception 'Call-to-action label must be between 2 and 60 characters.';
  end if;

  if p_promo_cta_url is not null
    and (char_length(p_promo_cta_url) > 2048 or lower(p_promo_cta_url) !~ '^https://[^/[:space:]]+([/?#][^[:space:]]*)?$') then
    raise exception 'Call-to-action URL must be a valid HTTPS URL.';
  end if;

  insert into public.featured_hangout_settings (
    singleton, place_id, venue_name, promo_title, promo_description, promo_terms,
    photo_url, promo_cta_label, promo_cta_url, demo_only, is_published, updated_by, updated_at
  ) values (
    true, p_place_id, p_venue_name, p_promo_title, p_promo_description, p_promo_terms,
    p_photo_url, p_promo_cta_label, p_promo_cta_url, p_demo_only, p_is_published, auth.uid(), now()
  )
  on conflict (singleton) do update set
    place_id = excluded.place_id,
    venue_name = excluded.venue_name,
    promo_title = excluded.promo_title,
    promo_description = excluded.promo_description,
    promo_terms = excluded.promo_terms,
    photo_url = excluded.photo_url,
    promo_cta_label = excluded.promo_cta_label,
    promo_cta_url = excluded.promo_cta_url,
    demo_only = excluded.demo_only,
    is_published = excluded.is_published,
    updated_by = excluded.updated_by,
    updated_at = excluded.updated_at;

  return query
  select
    saved.place_id,
    place.osm_type,
    place.osm_id,
    place.lat,
    place.lon,
    saved.venue_name,
    saved.promo_title,
    saved.promo_description,
    saved.promo_terms,
    saved.photo_url,
    saved.promo_cta_label,
    saved.promo_cta_url,
    saved.demo_only,
    saved.is_published,
    saved.updated_at
  from public.featured_hangout_settings saved
  join public.places place on place.id = saved.place_id
  where saved.singleton;
end;
$$;

alter function public.admin_save_featured_hangout(uuid, text, text, text, text, text, text, text, boolean, boolean) owner to postgres;
alter function public.admin_save_featured_hangout(uuid, text, text, text, text, text, text, text, boolean, boolean) set search_path = public, pg_temp;
revoke all on function public.admin_save_featured_hangout(uuid, text, text, text, text, text, text, text, boolean, boolean) from public, anon;
grant execute on function public.admin_save_featured_hangout(uuid, text, text, text, text, text, text, text, boolean, boolean) to authenticated;

notify pgrst, 'reload schema';
