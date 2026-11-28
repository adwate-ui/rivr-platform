-- The privacy notice says erasures are made again as soon as a restore is done (the owner, 29 Nov: "Reword it"). It said
-- "before the restored records are used", which a restore of production in place cannot keep: the project serves the apps
-- again the moment it ends, and the erasures follow minutes later (docs/runbooks/backups-and-restore.md). Only while the
-- sentence still reads as 20261102070000_website_launch_text.sql wrote it: a club's own words stay.
create function private.website_privacy_restore_done(p_venue_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old constant text := 'is made again before the restored records are used.';
  v_new constant text := 'is made again as soon as the restore is done.';
begin
  update public.site_block b set content = replace(b.content::text, v_old, v_new)::jsonb
  from public.site_page p
  where p.id = b.page_id and p.venue_id = p_venue_id and p.slug = 'privacy' and strpos(b.content::text, v_old) > 0;
end;
$$;
revoke all on function private.website_privacy_restore_done(uuid) from public, anon, authenticated, service_role;

-- A club's website comes with it: private.add_website, as 20261125180000_website_calls_in_the_app.sql made it, then this.
alter function private.add_website(uuid) rename to add_website_with_calls_in_the_app;
create function private.add_website(p_venue_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.add_website_with_calls_in_the_app(p_venue_id);
  perform private.website_privacy_restore_done(p_venue_id);
end;
$$;
revoke all on function private.add_website(uuid), private.add_website_with_calls_in_the_app(uuid) from public, anon, authenticated, service_role;

-- The clubs made before; the practice venue's notice is left as it is, as 20261122130000 left its.
select private.website_privacy_restore_done(v.id) from public.venue v where not v.is_practice;
