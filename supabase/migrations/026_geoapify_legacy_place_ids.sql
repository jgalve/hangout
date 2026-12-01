do $$
declare
  place_mapping record;
  legacy_place_id uuid;
  duplicate_place_id uuid;
begin
  for place_mapping in
    select *
    from (values
      ('relation', '110375', '5115fe0c6fd6425e40596beae1708bd62c40f00101f90127af010000000000c00205920307416c6162616e67'),
      ('way', '777918857', '51dec83cf287415e4059ae388bcd7d1c2d40f00102f90189195e2e00000000c002019203164179616c6120547269616e676c652047617264656e73'),
      ('way', '25068787', '51e6b7431e9c425e405953a40c665dd52c40f00102f901f3847e0100000000c00201920310466573746976616c20416c6162616e67'),
      ('way', '40190900', '51f0598ddb9e415e4059b2f336363b1a2d40f00102f901b443650200000000c00201920309476c6f726965747461'),
      ('relation', '103716', '51370d9b125a415e4059c0289c38141d2d40f00101f9012495010000000000c002089203064d616b617469'),
      ('way', '32978383', '5118e87f5edd3e5e4059e35fbaff7e0b2d40f00102f901cf35f70100000000c00201920317536f6c61697265205265736f7274202620436173696e6f'),
      ('way', '1064861993', '514bba1c65b3f05f40591ef98381e74c3a40f00102f9012981783f00000000c00201920309537461726275636b73')
    ) as mappings(osm_type, osm_id, geoapify_place_id)
  loop
    legacy_place_id := null;
    duplicate_place_id := null;

    select place.id
    into legacy_place_id
    from public.places place
    where place.provider = 'openstreetmap'
      and place.osm_type = place_mapping.osm_type
      and place.osm_id = place_mapping.osm_id
    for update;

    if legacy_place_id is null then
      continue;
    end if;

    select place.id
    into duplicate_place_id
    from public.places place
    where place.provider = 'geoapify'
      and place.provider_place_id = place_mapping.geoapify_place_id
      and place.id <> legacy_place_id
    for update;

    if duplicate_place_id is not null then
      if exists (
        select 1
        from public.profile_places duplicate_pin
        join public.profile_places legacy_pin
          on legacy_pin.profile_id = duplicate_pin.profile_id
        where duplicate_pin.place_id = duplicate_place_id
          and legacy_pin.place_id = legacy_place_id
      ) then
        raise exception 'A profile is pinned to both legacy and Geoapify rows for OSM %:%.',
          place_mapping.osm_type, place_mapping.osm_id;
      end if;

      update public.profile_places
      set place_id = legacy_place_id
      where place_id = duplicate_place_id;

      update public.matches
      set shared_place_id = legacy_place_id
      where shared_place_id = duplicate_place_id;

      update public.meetup_proposals
      set place_id = legacy_place_id
      where place_id = duplicate_place_id;

      update public.featured_hangout_settings
      set place_id = legacy_place_id
      where place_id = duplicate_place_id;

      delete from public.places
      where id = duplicate_place_id;
    end if;

    update public.places
    set provider = 'geoapify',
        provider_place_id = place_mapping.geoapify_place_id
    where id = legacy_place_id;
  end loop;

  if exists (
    select 1
    from public.places
    where provider = 'openstreetmap'
  ) then
    raise exception 'Unmapped OpenStreetMap places remain; add Geoapify IDs before applying this migration.';
  end if;
end;
$$;
