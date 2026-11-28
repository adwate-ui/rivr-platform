-- A bulk read of members' full mobiles leaves a row in the audit log (#1146). An export was recorded only by the console, which
-- does not say whether the Mobile column was in it, and a direct read of 1,000 at a time left nothing. members_page_json now
-- writes export.member_phones (the rows, the page and its size; never a number) whenever it gives full mobiles in a page of
-- more than 50, as an export reads. So it, and the two functions over it, write: they are volatile now, not stable.
alter function public.members_page(uuid, jsonb) volatile;
alter function private.members_page(uuid, jsonb) volatile;

-- As 20261129170100_admins_export_mobiles.sql made it, volatile, with the audit row.
create or replace function private.members_page_json(p_venue_id uuid, p_view jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_view jsonb := coalesce(p_view, '{}'::jsonb);
  v_reads boolean := coalesce(private.has_permission(p_venue_id, 'members.read'), false);
  v_size integer := least(greatest(coalesce((v_view ->> 'page_size')::integer, 50), 1), 1000);
  v_searches_phone boolean := coalesce(private.has_permission(p_venue_id, 'members.phone'), false)
                              or coalesce(private.has_permission(p_venue_id, 'members.change_phone'), false);
  v_sees_phone boolean := coalesce(private.has_permission(p_venue_id, 'members.export_phone'), false) or (v_size <= 50 and v_searches_phone);
  v_sees_identity boolean := coalesce(private.is_super_admin(p_venue_id), false);
  v_page integer := greatest(coalesce((v_view ->> 'page')::integer, 1), 1);
  v_list record;
  v_total bigint;
  v_rows jsonb;
begin
  select * into v_list from private.members_list_sql(v_view, v_searches_phone);
  execute 'select count(*) from public.member m' || v_list.o_joins || ' where $2 and ' || v_list.o_where into v_total using p_venue_id, v_reads;
  execute
    'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from (
       select listed.place, m.id as member_id, m.member_number, m.full_name, case when $4 then m.phone end as phone, right(m.phone, 4) as phone_last4,
              t.name as tier_name, ' || private.members_column_sql('visits') || ' as visits,
              (select max(v.opened_at) from public.visit v where v.member_id = m.id) as last_visit_at,
              ' || private.members_column_sql('kyc') || ' as kyc_status,
              ' || private.members_column_sql('played') || ' as minutes_played,
              pr.city, m.created_at as member_since, m.known_as, m.referral_code as own_referral_code, pr.occupation,
              coalesce(pr.play_times, ''{}'') as play_times, coalesce(pr.games_played, ''{}'') as games_played,
              sa.referral_code, sa.creator_code, sa.utm_source, sa.utm_medium, sa.utm_campaign, sa.utm_content, sa.utm_term, sa.first_seen_at,
              case when k.verified_at is not null then k.method end as kyc_method, k.verified_at as kyc_verified_at,
              case when $6 and m.erased_at is null then k.date_of_birth end as date_of_birth,
              case when $6 and m.erased_at is null then k.pan end as pan,
              case when $6 and m.erased_at is null then k.masked_aadhaar end as masked_aadhaar,
              case when $6 and m.erased_at is null then k.aadhaar_name end as aadhaar_name,
              case when $6 and m.erased_at is null then k.address end as address,
              ' || private.members_column_sql('bonus') || ' as bonus_paise
       from unnest(array(select m.id from public.member m' || v_list.o_joins || ' where $5 and ' || v_list.o_where
                        || ' order by ' || v_list.o_order || ' limit $2 offset $3)) with ordinality as listed(id, place)
       join public.member m on m.id = listed.id
       join public.tier t on t.id = m.tier_id
       left join public.kyc_record k on k.member_id = m.id
       left join public.member_preference pr on pr.member_id = m.id
       left join public.sign_up_attribution sa on sa.member_id = m.id) r'
    into v_rows using p_venue_id, v_size, (v_page - 1)::bigint * v_size, v_sees_phone, v_reads, v_sees_identity;
  -- A bulk read with full mobiles, as an export's, leaves its own row in the audit log: who read how many, never the numbers.
  if v_sees_phone and v_size > 50 and jsonb_array_length(v_rows) > 0 then
    perform private.audit(p_venue_id, 'export.member_phones', 'member', null, null,
                          jsonb_build_object('rows', jsonb_array_length(v_rows), 'page', v_page, 'page_size', v_size));
  end if;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end;
$$;
