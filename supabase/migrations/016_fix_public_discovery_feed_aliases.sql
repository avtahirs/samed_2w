begin;

-- Live follow-up for the first discovery deployment.
-- 015 already contains the corrected aliases for fresh environments.
-- This migration intentionally re-applies the function in deployed environments.
create or replace function public.public_discovery_feed(p_limit integer default 60)
returns table(
  item_type text,module text,item_id uuid,title text,subtitle text,city text,urgency text,
  public_status text,price numeric,currency text,created_at timestamptz
)
language sql stable security definer set search_path=public as $$
with feed as (
  select 'ilan'::text as item_type,'devir'::text as module,l.id as item_id,l.title::text as title,
    concat_ws(' · ',
      case l.category when 'machine' then 'Makine' when 'industrial_electronics' then 'Endüstriyel Elektronik'
        when 'test_measurement' then 'Test / Ölçüm' when 'surplus_spare' then 'Fazla Stok / Yedek Parça'
        when 'lot_line' then 'Lot / Hat' else 'Devir' end,
      case l.condition when 'unused' then 'Kullanılmamış' when 'working' then 'Çalışıyor'
        when 'tested' then 'Test edilmiş' when 'untested' then 'Test edilmedi' when 'faulty' then 'Arızalı'
        when 'incomplete' then 'Eksik parçalı' when 'for_parts' then 'Parça amaçlı' else null end
    )::text as subtitle,
    l.city::text as city,null::text as urgency,'Yayında'::text as public_status,
    l.asking_price as price,l.currency::text as currency,coalesce(l.published_at,l.created_at) as created_at
  from public.transfer_listings l where l.status='published'
  union all
  select 'talep'::text,'servis'::text,r.id,
    (coalesce(nullif(d.category,''),'Endüstriyel elektronik') || ' servis talebi')::text,
    (case r.urgency when 'production_stopped' then 'Üretim durdu · hızlı çözüm aranıyor'
      when 'urgent' then 'Acil servis ihtiyacı' else 'Servis ihtiyacı' end)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'quotes_received' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at
  from public.repair_requests r left join public.devices d on d.id=r.device_id
  where r.status in ('open','quotes_received')
  union all
  select 'talep'::text,'kirala'::text,r.id,(r.item_category || ' kiralama talebi')::text,
    (r.quantity::text || ' adet · ' || r.starts_on::text || ' → ' || r.ends_on::text)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'offered' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at
  from public.rental_requests r where r.status in ('open','offered')
)
select * from feed order by created_at desc limit least(greatest(coalesce(p_limit,60),1),100)
$$;

commit;
