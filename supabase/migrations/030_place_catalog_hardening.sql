drop policy if exists "places authenticated insert" on public.places;
drop policy if exists "active users add places" on public.places;
drop policy if exists "places authenticated update" on public.places;
drop policy if exists "active users update places" on public.places;

revoke insert, update on public.places from authenticated;

create or replace function public.get_or_create_place(
  p_provider text,
  p_provider_place_id text,
  p_osm_type text,
  p_osm_id text,
  p_name text,
  p_display_name text,
  p_lat double precision,
  p_lon double precision
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  place_id uuid;
begin
  if auth.uid() is null or not public.is_account_active() then
    raise exception 'An active account is required.' using errcode = '42501';
  end if;

  p_provider := btrim(coalesce(p_provider, ''));
  p_provider_place_id := btrim(coalesce(p_provider_place_id, ''));
  p_osm_type := nullif(btrim(coalesce(p_osm_type, '')), '');
  p_osm_id := nullif(btrim(coalesce(p_osm_id, '')), '');
  p_name := btrim(coalesce(p_name, ''));
  p_display_name := btrim(coalesce(p_display_name, ''));

  if p_provider not in ('geoapify', 'openstreetmap') then
    raise exception 'Unsupported place provider.';
  end if;
  if char_length(p_provider_place_id) not between 1 and 500 then
    raise exception 'A valid provider place ID is required.';
  end if;
  if char_length(p_name) not between 1 and 200
    or char_length(p_display_name) not between 1 and 500 then
    raise exception 'Place names are invalid.';
  end if;
  if p_lat is null or p_lon is null
    or p_lat < -90 or p_lat > 90
    or p_lon < -180 or p_lon > 180 then
    raise exception 'Place coordinates are invalid.';
  end if;

  if (p_osm_type is null) <> (p_osm_id is null) then
    raise exception 'OSM type and OSM ID must be provided together.';
  end if;
  if p_osm_type is not null
    and (p_osm_type not in ('node', 'way', 'relation') or p_osm_id !~ '^[0-9]+$') then
    raise exception 'Invalid OSM place identity.';
  end if;
  if p_provider = 'openstreetmap'
    and (p_osm_type is null or p_provider_place_id <> 'osm:' || p_osm_type || ':' || p_osm_id) then
    raise exception 'Invalid OpenStreetMap place identity.';
  end if;

  select place.id
  into place_id
  from public.places place
  where place.provider = p_provider
    and place.provider_place_id = p_provider_place_id;

  if place_id is not null then
    return place_id;
  end if;

  insert into public.places (
    provider,
    provider_place_id,
    osm_type,
    osm_id,
    name,
    display_name,
    lat,
    lon
  )
  values (
    p_provider,
    p_provider_place_id,
    p_osm_type,
    p_osm_id,
    p_name,
    p_display_name,
    p_lat,
    p_lon
  )
  on conflict (provider, provider_place_id) do nothing
  returning id into place_id;

  if place_id is null then
    select place.id
    into place_id
    from public.places place
    where place.provider = p_provider
      and place.provider_place_id = p_provider_place_id;
  end if;

  return place_id;
end;
$$;

alter function public.get_or_create_place(text,text,text,text,text,text,double precision,double precision)
  owner to postgres;
alter function public.get_or_create_place(text,text,text,text,text,text,double precision,double precision)
  set search_path = public, pg_temp;

revoke all on function public.get_or_create_place(text,text,text,text,text,text,double precision,double precision)
  from public, anon;
grant execute on function public.get_or_create_place(text,text,text,text,text,text,double precision,double precision)
  to authenticated;
