update public.featured_hangout_settings
set is_published = false,
    updated_at = now()
where singleton;
